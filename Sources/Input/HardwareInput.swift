import Foundation
import UIKit
import GameController

/// 外接键鼠适配（蓝牙键盘、妙控板/鼠标、手柄）。
///
/// 两套来源，最终都汇到 InputBridge：
///   · UIKey（iPad 硬件键盘 / 妙控键盘）—— 走 UIKit 的 pressesBegan/Ended
///   · GCMouse / GCKeyboard（iOS 14+）—— 原始位移和按键，比 UIKey 更适合游戏
final class HardwareInput: UIViewController {

    private var observers: [NSObjectProtocol] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        connectKeyboard()
        connectMouse()
    }

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    // MARK: UIKey（硬件键盘）

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for p in presses {
            if let key = p.key { InputBridge.shared.key(map(key), down: true) }
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for p in presses {
            if let key = p.key { InputBridge.shared.key(map(key), down: false) }
        }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        pressesEnded(presses, with: event)
    }

    private func map(_ key: UIKey) -> Int {
        switch key.keyCode {
        case .keyboardSpacebar: return GL.space
        case .keyboardEscape: return GL.esc
        case .keyboardReturnOrEnter: return GL.enter
        case .keyboardTab: return GL.tab
        case .keyboardDeleteOrBackspace: return GL.backspace
        case .keyboardLeftShift, .keyboardRightShift: return GL.shift
        case .keyboardLeftControl, .keyboardRightControl: return GL.control
        case .keyboardW: return GL.w
        case .keyboardA: return GL.a
        case .keyboardS: return GL.s
        case .keyboardD: return GL.d
        case .keyboardE: return GL.e
        case .keyboardT: return GL.t
        case .keyboardQ: return GL.q
        case .keyboardR: return GL.r
        case .keyboardF3: return GL.f3
        case .keyboardF5: return GL.f5
        default:
            return 0   // 未映射的键不送，别乱塞
        }
    }

    // MARK: GCMouse / GCKeyboard（原始输入）

    private func connectKeyboard() {
        // GCKeyboardInput.keyChangedHandler 的参数类型在不同 SDK 里不一致，硬挂编不过
        observers.append(NotificationCenter.default.addObserver(
            forName: .GCKeyboardDidConnect, object: nil, queue: .main) { _ in
            Log.shared.info("GCKeyboard connected (using UIKey path)")
        })
    }

    private func connectMouse() {
        GCMouse.mice().forEach { attach($0) }
        observers.append(NotificationCenter.default.addObserver(
            forName: .GCMouseDidConnect, object: nil, queue: .main) { note in
            guard let m = note.object as? GCMouse else { return }
            self.attach(m)
        })
    }

    private func attach(_ mouse: GCMouse) {
        let input = mouse.mouseInput
        // 鼠标移动 → 视角增量（游戏是抓取模式，正好就是相对位移）
        input?.mouseMovedHandler = { _, dx, dy in
            InputBridge.shared.look(dx: CGFloat(dx), dy: CGFloat(dy))
        }
        input?.leftButton.pressedChangedHandler = { _, _, pressed in
            InputBridge.shared.mouse(button: 0, down: pressed)
        }
        input?.rightButton?.pressedChangedHandler = { _, _, pressed in
            InputBridge.shared.mouse(button: 2, down: pressed)
        }
        input?.middleButton?.pressedChangedHandler = { _, _, pressed in
            InputBridge.shared.mouse(button: 1, down: pressed)
        }
        input?.scroll.valueChangedHandler = { _, _, value in
            InputBridge.shared.scroll(CGFloat(value))
        }
    }

    private static func gcKeyCode(_ key: GCKeyCode) -> Int? {
        switch key {
        case .keyW: return GL.w
        case .keyA: return GL.a
        case .keyS: return GL.s
        case .keyD: return GL.d
        case .keyE: return GL.e
        case .keyT: return GL.t
        case .keyQ: return GL.q
        case .keyR: return GL.r
        case .spacebar: return GL.space
        case .escape: return GL.esc
        case .returnOrEnter: return GL.enter
        case .tab: return GL.tab
        case .deleteOrBackspace: return GL.backspace
        case .leftShift, .rightShift: return GL.shift
        case .leftControl, .rightControl: return GL.control
        case .F3: return GL.f3
        case .F5: return GL.f5
        default: return nil
        }
    }
}
