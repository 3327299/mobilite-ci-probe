import SwiftUI
import UIKit

/// 游戏运行时盖在上面的那层窗口（触摸控件 + 硬件键鼠）。
///
/// 为什么不塞进启动器自己的视图层级：MobiVM 的游戏会自己建 UIWindow 渲染 GL，
/// 想要稳定盖住它，就再开一个更高 windowLevel 的窗口，背景透明。
enum GameOverlay {

    private static var window: UIWindow?
    private static var hardware: HardwareInput?

    static func show() {
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else {
            Log.shared.error("没有前台 UIWindowScene，触摸层挂不上")
            return
        }

        let host = UIHostingController(rootView: TouchControlsView())
        host.view.backgroundColor = .clear

        let hw = HardwareInput()
        host.addChild(hw)
        hw.view.frame = host.view.bounds
        hw.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.addSubview(hw.view)
        hw.didMove(toParent: host)

        let w = UIWindow(windowScene: scene)
        w.rootViewController = host
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        w.isHidden = false
        window = w
        hardware = hw
        Log.shared.info("触摸控件层已挂上")
    }

    static func hide() {
        window?.isHidden = true
        window = nil
        hardware = nil
        InputBridge.shared.detach()
    }
}
