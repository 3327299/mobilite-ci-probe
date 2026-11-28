import Foundation
import Security

/// 手动导入一个版本二进制 —— 能导，但导进来的东西**必须和主 App 同一张证书签过名**。
///
/// iOS 的规则：App 只能加载和主 App 同签名的可执行代码。所以这一步不是「禁止导入」，
/// 而是「导入前先验签」：验签过了，说明这个 dylib 是你自己那份证书签的，可以 dlopen；
/// 没过就明确告诉你没过，而不是让你点了启动再看黑屏。
struct ImportAudit {

    enum Verdict {
        case ok                 // 签名有效 + 同 Team + arm64 + 有入口
        case unsigned           // 没签名
        case badSignature       // 签名坏了 / 被改过
        case teamMismatch       // 签名有效，但不是你这张证书（加载必被拒）
        case wrongArch          // 非 arm64
        case noEntry            // 不是 framework 产物 / 缺 @CustomClass 入口类
    }

    var verdict: Verdict
    var teamID: String?
    var appTeamID: String?
    var arch: String?
    var sizeText: String
    var detail: String

    var canInstall: Bool { verdict == .ok }

    var title: String {
        switch verdict {
        case .ok: return "签名校验通过，可以加载"
        case .unsigned: return "未签名 —— iOS 会拒绝加载"
        case .badSignature: return "签名无效 / 文件被改过"
        case .teamMismatch: return "签名有效，但不是同一个 Team"
        case .wrongArch: return "架构不是 arm64"
        case .noEntry: return "没有导出入口符号"
        }
    }

    var advice: String? {
        switch verdict {
        case .ok: return nil
        case .unsigned, .badSignature, .teamMismatch:
            return "要用你自己的证书重签这份 dylib（和主 App 同一 Team），再导进来。"
        case .wrongArch:
            return "MobiVM 产物要 arm64 slice；模拟器那份（x86_64 / arm64-simulator）真机用不了。"
        case .noEntry:
            return "framework 形态必须带 rvmInstantiateFramework 导出，且入口类用 @CustomClass(\"MobiLiteGame\")。"
        }
    }
}

enum BinaryImport {

    /// 工程内约定的文件名：导进来后统一改名，别的代码只认这个
    static let binaryName = "GameRuntime.dylib"

    static func audit(_ url: URL) -> ImportAudit {
        let fm = FileManager.default
        let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        let sizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
#if os(iOS)
        // iOS SDK 没有 SecStaticCode / SecCodeCopySigningInformation
        return ImportAudit(verdict: .unsigned, teamID: nil, appTeamID: nil,
                           arch: ArchCheck.arch(of: url), sizeText: sizeText,
                           detail: "iOS 不支持 SecStaticCode 验签，加载时由系统判定")
#else

        // 先看签名：status 决定后面还能不能走
        var code: SecStaticCode?
        let create = SecStaticCodeCreateWithPath(url as CFURL, [], &code)
        guard create == errSecSuccess, let code else {
            return ImportAudit(verdict: .unsigned, teamID: nil, appTeamID: appTeamID(),
                               arch: ArchCheck.arch(of: url), sizeText: sizeText,
                               detail: "SecStaticCodeCreateWithPath 失败（OSStatus \(create)）")
        }

        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        let valid = SecStaticCodeCheckValidity(code, flags, nil)

        var infoCF: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF)
        let info = infoCF as? [String: Any]
        let team = info?["teamid"] as? String

        let arch = ArchCheck.arch(of: url)

        if valid != errSecSuccess {
            // 没签 / 签坏了：这两种在 dlopen 时表现一样，但提示要分开说
            let v: ImportAudit.Verdict = (create == errSecCSUnsigned || team == nil) ? .unsigned : .badSignature
            return ImportAudit(verdict: v, teamID: team, appTeamID: appTeamID(), arch: arch,
                               sizeText: sizeText, detail: "SecStaticCodeCheckValidity = \(valid)")
        }

        if arch != "arm64" {
            return ImportAudit(verdict: .wrongArch, teamID: team, appTeamID: appTeamID(), arch: arch,
                               sizeText: sizeText, detail: "lipo 报告：\(arch ?? "未知")")
        }

        let hasSupport = MachO.containsAny(of: url, names: ["rvmInstantiateFramework"])
        let hasClass = MachO.containsAny(of: url, names: ["MobiLiteGame"])
        guard hasSupport && hasClass else {
            let why = !hasSupport ? "缺 rvmInstantiateFramework 导出（不是 framework 产物）"
                                  : "缺 MobiLiteGame 类（Java 侧没用 @CustomClass 导出）"
            return ImportAudit(verdict: .noEntry, teamID: team, appTeamID: appTeamID(), arch: arch,
                               sizeText: sizeText, detail: "签名有效，但 " + why)
        }

        let mine = appTeamID()
        if let team, let mine, team != mine {
            return ImportAudit(verdict: .teamMismatch, teamID: team, appTeamID: mine, arch: arch,
                               sizeText: sizeText, detail: "文件 Team \(team)，主 App Team \(mine)")
        }

        return ImportAudit(verdict: .ok, teamID: team, appTeamID: mine, arch: arch,
                           sizeText: sizeText, detail: "签名有效 · 同 Team · arm64 · 有入口")
#endif
    }

    /// 主 App 自己的 Team ID（自签/侧载也读得出来；读不出返回 nil = 不做 Team 比对）
    static func appTeamID() -> String? {
#if os(iOS)
        return nil
#else
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code else { return nil }
        var infoCF: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &infoCF)
        return (infoCF as? [String: Any])?["teamid"] as? String#endif
    }

    /// 拷进沙盒：Documents/MobiLite/imported/<id>/GameRuntime.dylib
    /// （不能往 bundle 里写 —— App 包是只读的）
    static func install(from source: URL, versionID: String) throws -> URL {
        let fm = FileManager.default
        let dir = importedDir(versionID)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(binaryName)

        // fileImporter 给的是沙盒外的临时副本，先 stop 再拷
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }

        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.copyItem(at: source, to: dest)
        return dest
    }

    static func importedDir(_ id: String) -> URL {
        VersionStorage.shared.root.appendingPathComponent("imported", isDirectory: true)
            .appendingPathComponent(id, isDirectory: true)
    }

    static func importedManifestURL() -> URL {
        VersionStorage.shared.root.appendingPathComponent("versions-imported.json")
    }

    /// 把导入的版本登记进沙盒清单（和包内 versions.json 同 schema，加载时合并）
    static func register(versionID: String, name: String? = nil, javaMajor: Int = 21) throws {
        let fm = FileManager.default
        var entries: [[String: Any]] = []
        if let data = try? Data(contentsOf: importedManifestURL()),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let list = obj["versions"] as? [[String: Any]] {
            entries = list.filter { ($0["id"] as? String) != versionID }
        }
        entries.append([
            "id": versionID,
            "name": name ?? versionID,
            "javaMajor": javaMajor,
            "builtWith": "手动导入（同证书签名）",
            "binary": "imported/\(versionID)/\(binaryName)",
            "external": true,
            "assetsInBundle": false,
            "notes": "从文件 App 导入",
        ])
        let doc: [String: Any] = ["schema": 1, "versions": entries]
        let data = try JSONSerialization.data(withJSONObject: doc, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: importedManifestURL(), options: .atomic)
    }
}
