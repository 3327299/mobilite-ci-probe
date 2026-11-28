import Foundation

/// 版本隔离：每个 Minecraft 版本一个独立目录，互不污染。
///
/// 布局：
///   Documents/MobiLite/
///     shared/                    公共资源（可跨版本共享，目前留空）
///     logs/launcher.log
///     versions/<versionID>/
///       saves/                   存档
///       resourcepacks/
///       options.txt
///       logs/                    游戏日志
///       natives/                 版本自带原生库解出位置
///       session.json             本次启动传给游戏的参数快照（不含 token 明文）
///
/// 隔离的意义：切版本时存档、设置、资源包都不串味；删版本时整目录删掉即可。
final class VersionStorage {

    static let shared = VersionStorage()

    /// 沙盒根
    var root: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("MobiLite", isDirectory: true)
    }

    static var sharedRoot: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MobiLite", isDirectory: true)
    }

    /// shared 目录（跨版本共享的资源，例如全局资源包）
    var sharedDir: URL { root.appendingPathComponent("shared", isDirectory: true) }

    // MARK: - 每版本目录

    func versionDir(_ id: String) -> URL {
        root.appendingPathComponent("versions", isDirectory: true)
            .appendingPathComponent(sanitize(id), isDirectory: true)
    }

    func savesDir(_ id: String) -> URL { versionDir(id).appendingPathComponent("saves", isDirectory: true) }
    func resourcepacksDir(_ id: String) -> URL { versionDir(id).appendingPathComponent("resourcepacks", isDirectory: true) }
    func gameLogsDir(_ id: String) -> URL { versionDir(id).appendingPathComponent("logs", isDirectory: true) }
    func nativesDir(_ id: String) -> URL { versionDir(id).appendingPathComponent("natives", isDirectory: true) }
    func assetsDir(_ id: String) -> URL { versionDir(id).appendingPathComponent("assets", isDirectory: true) }
    func optionsFile(_ id: String) -> URL { versionDir(id).appendingPathComponent("options.txt") }
    func sessionFile(_ id: String) -> URL { versionDir(id).appendingPathComponent("session.json") }

    /// 首次启动某版本时建好目录，并写一份低配 options.txt（不覆盖已有）
    @discardableResult
    func prepare(_ id: String) throws -> URL {
        let fm = FileManager.default
        let dirs = [versionDir(id), savesDir(id), resourcepacksDir(id), gameLogsDir(id), nativesDir(id), assetsDir(id)]
        for d in dirs {
            try fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        try fm.createDirectory(at: sharedDir, withIntermediateDirectories: true)

        let opts = optionsFile(id)
        if !fm.fileExists(atPath: opts.path) {
            let seed = """
            version:1
            renderDistance:4
            graphicsMode:0
            particles:2
            clouds:false
            maxFps:260
            enableVsync:false
            guiScale:3
            fov:0.0
            soundCategory_master:0.0
            """
            try seed.write(to: opts, atomically: true, encoding: .utf8)
        }
        seedVersionJSONIfNeeded(id)
        return versionDir(id)
    }

    /// 构建阶段把官方 version.json 放在包内 `Frameworks/Versions/<id>/version.json`，
    /// 但 assets 下载只读沙盒里的 `versions/<id>/version.json`。
    /// 少了这一份，「下载资源」会在读 version.json 那一步直接失败。
    func seedVersionJSONIfNeeded(_ id: String) {
        let fm = FileManager.default
        let dst = versionDir(id).appendingPathComponent("version.json")
        guard !fm.fileExists(atPath: dst.path) else { return }

        let candidates = [
            Bundle.main.bundleURL
                .appendingPathComponent("Frameworks/Versions", isDirectory: true)
                .appendingPathComponent(sanitize(id), isDirectory: true)
                .appendingPathComponent("version.json"),
            Bundle.main.bundleURL
                .appendingPathComponent("Frameworks/Versions", isDirectory: true)
                .appendingPathComponent(sanitize(id), isDirectory: true)
                .appendingPathComponent("\(sanitize(id)).json"),
        ]
        for src in candidates where fm.fileExists(atPath: src.path) {
            do {
                try fm.copyItem(at: src, to: dst)
                Log.shared.info("version.json 已从包内补到沙盒：\(id)")
                return
            } catch {
                continue
            }
        }
    }

    /// 把启动器设置写回该版本的 options.txt（只改这几行，其余原样保留）
    ///
    /// maxFps: 10…260，260 就是游戏里的「无限制」；enableVsync 关掉才能真正跑满。
    /// 注意：这是「解除软件锁帧」，不是「保证多少帧」——上限仍由 GPU、分辨率、
    /// 渲染距离和散热决定，AOT 只是去掉了字节码解释这一项开销。
    func applyPerformance(_ id: String, maxFps: Int, vsync: Bool, renderDistance: Int) throws {
        let fm = FileManager.default
        let url = optionsFile(id)
        try fm.createDirectory(at: versionDir(id), withIntermediateDirectories: true)

        var lines: [String] = []
        if fm.fileExists(atPath: url.path),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        } else {
            lines = ["version:1"]
        }

        func setKey(_ key: String, _ value: String) {
            let idx = lines.firstIndex { $0.hasPrefix(key + ":") }
            if let i = idx { lines[i] = "\(key):\(value)" } else { lines.append("\(key):\(value)") }
        }
        setKey("maxFps", String(max(10, min(260, maxFps))))
        setKey("enableVsync", vsync ? "true" : "false")
        setKey("renderDistance", String(max(2, min(32, renderDistance))))

        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    /// 删除某版本的全部本地数据（存档也会没，UI 里要二次确认）
    func wipe(_ id: String) throws {
        let dir = versionDir(id)
        if FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.removeItem(at: dir)
        }
    }

    /// 该版本占用的字节数（设置页展示）
    func sizeBytes(_ id: String) -> Int64 {
        Self.directorySize(versionDir(id))
    }

    static func directorySize(_ url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in en {
            let v = try? f.resourceValues(forKeys: Set(keys))
            total += Int64(v?.fileAllocatedSize ?? v?.fileSize ?? 0)
        }
        return total
    }

    private func sanitize(_ id: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        return id.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }.map(String.init).joined()
    }
}
