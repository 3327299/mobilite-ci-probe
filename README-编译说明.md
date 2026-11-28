# MobiLite v29 · 可编译源码包（内置 MC 1.21.4 运行时）

路线固定：**MobiVM AOT（robovm 3.0.1）+ JvmDowngrader 全量降到 class 52 + Swift 启动器壳**。
不用 JIT、不越狱、不用企业证书；产物是**未签名 IPA**，装设备前必须自己重签。

## 一、构建：一次就够

直接点 `aot=1, scope=full, robovm=3.0.1, version=1.21.4`，1–2 小时。

`build-ipa.yml` 在 **AOT 之前**插了一步 `ObjC/Swift 编译冒烟`：编译错误 2 分钟就暴露，
不会等两小时 AOT 跑完才炸。所以 `aot=0` 不再是必需的前置——它只用于"我想单独验壳"，
此时两道门禁（运行时 / 体积）会因为 `inputs.aot == '1'` 不成立而自动跳过。

## 二、这版补掉的四堵墙（都会让 full 白跑）

| # | 问题 | 修法 |
|---|---|---|
| 1 | `bridge/glfw-ios/GLFWIos.m` 只被探针工程编，启动器没有 → `@NativeClass("MobiGLFW")` 找不到类 | `project.yml` 的 `sources` 加 `bridge/glfw-ios` |
| 2 | 没有可用 EGL：MobileGlues/ANGLE 的 dylib 仓库里没有，系统 OpenGLES 不导出 `egl*` | 新增 `MobiEGL.m`：EGL 1.4 over `EAGLContext`(ES3→ES2) + `CAEAGLLayer`，和 `GLCore` 同源系统 GLES |
| 3 | iOS 13+/26 `keyWindow` 为 nil，自建 UIWindow 没挂 scene → 黑屏假死 | `MobiHostWindow()` 走 `connectedScenes → UIWindowScene → windows`，缺失时 `initWithWindowScene:` |
| 4 | UIKit 在后台队列创建（`AppModel` 把 `rt.start` 丢到 global queue） | `+startup:` 检测主线程，不在就 `dispatch_sync` 到主队列；`setSize`/`shutdown` 同样保护 |

顺手三处：Retina（`scale` 取 `screen.nativeScale`，建 surface 后用 renderbuffer 真实像素覆盖）、
`CAEAGLLayer` 没有 `drawableSize`（改显式宽高）、`-Wl,-export_dynamic`（Swift 侧 `dlsym`
找 `MobiInputPush`）。

## 三、门禁：2MB 的“成功”不会再出现

workflow 里加了两道硬门禁，任一不过直接红：

1. **门禁 · 必须有内置运行时**（AOT 之后）：`Frameworks/Versions/<ver>` 下找不到 `GameRuntime`，
   或 `verify_framework.py` 返回非 0，直接 `::error::` + exit 1。
2. **门禁 · IPA 体积**（打包之后）：`MobiLite-<ver>-unsigned.ipa` 小于 8,000,000 字节
   （壳约 2MB、带运行时约 14MB）直接失败，并把包内 `Frameworks/Versions` 列表打出来。

以前 AOT 步骤是 `continue-on-error: true`，失败也照常出壳，于是拿到 2MB 的包还以为是成功。
现在失败就是失败，不用再靠体积去猜。

## 四、判读：别被退出码骗

- gradle 退出码非 0 **不等于失败**：`robovmInstall` 的 `bitcode_strip` 收尾会炸，
  后面 3b/3c 会复用已链接二进制重新组包。只看 4b 的三行证物（字节数 / arm64 Mach-O / bundle 完整）。
- `stubs.log`：热路径缺口必须 **0**，冷路径点名属正常。
- 运行回显 rc：`0` 正常 / `1` 入口没到 / `2` 入口异常 / `3` 参数目录 / `4` Main 异常 / `6` 窄口径。full 下不该再出现 6。
- App 日志里先出现这两行，才说明窗口和 GL 上下文真的建起来了：

```
[MobiGLFW] EGL = built-in EAGL (system OpenGLES ES3)
[MobiGLFW] 上下文就绪（EAGL ES3，drawable 1179x2556 @3.00x）
```

若看到 `EGL 符号不全` 或 `找不到可用的 UIWindowScene`，把这两句原文连同前后 20 行贴回来。

## 四、装设备

未签名 IPA 必须整包重签（免费证书 7 天）。**内嵌的 `GameRuntime` 必须一起签**，
只签外层会在 dlopen 时被系统杀掉。包内 `Frameworks/Versions/1.21.4/` 不要手动改结构。

## 五、包内文档

| 文件 | 内容 |
|---|---|
| `docs/BUILD-BEFORE-v28.md` | 构建前必读：四处修复细节 + 残余风险清单 |
| `docs/BRIDGE-LWJGL.md` | LWJGL 替身层：80 类/292 方法覆盖、FreeType 纯 Java 引擎、GLSL 300es 改写 |
| `docs/AOT-BUILD-NOTES.md` | AOT 打包的坑（Info.plist / robovmInstall / 自愈分支）|
| `docs/JAVA21-GAP.md` | 2.3.26 缺 209 类 / 3.0.1 缺 84 类的实测数据 |
| `docs/ARCHITECTURE.md` `docs/PIPELINE.md` | 壳与流水线结构 |
| `docs/AUTH.md` `docs/VERSION-ISOLATION.md` `docs/TOUCH-CONTROLS.md` | 登录、多版本隔离、触摸键位 |

## 六、仍未验证（诚实清单）

1. ObjC 本机无 Xcode，只能靠 CI 首编（冒烟步骤就是为这个）。
2. ES 3.0 与 MC 1.21 要的 GL 3.2 差距：`glDrawElementsBaseVertex`、几何/曲面细分、`glMapBuffer` 全语义。
3. shader 语义只在文本层验证，驱动报错会带行号。
4. `System.exit` / `ProcessHandle` 在 framework 进程里的行为。
5. 纯 Java 字体引擎：4x4 超采样，首次建图集可能卡几秒（慢，不是死锁）；CFF(OTF) 无字模。
