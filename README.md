# MobiLite

iOS 上的 Minecraft **原版启动器**，路线是 **MobiVM（AOT）+ JvmDowngrader（Java 22 → Java 21）**。

- 运行期**没有 JVM、没有 JIT、没有解释器**：游戏是构建阶段编译好的 arm64 原生二进制。
- 启动器壳只做四件事：**微软正版登录 / 版本选择 / 版本隔离 / 启动参数**。
- 多版本**随 IPA 内置**，切换 = 退出当前游戏 → 回启动器 → 启动另一个（同进程不热切换）。

```
┌──────────────────────────── iOS App (一个 IPA) ────────────────────────────┐
│  Swift 壳：登录 · 版本列表 · 隔离目录 · 启动/停止 · 设置 · 日志              │
│                                                                            │
│  Frameworks/Versions/1.21.4/GameRuntime.dylib  ← MobiVM AOT 产物            │
│  Frameworks/Versions/1.21.5/GameRuntime.dylib  ← 另一个版本，独立编译       │
│  Frameworks/Versions/versions.json             ← 清单（构建期生成）         │
└────────────────────────────────────────────────────────────────────────────┘
        ▲ 壳 → 原生：GameLaunchConfig(JSON)
        │ 契约：dlopen → NSClassFromString("MobiLiteGame") → +startWithConfig:(json)
```

## 快速开始

**壳（在 Mac 上）**

```bash
brew install xcodegen
xcodegen generate          # 读 project.yml
open MobiLite.xcodeproj
```

构建阶段脚本会自动：把 `Frameworks/Versions` 搬进 bundle、用构建证书逐个签版本二进制、往 Info.plist 注入 `UIFileSharingEnabled` / `LSSupportsOpeningDocumentsInPlace`。

**版本（流水线，在 Mac 上）**

```bash
# 1) 生成 Java 21 的 api 桩包（上游只有 8/11 的现成产物，21 要自己生成）
./pipeline/api-jar/build.sh

# 2) 编一个版本：降级 → AOT → 落到 Frameworks/Versions/
#    framework/xcframework 目标用的是 gradle 的 robovmInstall（不是 createIPA，
#    createIPA 对 framework 目标会抛 Archiving is not supported for this target）
#    需要 Xcode：DEVELOPER_DIR 未设置时脚本会自己取 xcode-select -p
./pipeline/scripts/build-version.sh 1.21.4 ~/mc/1.21.4/client.jar ~/mc/1.21.4/libraries

# 3) 清单自动刷新（build-version.sh 最后一步会调用）
python3 pipeline/scripts/make-registry.py Frameworks/Versions
```

## 目录

```
Sources/
  App/MobiLiteApp.swift      入口 + TabView
  App/AppModel.swift         状态机：登录 → 启动（后台线程阻塞）→ 退出 → 切版本
  Auth/MicrosoftAuth.swift   设备码 OAuth → XBL → XSTS → MC services → 拥有权 → 档案
  Auth/TokenStore.swift      登录态落盘（迁移 Keychain 的位置写在这里）
  Versions/GameVersion.swift 版本模型 + registry（读 versions.json）
  Versions/VersionStorage.swift 隔离目录：versions/<id>/{saves,logs,natives,options.txt}
  Runtime/AOTRuntime.swift   dlopen + 入口调用（契约 A/B 都支持）+ arm64 校验
  Views/Views.swift          版本列表 / 设置 / 日志
  Support/Log.swift          日志（内存 + Documents/MobiLite/logs/launcher.log）
pipeline/
  api-jar/build.sh           生成 downgraded-21 api 包
  scripts/downgrade.sh       JvmDowngrader 降级 + shade
  scripts/build-version.sh   单版本全流程
  scripts/make-registry.py   生成 versions.json
  scripts/downgrade-all.sh   客户端+全部依赖全量降级 + shade + 无前缀桩包
  verify/verify.sh + V.java  JRE 8 -Xverify:all 字节码闸门（实测 8956/0）
  version-build/             MobiVM 编译工程（入口类 + robovm.xml）
Frameworks/Versions/         放的产物目录（现在只有空清单）
docs/                        架构、隔离、登录、流水线的细节
```

## 现在做到哪一步（别当成已完成）

**已完成（源码级，可编译）**

- 壳：登录、正版校验、版本列表、隔离目录、启动/停止、内存 + **帧率上限（260=无限制）** + 渲染距离 + vsync 设置、日志、文件自检。
- 版本清单机制 + 二进制存在性/架构检查（缺就不再显示可启动）。
- 构建脚本：嵌入版本目录、用构建证书签名、Info.plist 注入、产物体积自检。
- 流水线工装：api 包生成、降级、单版本编排、清单生成（CLI 语法已在 Linux 实测）。

**已验证（拿真 1.21.4 全栈在 Linux 上跑出来的，不是纸面设计）**

- 真 `1.21.4` client.jar：8857 个类，全部 65 —— 确认「22→21」这一步不存在
- 全量降级：客户端 + 113 个依赖（其中 78 个原本高于 52）→ 全部 52
- shade 后 8956 类，`mobilite/` 前缀引用 2652 处，全部 52
- **JRE 8 `-Xverify:all` 逐个类校验：ok=8956，fail=0**
- `typeSwitch` indy 0 处、`java.lang.Record` 引用 0 处（都被降级器处理掉了）
- `downgrade-all.sh` + `verify.sh` 端到端跑通

**两个必须知道的纠正**

- MobiVM 只吃 **≤52**，所以流水线终点是 52；「Java 21」指 API 表面，不是类文件版本。
- `robovm-rt 3.0.1` 里 `java.time` / `stream` / `nio.file` / `function` **都有**（2.3.27 才缺）。
  真正缺的是 195 个类，AWT/Swing 占 95 个 —— 清单见 `docs/JAVA21-GAP.md` 与 `docs/gap-list-1.21.4.txt`。

**借鉴 Amethyst 的部分（新）**

- `pipeline/bridge/extract-amethyst.sh`：从 Amethyst（Pojav 的 iOS 分支）里抽出可复用的 GL 资产（实测跑通）
- `bridge/glfw-ios/GLFWIos.{h,m}`：不依赖 JNI 的窗口+EGL 层，配方照它的 `gl_bridge.m`
- `bridge/java/org/lwjgl/glfw/GLFW.java`：MC 会调的 GLFW 入口 → `@Bridge`，没有 JNI
- 结论与取舍见 `docs/AMETHYST-REUSE.md`（gl4es 只到 GL 2.1，必须走 MobileGlues）

**未完成（真实工作量都在这里）**

1. **MobiVM 版本二进制的实际产出**：`pipeline/version-build` 现在只编一个桩（写日志、校验目录、返回 0）。接 MC 要依次打通 AWT/ImageIO 替代层、LWJGL→Metal 桥、反射白名单。**MobiVM 只能在 macOS 上编译，这一步本环境做不了。**
2. **缺类补桩**：`docs/JAVA21-GAP.md` 里 195 个缺失类（AWT/Swing 95 个是 P0），一个都还没写。
3. **LWJGL → Metal/GLES 桥**：还没开始，这是「有画面」的唯一路径。
4. **资源**：`assets` 约定"随包"或"按目录放置"，还没有下载器。

> 关于版本号：MC 1.21.x 字节码本来就是 65，没有「22→21」这一步；
> 流水线终点是 **52**（MobiVM 只吃 ≤52），「Java 21」指 API 表面。
> 实测数据与缺口清单见 `docs/PIPELINE.md`、`docs/JAVA21-GAP.md`。

## 三条硬约束（记住就不会跑偏）

1. **不能现场编译**。玩家下载的是「已经烤好的版本」，不是 jar。新增版本必须重跑流水线、重打包 IPA。
2. **不能热切换**。切版本要先退出游戏，因为每个 MobiVM 产物自带桥接/绑定符号，同进程重叠会串。
3. **闭世界**。反射加载的类必须在 `robovm.xml` 里点名，漏一个就是启动闪退。

细节看 `docs/`：

- `docs/AMETHYST-REUSE.md` —— 从 Amethyst 能借什么、不能借什么（JNI vs AOT）
- `docs/JAVA21-GAP.md` —— 1.21.4 在 MobiVM 上缺的 195 个类（实测）
- `docs/ARCHITECTURE.md` —— 容器/壳/游戏的边界与契约
- `docs/PIPELINE.md` —— 降级与 AOT 的每一步、校准点、失败分类
- `docs/VERSION-ISOLATION.md` —— 目录布局与切换语义
- `docs/AUTH.md` —— 设备码登录链路与安全迁移点
