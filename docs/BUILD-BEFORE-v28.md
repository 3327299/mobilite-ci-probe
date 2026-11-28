# 构建前必读（v28）

这一版把「会白烧一次 macOS 配额」的四处硬阻塞补掉了。**它们都只能靠静态审查，
本机没有 Xcode，ObjC 一次编译过的把握来自代码本身简单，不来自编译验证。**

## 一、v28 补掉的四处

### 1. GLFW 的 ObjC 实现根本没进构建

`bridge/glfw-ios/GLFWIos.m` 之前只有 `probes/MobiProbe` 编，启动器工程 `sources`
里只有 `Sources`，framework 也不编 ObjC。而 `GLFW.java` 是
`@NativeClass("MobiGLFW")` + `@Method("startWithWidth:height:scale:")`，
运行时进程里没有这个类，`glfwCreateWindow` 必然失败。

修法：`project.yml` 的 `sources` 加 `bridge/glfw-ios`。

### 2. 没有可用的 EGL

`loadEGL` 依次找 `@rpath/libmobileglues.dylib`、`@rpath/libtinygl4angle.dylib`
（仓库里都没有），兜底 `/System/Library/Frameworks/OpenGLES.framework/OpenGLES`
—— 系统 OpenGLES **不导出任何 `egl*` 符号**，所以永远停在 "EGL 符号不全"。

修法：新增 `bridge/glfw-ios/MobiEGL.m`，一个 EGL 1.4 的迷你实现，底层是
`EAGLContext`（ES3，失败退 ES2）+ `CAEAGLLayer`：

| EGL | 实现 |
|---|---|
| `eglGetDisplay` / `eglInitialize` | 单例 display，报 1.4 |
| `eglChooseConfig` | 单 config；深度 24 / 模板 8 跟随属性表 |
| `eglCreateWindowSurface` | `renderbufferStorage:fromDrawable:` + 深度模板 renderbuffer + `glFramebufferRenderbuffer`（FBO 0）|
| `eglCreateContext` | `EAGLContext` ES3（不支持时退 ES2）|
| `eglMakeCurrent` | `[EAGLContext setCurrentContext:]` |
| `eglSwapBuffers` | 绑 color renderbuffer + `presentRenderbuffer` |
| `eglGetProcAddress` | `dlsym(RTLD_DEFAULT, name)`（OpenGLES 是正常链接的）|

**为什么不用 Amethyst 里的 ANGLE**：那套是 `libEGL.framework` + `libGLESv2.framework`，
而我们的 `GLCore` 是**静态绑到系统 OpenGLES** 的。两套实现混用会让
context 和 draw call 属于不同驱动，状态全废。所以 EGL 和 GL 必须同源——
现在两边都是系统 OpenGLES ES3。

符号不走 `dlsym(RTLD_DEFAULT)` 找自己：`MobiEGL.m` 导出 `MobiEglSymbol(name)`
查表，`GLFWIos.m` 的 `+sym:` 内建优先。这样和二进制导出策略无关。

### 3. iOS 13+/26 的 `keyWindow` 是 nil

`UIApplication.keyWindow` 在 scene-based App 里基本恒为 nil，而原代码在没有窗口时
`[[UIWindow alloc] initWithFrame:]` 且**不挂 UIWindowScene** —— 这种窗口永远不会显示，
表现就是黑屏假死。

修法：`MobiHostWindow()` 按 `connectedScenes` → `UIWindowScene` → `windows`（优先
`isKeyWindow`）取窗口；没有窗口时用 `initWithWindowScene:` 建并 `makeKeyAndVisible`。
视图挂到 `rootViewController.view`，`autoresizingMask` 跟随。

### 4. UIKit 在后台队列创建

`AppModel` 把 `rt.start` 丢进 `DispatchQueue.global`，原来 `UIWindow/UIView/CAEAGLLayer`
都在非主线程建。修法：`+startup:scale:` 检测主线程，不在就
`dispatch_sync(dispatch_get_main_queue())` 再进 `+setupOnMain:scale:`；
`+setSize:`、`+shutdown` 同样加了主线程保护。

## 二、顺手一起修的两处

- **Retina 比例**：Java 侧 `glfwCreateWindow` 传的 `scale` 恒为 1.0，原来直接拿去当
  `contentsScale`，@3x 机器上 drawable 只有 393×852。现在取
  `win.screen.nativeScale`（≤1 时退 `UIScreen.mainScreen.scale`），并在
  `eglCreateWindowSurface` 后用 `glGetRenderbufferParameteriv` 的真实像素覆盖
  `gFBW/gFBH`；`glfwGetFramebufferSize` 读的就是这两个值。
- **`gLayer.drawableSize` 报错**：`CAEAGLLayer` 没有 `drawableSize`（那是
  `CAMetalLayer` 的属性），原来的 `+framebufferSize/+framebufferWidth/+framebufferHeight`
  在换成 EAGL 后会 unrecognized selector。已改成显式 `gFBW/gFBH`。
- **输入符号导出**：Swift 侧 `InputBridge` 用 `dlsym(RTLD_DEFAULT, "MobiInputPush")`
  找输入队列入口，ObjC 符号现在编进 App，但需要
  `-Wl,-export_dynamic` 才保证能被 dlsym 找到，已加到 `OTHER_LDFLAGS`。

## 三、构建要求

**两步走**：先 `aot=0` 跑一次（约 10 分钟，只验 ObjC/Swift/链接），过了再 `aot=1, scope=full`。
workflow 已在 AOT 之前插了 `ObjC/Swift 编译冒烟`，编译错误 2 分钟暴露，不再等两小时。

- Actions → `Build MobiLite IPA` → `version=1.21.4`、`aot=1`、`scope=full`、`robovm=3.0.1`
- 必须是 macOS runner（MobiVM AOT 最后一步靠 Xcode clang/lipo）
- macos-15 + Xcode 16 + JDK21 + JDK8 + gradle 8.8 + xcodegen；timeout 300 分钟
- full = 8956 个类，gradle 堆 6g，首编预计 1–2 小时
- 产物：`MobiLite-1.21.4-unsigned.ipa` + `versions.json` + `pipeline/build/**/*.log`
- 装设备前必须整包重签（免费证书 7 天），**内嵌 GameRuntime 必须一起签**

## 四、判读

- gradle 退出码非 0 不等于失败：`robovmInstall` 的 `bitcode_strip` 收尾会炸，
  后面 3b/3c 有自愈（复用已链接二进制重打包）。只看 4b 三行证物。
- `stubs.log`：热路径缺口必须 0，冷路径点名属正常。
- 运行回显 rc：0 正常 / 1 入口没到 / 2 入口异常 / 3 参数目录 / 4 Main 异常 / 6 窄口径。
  full 下不该再出现 6。
- App 日志里现在应能看到：
  - `[MobiGLFW] EGL = built-in EAGL (system OpenGLES ES3)`
  - `[MobiGLFW] 上下文就绪（EAGL ES3，drawable 1179x2556 @3.00x）`（数值随机器）
  - 然后才是 MC 自己的日志行。

## 五、这次的残余风险（诚实清单）

1. **ObjC 只能 CI 首编**：`GLFWIos.m` / `MobiEGL.m` 在本机没有编译验证。
   已做：括号/字符串/注释完整性的脚本核对、方法签名逐条对 `GLFW.java` 的 `@Method`
   列表、`EAGLContext` API 只用公开且长期稳定的那几个。
2. **ES 3.0 与 MC 1.21 要的 GL 3.2 差距**：`glDrawElementsBaseVertex`、几何/曲面细分、
   `glMapBuffer` 全语义仍缺失或近似；`glDrawPixels/glGetTexImage/glGetTexLevelParameteri` 仍 throw。
3. **shader 语义**：`#version 300 es` 改写只在文本层验证过，驱动报错会带行号。
4. **`System.exit` / `ProcessHandle`** 在 framework 进程里的行为未验证。
5. **字体**：纯 Java 引擎，4x4 超采样，首次建图集可能卡几秒（慢，不是死锁）；
   CFF(OTF) 无字模。

---

## v31 追加：三处 ObjC 编译错误（CI 12:01 首次编译的真实报错）

| 报错 | 根因 | 修法 |
|---|---|---|
| `MobiEGL.m:281: use of undeclared identifier 'RTLD_DEFAULT'` | 只通过 Foundation 模块间接看到 `dlsym`，`RTLD_DEFAULT` 这个宏没进预处理 | `#include <dlfcn.h>` + `#ifndef RTLD_DEFAULT #define RTLD_DEFAULT ((void *)-2)` |
| `GLFWIos.m:259: property 'frame' not found on object of type '__strong id'` | `static id gLayer;`，`id` 上不能点 `frame/contentsScale` | 改成 `static CALayer *gLayer;`（CAEAGLLayer / CAMetalLayer 都是它的子类，赋值不用改） |
| `GLFWIos.m:300: expected method body` + `323: missing '@end'` | 主 `@implementation` 里留了一行带分号的 `+ (void)pushEventType:...;` 方法**声明**（真正实现在后面的 category） | 删掉那一行声明 |

顺带加了 `#import <dispatch/dispatch.h>`（`dispatch_sync` 不再依赖 Foundation 的隐式传递）。

这三处都只在 ObjC 里，不碰 Java/流水线，重新构建不需要改任何脚本。
