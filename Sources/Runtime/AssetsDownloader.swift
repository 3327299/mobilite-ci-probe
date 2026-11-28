import Foundation

/// 资源下载器：只下 **数据**，不下代码。
///
/// 能下的：assets（贴图/声音/语言文件，1.21.4 官方 index 实测 425.7MB）。
/// 不能下的：版本二进制。iOS 不允许 App 在运行时加载从网络拿到的可执行代码，
///           签名校验会直接拒（dlopen 报 code signature invalid）。
/// 所以「下载游戏」这个按钮补的是资源，运行时永远随 IPA 走。
final class AssetsDownloader: ObservableObject {

    @Published private(set) var running = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var detail: String = ""
    @Published private(set) var bytesDone: Int64 = 0
    @Published private(set) var bytesTotal: Int64 = 0
    @Published var lastError: String?

    private var work: Task<Void, Never>?

    private struct Index: Codable {
        let id: String?
        /// key = 资源路径（"minecraft/textures/…"、"minecraft/sounds/…"），靠它区分要不要下
        let objects: [String: Obj]
    }
    private struct Obj: Codable { let hash: String; let size: Int }

    func cancel() {
        work?.cancel()
        running = false
        detail = "已取消"
    }

    /// versionDir 下要有构建阶段放进去的 version.json（官方 version json）
    func start(versionDir: URL, includeSounds: Bool = false) {
        guard !running else { return }
        running = true
        progress = 0
        lastError = nil
        bytesDone = 0
        bytesTotal = 0
        detail = "读取 version.json…"

        let dir = versionDir
        work = Task { [weak self] in
            func publish(_ body: @escaping () -> Void) async {
                await MainActor.run { body() }
            }
            do {
                try await Self.download(versionDir: dir, includeSounds: includeSounds) { p, done, total, text in
                    Task { await publish { [weak self] in
                        self?.progress = p
                        self?.bytesDone = done
                        self?.bytesTotal = total
                        self?.detail = text
                    } }
                }
                await publish { [weak self] in
                    self?.running = false
                    self?.progress = 1
                    self?.detail = "资源下载完成"
                }
            } catch {
                await publish { [weak self] in
                    self?.running = false
                    self?.lastError = error.localizedDescription
                    self?.detail = "失败"
                }
            }
        }
    }

    /// 静态版本，避免在后台任务里碰 MainActor 状态
    private static func download(versionDir: URL,
                                 includeSounds: Bool,
                                 report: @escaping @Sendable (Double, Int64, Int64, String) -> Void) async throws {

        let fm = FileManager.default
        let vjson = versionDir.appendingPathComponent("version.json")
        guard let data = try? Data(contentsOf: vjson),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ai = root["assetIndex"] as? [String: Any],
              let urlStr = ai["url"] as? String, let url = URL(string: urlStr) else {
            throw NSError(domain: "MobiLite", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "版本目录里没有可用的 version.json（构建阶段没拷进来？）"])
        }

        let assets = versionDir.appendingPathComponent("assets", isDirectory: true)
        let indexes = assets.appendingPathComponent("indexes", isDirectory: true)
        let objects = assets.appendingPathComponent("objects", isDirectory: true)
        try fm.createDirectory(at: indexes, withIntermediateDirectories: true)
        try fm.createDirectory(at: objects, withIntermediateDirectories: true)

        report(0, 0, 0, "下载资源索引…")
        let (idxData, _) = try await URLSession.shared.data(from: url)
        let indexID = (ai["id"] as? String) ?? "index"
        try idxData.write(to: indexes.appendingPathComponent("\(indexID).json"), options: .atomic)

        let idx = try JSONDecoder().decode(Index.self, from: idxData)

        // 实测 index「19」：全部 406.0MB/4041 个文件，其中 sounds 302.2MB；
        // 去掉声音只剩 103.8MB / 186 个文件（lang 89.4 + textures 10.8 + font 1.7）。默认不下声音。
        var list: [(hash: String, size: Int)] = []
        var skippedSounds = 0
        for (path, obj) in idx.objects {
            if !includeSounds && path.contains("/sounds/") {
                skippedSounds += 1
                continue
            }
            list.append((hash: obj.hash, size: obj.size))
        }
        let total = list.reduce(Int64(0)) { $0 + Int64($1.size) }

        // 先清点已有文件，避免重复下载
        var done: Int64 = 0
        var todo: [(hash: String, size: Int)] = []
        for o in list {
            let dest = objectURL(objects, o.hash)
            if let attrs = try? fm.attributesOfItem(atPath: dest.path),
               let n = attrs[.size] as? Int64, n == Int64(o.size) {
                done += n
            } else {
                todo.append(o)
            }
        }
        let totalCount = list.count
        var finished = totalCount - todo.count
        report(total > 0 ? Double(done) / Double(total) : 1, done, total,
               "已有 \(finished)/\(totalCount)，开始下载（跳过声音 \(skippedSounds) 个）")

        // 限并发 6：移动网络下再高容易被打回 429
        try await withThrowingTaskGroup(of: (Int64, Int).self) { group in
            var iterator = todo.makeIterator()
            var inflight = 0
            let base = "https://resources.download.minecraft.net/"

            func addNext() {
                guard let o = iterator.next() else { return }
                inflight += 1
                group.addTask {
                    let u = URL(string: base + o.hash.prefix(2) + "/" + o.hash)!
                    let (d, resp) = try await URLSession.shared.data(from: u)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
                        throw NSError(domain: "MobiLite", code: 2, userInfo: [
                            NSLocalizedDescriptionKey: "资源 \(o.hash.prefix(8)) 下载失败"])
                    }
                    let dest = objectURL(objects, o.hash)
                    try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(),
                                                            withIntermediateDirectories: true)
                    try d.write(to: dest, options: .atomic)
                    return (Int64(o.size), o.size)
                }
            }

            for _ in 0..<6 { addNext() }

            for try await (bytes, _) in group {
                done += bytes
                finished += 1
                inflight -= 1
                addNext()
                if finished % 50 == 0 || inflight == 0 {
                    report(total > 0 ? Double(done) / Double(total) : 1, done, total,
                           "\(finished)/\(totalCount) 个文件")
                }
            }
        }
        report(1, total, total, "完成：\(totalCount) 个文件")
    }

    private static func objectURL(_ objects: URL, _ hash: String) -> URL {
        objects.appendingPathComponent(String(hash.prefix(2)), isDirectory: true)
            .appendingPathComponent(hash)
    }
}
