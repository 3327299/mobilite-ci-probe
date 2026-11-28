# 两个探针（Mac 上跑，各半天）

目的：在编整个游戏之前，先把**两个生死问题**各自单独验证掉。

```bash
cd probes/MobiProbe
./build.sh                 # 编 AOT 产物 → xcodegen → xcodebuild（未签名）
# 没有 MobiVM 环境时：SKIP_AOT=1 ./build.sh  只验探针 B
```

## 探针 A：AOT 产物能不能被 dlopen、能跑 Java

需要 `Frameworks/ProbeRuntime.dylib`（MobiVM 产物，没有就 `SKIP_AOT=1`）。

| 屏幕输出 | 含义 | 下一步 |
|---|---|---|
| `A: ProbeMain.startWithConfig 返回 0 → 通了` | AOT 路线成立：RoboVM 的 Java 代码能在 iOS 26.3 上执行 | 继续 |
| `dlopen 失败: …` | 签名/依赖问题（TeamID 不一致或依赖 dylib 缺失） | 看括号里的原因 |
| `既没有 JLGameEntry，也找不到 ObjC 类 ProbeMain` | MobiVM 没把类导出，或产物形态不对（framework vs dylib） | 调 robovm.xml 的 targetType |
| `返回 2 → 跑了但报错` | Java 代码执行了，但内部异常 | 看 `Documents/ProbeA.log` |

探针 A 挂了，**不要往下做**——说明 AOT 这条路在你这台机器上不通。

## 探针 B：EGL + GLES 能不能真画出画面

不需要 MobiVM，纯原生。

| 屏幕输出 | 含义 | 下一步 |
|---|---|---|
| `VENDOR/RENDERER/VERSION` 有值 + 屏幕变红 | GL 链路成立 | 换成 MobileGlues 再跑一次，看 RENDERER 是否变成它的名字 |
| `startup → 失败` + 控制台 `[MobiGLFW] EGL 符号不全` | 没找到 EGL 实现 | 把 `libmobileglues.dylib` 或 `libEGL.framework` 放进 `Frameworks/` |
| `eglCreateWindowSurface 失败` | CAMetalLayer 给错了 | 参照 Amethyst 的 `egl_bridge.m`（surface 要是 `view.layer`） |
| `glClear 拿不到函数指针` | EGL 起来了但 GL 函数表空 | 检查 `eglGetProcAddress` 是否被翻译层接管 |

探针 B 只画纯色，**不需要 GL 3.2**，所以系统 GLES 就能过。它过了只说明「窗口+上下文+清屏」这三件事成立，
**不代表 MC 能渲染**——MC 要 GL 3.2 core，那必须靠 MobileGlues。

## 两个都过了之后

再按 `docs/AMETHYST-REUSE.md` 的步骤编 MobileGlues，然后才进探针 C（MC 的 `Main.main` 跑前 20 行）。
