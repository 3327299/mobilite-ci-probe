import Foundation

/// 启动前体检。
///
/// 为什么要有这个：按钮灰着、或者点了黑屏，用户根本不知道该怪谁。
/// 每次启动前把「二进制在不在 / 是不是 arm64 / 有没有导出入口 / 资源齐不齐 / 账号有没有」
/// 逐条摆出来，缺哪条就直说缺哪条。
struct PreflightReport {
    struct Item: Identifiable {
        let id: String
        let title: String
        let ok: Bool
        let fatal: Bool          // 不通过就真的起不来
        let detail: String
        let fix: String?         // 怎么补
    }

    var versionID: String
    var items: [Item]

    var canLaunch: Bool { items.allSatisfy { !$0.fatal || $0.ok } }
    var blocking: [Item] { items.filter { $0.fatal && !$0.ok } }
    var warnings: [Item] { items.filter { !$0.fatal && !$0.ok } }

    var summary: String {
        if canLaunch {
            return warnings.isEmpty ? "预检通过" : "预检通过（\(warnings.count) 条提示）"
        }
        return "预检未通过：\(blocking.map(\.title).joined(separator: "、"))"
    }
}

enum Preflight {

    static func run(version: GameVersion,
                    binaryURL: URL,
                    bundledAssets: URL?,
                    sandboxAssets: URL?,
                    session: AuthSession?,
                    registered: Bool) -> PreflightReport {

        var items: [PreflightReport.Item] = []

        // 1. 清单登记
        items.append(.init(id: "manifest", title: "版本已登记",
                           ok: registered, fatal: true,
                           detail: registered ? "versions.json 里有这一条"
                                              : "清单里没有这个版本（或 builtWith = 未登记）",
                           fix: registered ? nil : "在 macOS 上跑 pipeline/scripts/build-version.sh，让它写清单"))

        // 2. 二进制存在
        let fm = FileManager.default
        let exists = fm.fileExists(atPath: binaryURL.path)
        var sizeText = "—"
        if exists, let attrs = try? fm.attributesOfItem(atPath: binaryURL.path),
           let n = attrs[.size] as? Int64 {
            sizeText = ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
        }
        items.append(.init(id: "binary", title: "版本二进制在包内",
                           ok: exists, fatal: true,
                           detail: exists ? binaryURL.lastPathComponent + " · " + sizeText
                                          : "包里找不到 " + binaryURL.lastPathComponent,
                           fix: exists ? nil : "AOT 产物必须随 IPA 分发：CI 里 build-version.sh 会把二进制拷到 Frameworks/Versions/<id>/"))

        // 3. 架构
        var archOK = false
        var archText = "未检查"
        if exists {
            let a = ArchCheck.arch(of: binaryURL)
            archOK = (a == "arm64")
            archText = a ?? "无法读取 Mach-O 头"
        }
        items.append(.init(id: "arch", title: "架构 arm64",
                           ok: archOK, fatal: true,
                           detail: archText,
                           fix: archOK ? nil : "MobiVM 产物必须是 arm64 slice；x86_64 在真机上 dlopen 会直接失败"))

        // 4. 入口（MobiVM framework 形态：rvmInstantiateFramework 导出 + ObjC 类 @CustomClass）
        var entryOK = false
        var entryText = "未检查"
        if exists {
            let hasSupport = MachO.containsAny(of: binaryURL, names: ["rvmInstantiateFramework"])
            let hasClass = MachO.containsAny(of: binaryURL, names: ["MobiLiteGame"])
            entryOK = hasSupport && hasClass
            switch (hasSupport, hasClass) {
            case (true, true):  entryText = "rvmInstantiateFramework ✓ · MobiLiteGame 字样 ✓（弱证）"
            case (true, false): entryText = "framework 产物正常，但 MobiLiteGame 类没编进去"
            case (false, true): entryText = "有 MobiLiteGame 字样，但缺 rvmInstantiateFramework（不是 framework 产物？）"
            case (false, false): entryText = "两个都没有，这不是 MobiVM framework"
            }
        }
        items.append(.init(id: "entry", title: "framework 入口",
                           ok: entryOK, fatal: true,
                           detail: entryText,
                           fix: entryOK ? nil : "Java 入口类必须用 @CustomClass(\"MobiLiteGame\") 且被 forceLinkClasses 覆盖；@NativeClass 是反的，不会注册到 ObjC runtime"))

        // 4b. 这一版到底有没有把 MC 本体编进来（决定「点启动」能不能真进游戏）
        var mcOK = false
        var mcText = "未检查"
        if exists {
            mcOK = MachO.containsAny(of: binaryURL, names: ["net/minecraft/client/main/Main"])
            mcText = mcOK ? "含 net/minecraft/client/main/Main" : "窄口径构建：二进制里没有 MC 主类"
        }
        items.append(.init(id: "mc", title: "MC 代码已编入",
                           ok: mcOK, fatal: false,
                           detail: mcText,
                           fix: mcOK ? nil : "这一版只能验证壳→JVM→Java 链路；要进游戏得用 scope=full 重编（CI 里 inputs.scope=full）"))

        // 5. 资源（非致命：缺了能进主菜单，只是没贴图没声音）
        let hasAssets = (bundledAssets != nil) || (sandboxAssets != nil)
        items.append(.init(id: "assets", title: "资源（assets）",
                           ok: hasAssets, fatal: false,
                           detail: hasAssets
                            ? (bundledAssets != nil ? "随包内 assets" : "已下载到沙盒 \(sandboxAssets!.lastPathComponent)")
                            : "包内和沙盒都没有 assets",
                           fix: hasAssets ? nil : "点「下载游戏资源」：assets 是数据文件，可以联网下；二进制不行"))

        // 6. 账号
        let hasSession = session != nil
        items.append(.init(id: "session", title: "账号",
                           ok: hasSession, fatal: true,
                           detail: hasSession ? "\(session!.name)（\(session!.isOffline ? "离线" : "正版")）" : "还没登录",
                           fix: hasSession ? nil : "用离线用户名登录最快；正版登录要先把 client ID 配好"))

        // 7. 本地可写
        var writable = false
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            writable = fm.isWritableFile(atPath: docs.path)
        }
        items.append(.init(id: "storage", title: "本地目录可写",
                           ok: writable, fatal: true,
                           detail: writable ? "Documents 可写" : "Documents 写不进去",
                           fix: writable ? nil : "检查是否被「文件保护 / 屏幕使用时间」限制"))

        // 8. version.json（下载 assets 要用；缺了「下载资源」按钮必然失败）
        let vjson = VersionStorage.shared.versionDir(version.id).appendingPathComponent("version.json")
        let hasVJSON = fm.fileExists(atPath: vjson.path)
        items.append(.init(id: "vjson", title: "version.json（assets 索引）",
                           ok: hasVJSON, fatal: false,
                           detail: hasVJSON ? "沙盒里已就绪" : "沙盒里没有，也没能从包内拷出来",
                           fix: hasVJSON ? nil : "IPA 里必须有 Frameworks/Versions/<id>/version.json；重新安装一次内置版本即可自动补齐"))

        return PreflightReport(versionID: version.id, items: items)
    }
}

// MARK: - Mach-O 小工具

enum MachO {
    /// 在文件里找 ASCII 符号名。导出符号名会出现在 __TEXT 的字符串表里，
    /// 扫一遍就够判断"有没有导出"，比 nm 轻，也不依赖外部工具。
    static func containsAny(of url: URL, names: [String]) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let needles = names.map { Data($0.utf8) }
        var carry = Data()
        while true {
            guard let chunk = try? fh.read(upToCount: 1 << 20), !chunk.isEmpty else { break }
            var buf = carry
            buf.append(chunk)
            for n in needles where buf.range(of: n) != nil { return true }
            carry = Data(buf.suffix(64))
        }
        return false
    }
}
