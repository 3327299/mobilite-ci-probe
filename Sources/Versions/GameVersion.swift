import Foundation

/// 一个「预制版本」= 一份用 MobiVM + JvmDowngrader 提前 AOT 编译好的原生产物。
/// 它不是 jar，也不能现场编译：二进制在 IPA 里，资源可以在 IPA 里或后续下载。
struct GameVersion: Identifiable, Codable, Hashable {
    let id: String              // "1.21.4"
    let name: String            // 展示名
    let javaMajor: Int          // 该版本原生要求的 Java 主版本（1.21+ = 21）
    let builtWith: String       // "mobivm-2.3.x + jvmdowngrader(22→21)"

    /// 相对 Frameworks/Versions 的二进制路径。
    /// 支持两种形态：
    ///   · dylib："1.21.4/GameRuntime.dylib"
    ///   · xcframework："1.21.4/GameRuntime.xcframework/ios-arm64/GameRuntime.framework/GameRuntime"
    let binary: String

    /// 资源是否已随包（false 表示首次启动要下载资源压缩包）
    let assetsInBundle: Bool

    let notes: String?

    /// 手动导入的版本（二进制在沙盒 Documents 里，不在 App 包里）
    var external: Bool?

    var isExternal: Bool { external ?? false }
    var displayName: String { name.isEmpty ? id : name }
    var label: String { "Java \(javaMajor)" }
}

/// 版本清单：构建阶段生成 `Frameworks/Versions/versions.json`，随包分发。
/// 启动器只读清单，不扫描任意目录 —— 避免加载到未签名/未编译的东西。
struct VersionManifest: Codable {
    struct Entry: Codable {
        let id: String
        let name: String?
        let javaMajor: Int?
        let builtWith: String?
        let binary: String?
        let external: Bool?
        let assetsInBundle: Bool?
        let notes: String?
    }
    let schema: Int?
    let versions: [Entry]
}

@MainActor
final class VersionRegistry: ObservableObject {

    @Published private(set) var versions: [GameVersion] = []
    @Published private(set) var status: String = "未加载"

    /// IPA 内版本根目录
    static var versionsRoot: URL {
        Bundle.main.bundleURL.appendingPathComponent("Frameworks/Versions", isDirectory: true)
    }

    func load() {
        let manifestURL = Self.versionsRoot.appendingPathComponent("versions.json")
        guard let data = try? Data(contentsOf: manifestURL) else {
            versions = scanFallback()
            status = versions.isEmpty
                ? "没有 versions.json，也没扫到任何预制版本。请先在 pipeline 里编译版本，再把产物放进 Frameworks/Versions。"
                : "没有 versions.json，按目录扫描到 \(versions.count) 个候选（均不可启动）"
            return
        }
        do {
            let m = try JSONDecoder().decode(VersionManifest.self, from: data)
            versions = m.versions.map { e in
                GameVersion(
                    id: e.id,
                    name: e.name ?? e.id,
                    javaMajor: e.javaMajor ?? 21,
                    builtWith: e.builtWith ?? "未知",
                    binary: e.binary ?? "\(e.id)/GameRuntime.dylib",
                    assetsInBundle: e.assetsInBundle ?? true,
                    notes: e.notes,
                    external: e.external ?? false
                )
            }
            versions += loadImported()
            status = "清单已加载：\(versions.count) 个版本"+externalSuffix()
        } catch {
            versions = []
            status = "versions.json 解析失败：\(error.localizedDescription)"
        }
    }

    /// 沙盒里的手动导入清单（Documents/MobiLite/versions-imported.json）
    private func loadImported() -> [GameVersion] {
        guard let data = try? Data(contentsOf: BinaryImport.importedManifestURL()),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["versions"] as? [[String: Any]] else { return [] }
        return list.compactMap { e in
            guard let id = e["id"] as? String, let binary = e["binary"] as? String else { return nil }
            return GameVersion(id: id,
                               name: (e["name"] as? String) ?? id,
                               javaMajor: (e["javaMajor"] as? Int) ?? 21,
                               builtWith: (e["builtWith"] as? String) ?? "手动导入",
                               binary: binary,
                               assetsInBundle: false,
                               notes: e["notes"] as? String,
                               external: true)
        }
    }

    private func externalSuffix() -> String {
        let n = versions.filter { $0.isExternal }.count
        return n > 0 ? "（其中手动导入 \(n) 个）" : ""
    }

    /// 兜底：目录里只要有 .dylib 就当候选，但标记为不可启动（缺清单就是没走完流水线）
    private func scanFallback() -> [GameVersion] {
        let fm = FileManager.default
        guard let subs = try? fm.contentsOfDirectory(at: Self.versionsRoot, includingPropertiesForKeys: [.isDirectoryKey]) else {
            return []
        }
        var out: [GameVersion] = []
        for dir in subs where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let id = dir.lastPathComponent
            out.append(GameVersion(id: id, name: id, javaMajor: 21,
                                   builtWith: "未登记", binary: "\(id)/GameRuntime.dylib",
                                   assetsInBundle: true, notes: "缺少 versions.json 登记，仅作为占位",
                                   external: false))
        }
        return out
    }

    /// 只信清单 + 真实存在：二进制不存在就判不可启动，避免点了没反应
    func isLaunchable(_ v: GameVersion) -> Bool {
        guard v.builtWith != "未登记" else { return false }
        let bin = Self.versionsRoot.appendingPathComponent(v.binary)
        return FileManager.default.fileExists(atPath: bin.path)
    }

    func binaryURL(_ v: GameVersion) -> URL {
        if v.isExternal {
            // 导入的二进制在 Documents/MobiLite/imported/... ，不在 App 包里
            return VersionStorage.shared.root.appendingPathComponent(v.binary)
        }
        return Self.versionsRoot.appendingPathComponent(v.binary)
    }

    /// 资源目录（assets）是否在包内
    func assetsURL(_ v: GameVersion) -> URL? {
        let dir = Self.versionsRoot.appendingPathComponent(v.id, isDirectory: true)
            .appendingPathComponent("assets", isDirectory: true)
        return FileManager.default.fileExists(atPath: dir.path) ? dir : nil
    }
}
