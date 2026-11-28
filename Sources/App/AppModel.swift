import Foundation
import SwiftUI
import UIKit

/// 启动器状态机：登录 → 选版本 → 启动（阻塞）→ 退出 → 换版本再启动。
@MainActor
final class AppModel: ObservableObject {

    @Published var statusText: String = "就绪"
    @Published var isBusy: Bool = false
    @Published var lastError: String?
    @Published var preflight: PreflightReport?
    @Published var runningVersionID: String?
    @Published var memoryMB: Double {
        didSet { UserDefaults.standard.set(memoryMB, forKey: "mobilite.memoryMB") }
    }
    /// 帧率上限：10…260，260 = 无限制（游戏里的滑块满格）
    @Published var maxFps: Double {
        didSet { UserDefaults.standard.set(maxFps, forKey: "mobilite.maxFps") }
    }
    /// 渲染距离（区块数），同时会写进各版本的 options.txt
    @Published var renderDistance: Double {
        didSet { UserDefaults.standard.set(renderDistance, forKey: "mobilite.renderDistance") }
    }
    @Published var vsync: Bool {
        didSet { UserDefaults.standard.set(vsync, forKey: "mobilite.vsync") }
    }

    let registry = VersionRegistry()
    let auth = MicrosoftAuth()
    let runtime = AOTRuntime()
    let storage = VersionStorage.shared

    init() {
        let saved = UserDefaults.standard.double(forKey: "mobilite.memoryMB")
        memoryMB = saved > 0 ? saved : 2048
        let fps = UserDefaults.standard.double(forKey: "mobilite.maxFps")
        maxFps = fps > 0 ? fps : 260          // 默认就是满格 / 无限制
        let rd = UserDefaults.standard.double(forKey: "mobilite.renderDistance")
        renderDistance = rd > 0 ? rd : 4
        let savedVsync = UserDefaults.standard.object(forKey: "mobilite.vsync") as? Bool
        vsync = savedVsync ?? false           // 默认关
        registry.load()
        Log.shared.info("启动器初始化：\(registry.status)")
    }

    var fpsLabel: String { Int(maxFps) >= 260 ? "无限制" : "\(Int(maxFps)) 帧" }

    func launch(_ version: GameVersion) {
        guard !isBusy else { return }
        guard !runtime.isRunning else {
            lastError = "\(runningVersionID ?? "游戏") 还在运行，先退出再切版本"
            return
        }
        guard registry.isLaunchable(version) else {
            lastError = "\(version.id) 的二进制不在包里（或清单未登记），无法启动"
            Log.shared.error("不可启动：\(version.id)")
            return
        }

        isBusy = true
        lastError = nil
        statusText = "校验登录…"
        GameOverlay.show()
        runningVersionID = version.id

        let binURL = registry.binaryURL(version)
        let mb = Int(memoryMB)
        let scale = UIScreen.main.scale
        let size = UIScreen.main.bounds.size
        let w = Int(size.width * scale)
        let h = Int(size.height * scale)

        // 捕获局部常量，避免在后台线程触碰 MainActor 状态
        let rt = runtime
        let st = storage
        let authRef = auth

        Task(priority: .userInitiated) {
            do {
                let session = try await authRef.validSessionOrRefresh()
                self.statusText = "准备隔离目录…"
                _ = try st.prepare(version.id)
                // 把「帧率 / 渲染距离 / vsync」写进该版本的 options.txt，尊重已有存档与其他设置
                try st.applyPerformance(version.id,
                                        maxFps: Int(self.maxFps),
                                        vsync: self.vsync,
                                        renderDistance: Int(self.renderDistance))

                self.statusText = "启动 \(version.id)…"

                let error: Error? = await withCheckedContinuation { (cont: CheckedContinuation<Error?, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        do {
                            try rt.start(version: version, binaryURL: binURL, storage: st,
                                         session: session, memoryMB: mb, width: w, height: h,
                                         maxFps: Int(self.maxFps),
                                         renderDistance: Int(self.renderDistance),
                                         vsync: self.vsync)
                            cont.resume(returning: nil)
                        } catch {
                            cont.resume(returning: error)
                        }
                    }
                }
                if let error {
                    let msg = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                    self.lastError = msg
                    self.statusText = "启动失败"
                    Log.shared.error(msg)
                } else {
                    GameOverlay.hide()
                self.statusText = "\(version.id) 已退出"
                }
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                self.lastError = msg
                self.statusText = "启动失败"
                Log.shared.error(msg)
            }
            GameOverlay.hide()
            self.runningVersionID = nil
            self.isBusy = false
        }
    }

    /// 启动按钮统一入口：先体检，再启动。
    /// 预检不过就把「缺哪一条」原样摆出来，而不是让按钮灰着或者点了黑屏。
    func beginLaunch(_ version: GameVersion, registry: VersionRegistry) {
        guard !isBusy else { return }
        guard !runtime.isRunning else {
            lastError = "\(runningVersionID ?? "游戏") 还在运行，先退出再切版本"
            return
        }

        let sandboxAssets: URL? = {
            let u = storage.assetsDir(version.id)
            return FileManager.default.fileExists(atPath: u.appendingPathComponent("objects").path) ? u : nil
        }()

        let report = Preflight.run(version: version,
                                   binaryURL: registry.binaryURL(version),
                                   bundledAssets: registry.assetsURL(version),
                                   sandboxAssets: sandboxAssets,
                                   session: auth.session,
                                   registered: version.builtWith != "未登记")
        preflight = report
        Log.shared.info("预检 \(version.id)：\(report.summary)")

        guard report.canLaunch else {
            statusText = "预检未通过"
            lastError = report.blocking.map { "\($0.title)：\($0.detail)" }.joined(separator: "\n")
            return
        }
        launch(version)
    }

    func stopGame() {
        runtime.requestShutdown()
        statusText = "已请求退出游戏"
    }

    func wipe(_ version: GameVersion) {
        do {
            try storage.wipe(version.id)
            statusText = "已清除 \(version.id) 的本地数据（存档已删）"
            Log.shared.info("wipe \(version.id)")
        } catch {
            lastError = "清除失败：\(error.localizedDescription)"
        }
    }

    func bytesText(_ version: GameVersion) -> String {
        let b = storage.sizeBytes(version.id)
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f.string(fromByteCount: b)
    }
}
