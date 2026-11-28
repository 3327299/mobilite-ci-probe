# 从 Amethyst 里能借鉴什么（拆包结论）

拆的是你给的 `Amethyst-iOS-complete.zip`（219 MB）。先把它的本质说清楚，再谈能拿什么。

## Amethyst 是什么路线

它是 **PojavLauncher 的 iOS 分支**：宿主里跑真 JVM，靠 JNI 把 Java 层接到原生层，
而且**开了 JIT**（`Natives/dyld_patch_platform.m`、`dyld_bypass_validation.m` 就是干这个的）。

```
Amethyst:  iOS App → libjvm（JIT）→ JNI → liblwjgl.dylib → EGL/GLES → Metal
我们:      iOS App → MobiVM AOT 产物 → @Bridge → 同一套 EGL/GLES → Metal
```

所以**胶水层完全不通用**，但「下层那半截」——GL 翻译、EGL 配置、AWT 后端——是同一批硬件问题的同一批答案，可以借。

## 三块真正能用的

| 资产 | 位置（包里） | 为什么有用 |
|---|---|---|
| **MobileGlues**（源码 135 MB） | `Natives/external/MobileGlues/` | 桌面 GL 3.x/4.x → GLES 3.x 翻译器。**MC 1.21 要 GL 3.2 core，这是唯一对得上的东西** |
| **libEGL.framework / libGLESv2.framework / libMoltenVK.dylib** | `Natives/resources/Frameworks/` | EGL 显示 + GLES 实现 + Vulkan 后端，直接是 iOS 上能跑的二进制 |
| **EGL 初始化配方** | `Natives/ctxbridges/gl_bridge.m`、`Natives/egl_bridge.m` | surface 用 `CAMetalLayer`、`EGL_RENDERABLE_TYPE=EGL_OPENGL_ES3_BIT`、`EGL_CONTEXT_CLIENT_VERSION=3`。照抄这段就省掉几天试错 |

顺带能参考的：`JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java`（Pojav 那套**自己重写过的 GLFW**，
说明「MC 到底只用到 GLFW 的哪十几个入口」）；`awt_xawt/`（AWT 在 iOS 上怎么假装存在）；
`caciocavallo*`（AWT 的另一个后端思路）。

## 三块不能用的

| 资产 | 为什么 |
|---|---|
| `liblwjgl*.dylib`（liblwjgl / _opengl / _stb / _nanovg） | 全是 **JNI 入口**（`RegisterNatives` 注册，strings 里连 `Java_` 都没有）。MobiVM AOT 没有 JNI，这些二进制对我们等于零 |
| `dyld_patch_platform.m` / `dyld_bypass_validation.m` | 开 JIT 用的。你明确不走 JIT，直接排除 |
| `JavaApp/src/launcher` | Pojav 的启动器逻辑，带 Android API（`android.util.*`），不能编进 iOS AOT |

## 一个必须纠正的判断

包里还有 `libgl4es_114.dylib`。**gl4es 只到 GL 2.1 级别**，MC 1.21 直接不吃（它要 3.2 core）。
所以别图省事用 gl4es，要走 **MobileGlues**（或者 ANGLE 那套 `libtinygl4angle.dylib`）。

## 已经落地到工程里的东西

- `pipeline/bridge/extract-amethyst.sh`：从你的 zip 里把上面「能用」的部分抽到 `pipeline/bridge/vendor-ios/`（实测跑通，抽出 53 MB Frameworks + 9 MB jars + 135 MB MobileGlues + 112 KB 参考代码）。
- `bridge/glfw-ios/GLFWIos.{h,m}`：**不依赖 JVM/JNI** 的窗口+上下文层，照 `gl_bridge.m` 的配方重写；
  EGL 用 `dlopen` 取符号，实现 `startup / makeCurrent / swap / poll / framebufferSize / procAddress`。
  同时导出了 `MobiGLFW*` 的纯 C 函数，供 RoboVM 两种 `@Bridge` 写法任选。
- `bridge/java/org/lwjgl/glfw/GLFW.java`：把 MC 会调的 GLFW 入口（init / createWindow / makeCurrent / swap / poll / getFramebufferSize / getProcAddress）映射到上面那层，**通篇没有 native 方法里的 JNI**。

> 这两份都是**没编译过**的骨架：这里只有 Linux，编不了 ObjC 也编不了 RoboVM。语法和结构是照 Amethyst 的真实配方写的，但接口细节（CGFloat 类型、`@Bridge` 注解包名在 MobiVM 版本间的差异）需要在 Mac 上过一遍编译。

## 概率变化

借了这套之后：

| 阶段 | 借之前 | 借之后 |
|---|---|---|
| 有 GL 上下文 | 要自己从零写，10% | 配方+现成二进制，**50–60%** |
| 出主菜单画面 | 10–20% | **20–30%** |
| 进世界 | 3–8% | **8–12%** |

抬升主要来自「GL 翻译这一层不用自己造」。剩下的风险没变：AWT 那 95 个桩、反射白名单、内存。

## Mac 上的执行顺序

```bash
# 1) 抽资产
./pipeline/bridge/extract-amethyst.sh Amethyst-iOS-complete.zip

# 2) 编 MobileGlues（iOS arm64）
cd pipeline/bridge/vendor-ios/MobileGlues/src/main/cpp
cmake -G Xcode -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 \
      -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -B build-ios
cmake --build build-ios --config Release
# 产物重命名成 libmobileglues.dylib，放进 App 的 Frameworks/

# 3) GLFWIos.m 加进壳工程的编译列表，跑 bridge/glfw-ios 的探针
# 4) 探针过了再谈 AOT
```
