import Foundation
import UIKit
import SwiftUI

/// 不启动游戏也能跑的诊断：把「环境 / 包内版本 / 资源 / 账号 / 日志」一次收齐，
/// 生成一个 txt，用系统分享面板导出来（微信、文件、AirDrop 都行）。
@MainActor
enum Diagnostics {

    struct Item: Identifiable {
        let id: String
        let title: String
        let ok: Bool
        let detail: String
    }

    struct Report {
        let items: [Item]
        let text: String
        let fileURL: URL?
    }

    // MARK: 采集

    static func collect(model: AppModel, registry: VersionRegistry, auth: MicrosoftAuth) -> Report {
        var items: [Item] = []

        // 1. 设备
        let dev = UIDevice.current
        let screen = UIScreen.main
        items.append(.init(id: "device", title: "设备",
                           ok: true,
                           detail: "\(dev.model) · \(dev.systemName) \(dev.systemVersion) · \(Int(screen.bounds.width))×\(Int(screen.bounds.height)) @\(Int(screen.scale))x"))

        // 2. App
        let info = Bundle.main.infoDictionary ?? [:]
        let ver = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        items.append(.init(id: "app", title: "启动器",
                           ok: true,
                           detail: "MobiLite \(ver)(\(build)) · bundle \(Bundle.main.bundleIdentifier ?? "?")"))

        // 3. 磁盘
        let free = freeDiskBytes()
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        items.append(.init(id: "disk", title: "剩余空间",
                           ok: free > 300 * 1024 * 1024,
                           detail: fmt.string(fromByteCount: free) + "（进游戏建议留 1GB 以上）"))

        // 4. 包内版本 + 每个版本一份预检
        if registry.versions.isEmpty {
            items.append(.init(id: "versions", title: "内置版本",
                               ok: false,
                               detail: "0 个 —— versions.json 里没有登记任何版本（\(registry.status)）"))
        } else {
            items.append(.init(id: "versions", title: "内置版本",
                               ok: true,
                               detail: "\(registry.versions.count) 个：" + registry.versions.map(\.id).joined(separator: "、")))
        }

        for v in registry.versions {
            let bundled = registry.assetsURL(v)
            let sandbox: URL? = {
                let u = VersionStorage.shared.assetsDir(v.id)
                return FileManager.default.fileExists(atPath: u.appendingPathComponent("objects").path) ? u : nil
            }()
            let rep = Preflight.run(version: v,
                                    binaryURL: registry.binaryURL(v),
                                    bundledAssets: bundled,
                                    sandboxAssets: sandbox,
                                    session: auth.session,
                                    registered: v.builtWith != "未登记")
            for it in rep.items where !it.ok {
                items.append(.init(id: "\(v.id).\(it.id)", title: "\(v.id) · \(it.title)",
                                   ok: false, detail: it.detail))
            }
            if rep.canLaunch {
                items.append(.init(id: "\(v.id).ok", title: "\(v.id) · 可直接启动",
                                   ok: true, detail: rep.summary))
            }
        }

        // 5. 资源
        var assetLines: [String] = []
        for v in registry.versions {
            let dir = VersionStorage.shared.assetsDir(v.id)
            let objects = dir.appendingPathComponent("objects").path
            let n = (try? FileManager.default.contentsOfDirectory(atPath: objects))?.count ?? 0
            let bundled = registry.assetsURL(v)
            assetLines.append("\(v.id)：沙盒 objects \(n) 个桶" + (bundled != nil ? "，包内 assets 在" : ""))
        }
        items.append(.init(id: "assets", title: "资源",
                           ok: !assetLines.isEmpty, detail: assetLines.isEmpty ? "没有版本可查" : assetLines.joined(separator: "；")))

        // 6. 账号
        if let s = auth.session {
            items.append(.init(id: "auth", title: "账号",
                               ok: true,
                               detail: "\(s.name) · \(s.isOffline ? "离线" : "正版") · UUID \(s.uuid.prefix(8))… · " +
                                       (s.isOffline ? "长期有效" : (s.isExpired ? "token 已过期" : "token 有效"))))
        } else {
            items.append(.init(id: "auth", title: "账号", ok: false, detail: "未登录"))
        }

        // 7. 设置
        items.append(.init(id: "perf", title: "性能设置",
                           ok: true,
                           detail: "堆 \(Int(model.memoryMB))MB · 帧率 \(model.fpsLabel) · 渲染距离 \(Int(model.renderDistance)) 区块 · vsync \(model.vsync ? "开" : "关")"))

        // 8. 日志文件
        let logURL = Log.shared.fileURLForDiagnostics
        let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path)
        let logSize = (attrs?[.size] as? Int64) ?? 0
        items.append(.init(id: "log", title: "启动器日志",
                           ok: true, detail: "\(fmt.string(fromByteCount: logSize)) · \(logURL.lastPathComponent)"))

        // 组装文本
        var text = """
        MobiLite 诊断报告
        生成时间：\(stamp())
        ----------------------------------------
        """
        for it in items {
            text += "\n[\(it.ok ? "OK " : "!! ")] \(it.title)\n        \(it.detail)"
        }

        text += "\n\n----------- 运行日志（最后 200 行）-----------\n"
        let tail = Log.shared.lines.suffix(200).joined(separator: "\n")
        text += tail.isEmpty ? "(空)" : tail

        text += "\n\n----------- versions.json -----------\n"
        text += rawManifestText()

        let url = try? write(text)
        return Report(items: items, text: text, fileURL: url)
    }

    // MARK: 导出

    static func write(_ text: String) throws -> URL {
        let dir = VersionStorage.sharedRoot.appendingPathComponent("diagnostics", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = "MobiLite-诊断-\(stamp().replacingOccurrences(of: ":", with: "-")).txt"
        let url = dir.appendingPathComponent(name)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func exportLog() throws -> URL {
        let dir = VersionStorage.sharedRoot.appendingPathComponent("diagnostics", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = Log.shared.fileURLForDiagnostics
        let dst = dir.appendingPathComponent("launcher-\(stamp().replacingOccurrences(of: ":", with: "-")).log")
        if FileManager.default.fileExists(atPath: src.path) {
            try? FileManager.default.copyItem(at: src, to: dst)
        }
        // 文件可能为空（还没写过日志），至少给一份内存缓冲
        if !FileManager.default.fileExists(atPath: dst.path) {
            try Log.shared.lines.joined(separator: "\n").write(to: dst, atomically: true, encoding: .utf8)
        }
        return dst
    }

    // MARK: 小工具

    private static func rawManifestText() -> String {
        let url = VersionRegistry.versionsRoot.appendingPathComponent("versions.json")
        return (try? String(contentsOf: url, encoding: .utf8)) ?? "(读不到 versions.json)"
    }

    private static func freeDiskBytes() -> Int64 {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let vals = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int64(vals?.volumeAvailableCapacityForImportantUsage ?? 0)
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
    }
}

/// 系统分享面板（导出 txt 用）
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
