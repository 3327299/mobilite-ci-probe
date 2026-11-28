import Foundation
import CoreGraphics

/// 屏幕按键布局 —— 照 Amethyst(iOS 版 Pojav) 的默认布局抄的键位与相对位置，
/// 参考 Natives/customcontrols/CustomControlsUtils.m 里的 generateAndSaveDefaultControl()。
/// 位置全部用「屏幕宽高的比例」存，横竖屏都不至于跑到屏幕外。
enum ControlAction {
    case key(Int)              // GLFW 键码
    case mouse(Int)            // 0=左 1=中 2=右
    case special(Special)

    enum Special { case hideGUI, virtualMouse, keyboard, drawer }
}

struct ControlButtonSpec: Identifiable {
    let id: String
    let label: String
    let action: ControlAction
    /// 中心点（0…1，相对屏幕宽 / 高）
    let cx: CGFloat
    let cy: CGFloat
    /// 直径（相对屏幕宽）
    let diameter: CGFloat
    let style: Style

    enum Style { case round, pill }
}

enum ControlLayout {

    /// 主界面常驻键（Amethyst 默认布局的等价版）
    static let main: [ControlButtonSpec] = [
        // 右下：Jump / Shift(潜行) / Sprint(疾跑) 竖着一列，跟 Pojav 一样
        .init(id: "jump", label: "⬆︎", action: .key(GL.space), cx: 0.905, cy: 0.760, diameter: 0.150, style: .round),
        .init(id: "shift", label: "潜行", action: .key(GL.shift), cx: 0.905, cy: 0.590, diameter: 0.115, style: .round),
        .init(id: "sprint", label: "疾跑", action: .key(GL.control), cx: 0.905, cy: 0.455, diameter: 0.115, style: .round),
        // 右中：左右键
        .init(id: "lmb", label: "左键", action: .mouse(0), cx: 0.780, cy: 0.560, diameter: 0.125, style: .round),
        .init(id: "rmb", label: "右键", action: .mouse(2), cx: 0.780, cy: 0.700, diameter: 0.125, style: .round),
        // 右上：暂停 / 背包 / 隐藏 GUI
        .init(id: "pause", label: "暂停", action: .key(GL.esc), cx: 0.965, cy: 0.090, diameter: 0.105, style: .round),
        .init(id: "inv", label: "背包", action: .key(GL.e), cx: 0.845, cy: 0.090, diameter: 0.100, style: .round),
        .init(id: "hidegui", label: "隐藏", action: .special(.hideGUI), cx: 0.735, cy: 0.090, diameter: 0.090, style: .round),
    ]

    /// 左上「更多」抽屉：第三视角 / 调试 / 聊天 / 键盘 / 玩家列表
    static let drawer: [ControlButtonSpec] = [
        .init(id: "f5", label: "视角", action: .key(GL.f5), cx: 0.135, cy: 0.085, diameter: 0.000, style: .pill),
        .init(id: "f3", label: "调试", action: .key(GL.f3), cx: 0.250, cy: 0.085, diameter: 0.000, style: .pill),
        .init(id: "chat", label: "聊天", action: .key(GL.t), cx: 0.355, cy: 0.085, diameter: 0.000, style: .pill),
        .init(id: "kbd", label: "键盘", action: .special(.keyboard), cx: 0.460, cy: 0.085, diameter: 0.000, style: .pill),
        .init(id: "tab", label: "列表", action: .key(GL.tab), cx: 0.550, cy: 0.085, diameter: 0.000, style: .pill),
    ]

    /// 摇杆
    static let joystick = (cx: 0.130 as CGFloat, cy: 0.740 as CGFloat, diameter: 0.300 as CGFloat)
}
