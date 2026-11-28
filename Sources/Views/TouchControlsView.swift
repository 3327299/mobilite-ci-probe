import SwiftUI

/// 全屏悬浮的触屏操作层，盖在游戏画面上。
///
/// 三层结构（自下而上）：
///   1. 视角区：透明，拖一下就是转视角（送相对位移给游戏，等价于鼠标移动）
///   2. 摇杆：拖拽方向 → W/A/S/D，支持斜向
///   3. 按键：按下 / 抬起分别送事件，按下去不放就是长按
struct TouchControlsView: View {
    @State private var visible = true
    @State private var drawerOpen = false
    @State private var joystickOffset: CGSize = .zero
    @State private var joystickKeys: Set<Int> = []

    private let input = InputBridge.shared

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack {
                lookLayer(size: geo.size)
                    .allowsHitTesting(visible)

                if visible {
                    joystick(w: w, h: h)

                    ForEach(ControlLayout.main) { b in
                        button(b, w: w, h: h)
                    }

                    drawerToggle(w: w, h: h)
                    if drawerOpen {
                        ForEach(ControlLayout.drawer) { b in
                            pill(b, w: w, h: h)
                        }
                    }
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: 视角

    private func lookLayer(size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        // 相对上一帧的增量：DragGesture 给的是累计位移，用 translation 之差
                        let dx = v.translation.width - lastLook.width
                        let dy = v.translation.height - lastLook.height
                        lastLook = v.translation
                        input.look(dx: dx, dy: dy)
                    }
                    .onEnded { _ in lastLook = .zero }
            )
    }

    @State private var lastLook: CGSize = .zero

    // MARK: 摇杆

    private func joystick(w: CGFloat, h: CGFloat) -> some View {
        let d = ControlLayout.joystick.diameter * w
        let center = CGPoint(x: ControlLayout.joystick.cx * w, y: ControlLayout.joystick.cy * h)
        return ZStack {
            Circle()
                .fill(Color.black.opacity(0.25))
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
            Circle()
                .fill(Color.white.opacity(0.35))
                .frame(width: d * 0.42, height: d * 0.42)
                .offset(joystickOffset)
        }
        .frame(width: d, height: d)
        .position(center)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let maxR = d * 0.36
                    var o = v.translation
                    let len = max(1, hypot(o.width, o.height))
                    if len > maxR { o = CGSize(width: o.width / len * maxR, height: o.height / len * maxR) }
                    joystickOffset = o
                    applyJoystick(o, maxR: maxR)
                }
                .onEnded { _ in
                    joystickOffset = .zero
                    joystickKeys.forEach { input.key($0, down: false) }
                    joystickKeys.removeAll()
                }
        )
    }

    /// 死区 + 八向：斜着推就是 W+D，MC 里能斜着跑
    private func applyJoystick(_ o: CGSize, maxR: CGFloat) {
        let dead: CGFloat = 0.18
        let nx = o.width / maxR, ny = -o.height / maxR
        var want: Set<Int> = []
        if hypot(nx, ny) > dead {
            if nx < -0.35 { want.insert(GL.a) }
            if nx > 0.35 { want.insert(GL.d) }
            if ny > 0.35 { want.insert(GL.w) }
            if ny < -0.35 { want.insert(GL.s) }
        }
        if want == joystickKeys { return }
        for k in joystickKeys.subtracting(want) { input.key(k, down: false) }
        for k in want.subtracting(joystickKeys) { input.key(k, down: true) }
        joystickKeys = want
    }

    // MARK: 按键

    private func button(_ b: ControlButtonSpec, w: CGFloat, h: CGFloat) -> some View {
        let d = b.diameter * w
        return Text(b.label)
            .font(.system(size: max(11, d * 0.28), weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: d, height: d)
            .background(Circle().fill(Color.black.opacity(0.40)))
            .overlay(Circle().stroke(Color.white.opacity(0.30), lineWidth: 1))
            .position(x: b.cx * w, y: b.cy * h)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in fire(b.action, down: true) }
                    .onEnded { _ in fire(b.action, down: false) }
            )
    }

    private func pill(_ b: ControlButtonSpec, w: CGFloat, h: CGFloat) -> some View {
        Text(b.label)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.42)))
            .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
            .position(x: b.cx * w, y: b.cy * h)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in fire(b.action, down: true) }
                    .onEnded { _ in fire(b.action, down: false) }
            )
    }

    private func drawerToggle(w: CGFloat, h: CGFloat) -> some View {
        Text(drawerOpen ? "×" : "更多")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(Color.black.opacity(0.45)))
            .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
            .position(x: 0.045 * w + 28, y: 0.085 * h)
            .onTapGesture { drawerOpen.toggle() }
    }

    /// 同一个 action 会被 onChanged 反复触发；按下的状态用集合去重，避免连发 keyDown
    @State private var downActions: Set<String> = []

    private func fire(_ a: ControlAction, down: Bool) {
        let tag = "\(a)"
        if down {
            guard !downActions.contains(tag) else { return }
            downActions.insert(tag)
        } else {
            downActions.remove(tag)
        }

        switch a {
        case .key(let code): input.key(code, down: down)
        case .mouse(let btn): input.mouse(button: btn, down: down)
        case .special(let s):
            guard down else { return }
            switch s {
            case .hideGUI: visible.toggle()
            case .virtualMouse: input.grabbed.toggle()
            case .keyboard: UIApplication.shared.sendAction(#selector(UIResponder.becomeFirstResponder), to: nil, from: nil, for: nil)
            case .drawer: drawerOpen.toggle()
            }
        }
    }
}
