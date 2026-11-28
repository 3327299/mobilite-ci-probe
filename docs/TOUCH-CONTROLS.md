# 触摸控件 / 键鼠适配（照 Amethyst 抄的那部分）

来源：`Amethyst-iOS-complete.zip` → `Natives/customcontrols/*`（ObjC 实现）+ 
`Natives/customcontrols/CustomControlsUtils.m` 里的 `generateAndSaveDefaultControl()`（默认键位）。

## 默认键位对照

| Amethyst 键 | keycodes | 位置（相对屏幕） | 我们这边 |
|---|---|---|---|
| 摇杆 | 八向 → W/A/S/D | 左下 0.13 / 0.74 | ✅ 死区 0.18，支持斜向 |
| Jump | SPACE | 右下 0.905 / 0.760 | ✅ |
| Shift（潜行） | LEFT_SHIFT | 右下 0.905 / 0.590 | ✅ |
| Sprint（疾跑） | LEFT_CONTROL | 右下 0.905 / 0.455 | ✅ |
| Left / Right Click | 鼠标左/右 | 右中 0.78 / 0.56、0.70 | ✅（中键省掉了） |
| Inventory | E | 0.845 / 0.090 | ✅ |
| Pause / Exit | ESCAPE | 0.965 / 0.090 | ✅ |
| Hide GUI | SPECIALBTN_TOGGLECTRL | 0.735 / 0.090 | ✅（切显示/隐藏） |
| Drawer「More」 | — | 左上 0.045 | ✅ 展开：视角 F5 / 调试 F3 / 聊天 T / 键盘 / 列表 TAB |

## 数据流（这是「抄」和「搬」的分界）

Amethyst：`ControlButton` → `AWTInputBridge_nativeSendData(...)` → **JNI** → `org.lwjgl.glfw.GLFW`。

我这套：`TouchControlsView` → `InputBridge`（dlsym 找 `MobiInputPush`）→ `GLFWIos.m` 里的**环形队列**
（单生产者 / 单消费者，1024 槽）→ Java 的 `GLFW.pollInput()` 每帧排空 → 调 MC 注册的
`GLFWKeyCallbackI / GLFWCursorPosCallbackI / GLFWMouseButtonCallbackI / GLFWScrollCallbackI`。

仓库里没有 JNI，所以中间那层必须换掉 —— 这就是不能直接搬 Amethyst 的原因。

## 外接键鼠

- 硬件键盘：`UIKey`（pressesBegan/Ended）+ `GCKeyboard.keyChangedHandler` 双路，都映射到同一个键码表
- 鼠标：`GCMouse.mouseMovedHandler` 给的是**原始位移**，正好对应游戏里的抓取模式（送相对增量）
- 手柄的摇杆/扳机还没接（Amethyst 走的是 `ControllerInput.m`，我要接得再读一遍它）

## 现状（别当成已完成）

- 触摸层、布局、事件队列、Java 回调：代码都在，**没编译过、没上过真机**。
- 真正能进游戏的前提还是那个：版本二进制得先在 macOS 上 AOT 编出来，并且导出 `MobiInputPush`。
  编不出来，这层就是画在屏幕上的装饰。
