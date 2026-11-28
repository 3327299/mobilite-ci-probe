import Foundation
import UIKit

/// 触摸/键鼠 → GLFW 事件。
///
/// 分工：Swift 只负责「产生事件」，事件的真正消费方是版本二进制里的 GLFW 桥
/// （bridge/glfw-ios/GLFWIos.m 的输入环形队列 + 版本里的 GLFW.java 轮询）。
/// 用 dlsym 而不是 @_silgen_name：壳和版本二进制是分开链接的，硬链接会直接链接失败。
final class InputBridge {
    static let shared = InputBridge()

    /// 按下中的键（glfwGetKey 要问这个）
    private(set) var heldKeys: Set<Int> = []
    private(set) var heldButtons: Set<Int> = []
    /// 光标（像素，左上原点）
    private(set) var cursor: CGPoint = .zero
    /// MC 的鼠标抓取模式：true = 送「相对位移」，false = 送「绝对位置」
    var grabbed = true

    private var handle: UnsafeMutableRawPointer?
    private var pushFn: (@convention(c) (Int32, Int32, Int32, Double, Double) -> Void)?
    private var warned = false

    func attach(to versionHandle: UnsafeMutableRawPointer?) {
        handle = versionHandle
        pushFn = nil
        if let h = versionHandle, let sym = dlsym(h, "MobiInputPush") {
            pushFn = unsafeBitCast(sym, to: (@convention(c) (Int32, Int32, Int32, Double, Double) -> Void).self)
        } else if let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "MobiInputPush") {
            pushFn = unsafeBitCast(sym, to: (@convention(c) (Int32, Int32, Int32, Double, Double) -> Void).self)
        } else if !warned {
            warned = true
            Log.shared.info("输入队列未接上：版本二进制里还没有导出 MobiInputPush（AOT 那一步的活）")
        }
    }

    func detach() {
        handle = nil
        pushFn = nil
        heldKeys.removeAll()
        heldButtons.removeAll()
    }

    // MARK: 产生事件

    func key(_ code: Int, down: Bool) {
        if down { heldKeys.insert(code) } else { heldKeys.remove(code) }
        push(0, Int32(code), down ? 1 : 0)
    }

    func mouse(button: Int, down: Bool) {
        if down { heldButtons.insert(button) } else { heldButtons.remove(button) }
        push(1, Int32(button), down ? 1 : 0)
    }

    /// 视角拖动：抓取模式下 MC 要的是相对增量，屏幕坐标换成像素
    func look(dx: CGFloat, dy: CGFloat) {
        let scale = UIScreen.main.scale
        let pdx = Double(dx * scale)
        let pdy = Double(dy * scale)
        if grabbed {
            let nx = cursor.x + dx
            let ny = cursor.y + dy
            cursor = CGPoint(x: nx, y: ny)
            push(2, 1, 0, pdx, pdy)   // a=1 表示这块是增量
        } else {
            cursor = CGPoint(x: cursor.x + dx, y: cursor.y + dy)
            push(2, 0, 0, Double(cursor.x * scale), Double(cursor.y * scale))
        }
    }

    /// 绝对定位（点击 UI 用）；同时顺手送一次光标位置
    func moveCursor(to p: CGPoint) {
        let scale = UIScreen.main.scale
        cursor = p
        push(2, 0, 0, Double(p.x * scale), Double(p.y * scale))
    }

    func scroll(_ dy: CGFloat) {
        push(3, 0, 0, Double(dy), 0)
    }

    private func push(_ type: Int32, _ a: Int32, _ b: Int32, _ x: Double = 0, _ y: Double = 0) {
        guard let f = pushFn else { return }
        f(type, a, b, x, y)
    }
}

/// GLFW 键码（只要用到的那批，3.3 的编号）
enum GL {
    static let space = 32, esc = 256, enter = 257, tab = 258
    static let backspace = 259, f3 = 292, f5 = 294
    static let w = 87, a = 65, s = 83, d = 68, e = 69, t = 84, q = 81, r = 82
    static let shift = 340, control = 341
}
