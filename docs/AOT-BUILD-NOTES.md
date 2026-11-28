# AOT 构建笔记（2026-11-27，本机 Linux 实跑验证过的部分）

## 已经在 Linux 上验证的（不是推测）

| 项 | 结果 |
|---|---|
| MobiVM 2.3.26 注解包 | `@ObjCClass` / `@Bridge` **不存在**，正确的是 `@NativeClass` / `@Method`（在 `robovm-objc` jar 里，`robovm-rt` 没有） |
| `bridge/java` 编译 | `javac --release 8` 通过（GLFW.java 262 行 + 输入队列 API） |
| `version-build` 源码编译 | 通过（补了 `GameBootstrap` 缺的 `import java.io.File;`） |
| AOT 输入合并 | `client.jar` + 61 个 libs → 单个 `aot-input.jar`，**89MB / 60192 条**，`org.lwjgl/glfw/GLFW.class` 恰好 1 份且是我们的实现（`javap` 能看到 `pushEvent/pollInput`） |

## 改动点

1. **注解修正**：`@ObjCClass("MobiGLFW")` → `@NativeClass("MobiGLFW")`，`@Bridge(selector=...)` → `@Method(selector=...)`。
   这条不改，gradle 里 `javac` 第一步就红。
2. **合并而不是并列**：LWJGL 的 `GLFW` 在 `lwjgl-glfw` jar 里，不在 client.jar 里，
   所以 `assemble-aot-input.sh` 会把 client + 所有 libs 全部摊开再剔。**只删 `GLFW.class` 和 `GLFW$*.class`**，
   `GLFWKeyCallbackI` 这些接口必须留着（第一版写 `GLFW*.class` 把接口一起删了，编译直接失败 13 处）。
3. **删 META-INF 签名文件 + `META-INF/versions`**：62 个 jar 合并会把 `.SF/.RSA` 和 Java 9+ 的多版本副本带进来，后者会让 ≤52 的降级失效。
4. `build.gradle` 加 `robovm-objc` 依赖、`options.release = 8`、`-ProbovmConfig` 支持。
5. `build-version.sh` 串成 5 步，并支持两个口径：
   - `AOT_SCOPE=narrow`（默认）：只 link `com.mobilite.game.**`，几分钟出产物，验证「壳 dlopen 成功」
   - `AOT_SCOPE=full`：整份 MC（8956 类），慢、吃内存

## 第二轮：Info.plist 卡点（2026-11-27 晚，解包 2.3.26 插件 jar 逐类核对）

报错：`:createIPA` → `IllegalArgumentException: Frameworks must have a Info.plist file`
（`FrameworkTarget.init`，`config.getInfoPList()` 为 null 时直接抛）。

源码核对结论（解包 `robovm-gradle-plugin-2.3.26.jar`，CFR 反编译）：

1. **`infoPList` 元素确实存在**，只是不在 `ConfigXmlEntries` 那 11 个 list 条目里。
   `Config.infoPListFile` 字段上的注解是 `@Element(name="infoPList")`；
   `Config.Builder` 对应 `infoPList(File)`。之前「插件从不注入、ConfigXmlEntries 无此
   项」的判断只对了一半：插件代码确实不注入，但 robovm.xml 里可以直接声明。
   相对路径按 robovm.xml 所在目录解析（`RelativeFileConverter`）。
2. **修复**：新增 `pipeline/version-build/Info.plist`（FWLT 框架包，MinimumOSVersion 16.0，
   与壳的 deploymentTarget 对齐），`robovm.xml` 加 `<infoPList>Info.plist</infoPList>`。
3. **顺手清掉另一处必炸配置**：2.3.26 的 `Config` 类上**没有** `<headers>` / `<modulemap>`
   字段，simpleframework 读到就抛 `ElementException: Element 'headers' does not have a match`。
   这两个元素来自那篇教程所用的更新/分叉版本，已从 xml 移除。
   头文件与 modulemap 暴露给 Swift 仍是缺口，需要后续单独步骤处理（见下）。
4. **本机验证（Linux，Config.Builder.read 实跑）**：robovm.xml 与生成的
   robovm.narrow.xml 均解析通过；`infoPListFile` 解析为绝对路径；plist 字典 8 个 key
   全部读出，`CFBundleExecutable=GameRuntime`、`MinimumOSVersion=16.0`。
   验证脚本思路：`new Config.Builder().read(xml)` → 反射取 `config.infoPListFile` →
   `getInfoPList().parse(System.getProperties())` 读字典。
5. `FrameworkTarget.matches()` 源码确认接受 `framework` 与 `xcframework` 两种 target；
   2.3.26 目标类本身支持 xcframework，剩下的是真机链接能否跑通。

### 工作流容错（这一轮改的 CI）

- AOT 步骤加 `continue-on-error: true`；打包与上传步骤改 `if: always()`。
  AOT 再炸也会出纯壳 IPA，不会整段流水线中断到无产物。
- 本地基线里**本来就没有** `.ci/run.sh` / `.ci/fallback.sh`，workflow 也没有 `|| fallback`
  那一行。仓库里若还留着旧的 `.ci/` 脚本，属于更早的分叉副本；fallback.log 404 与
  「后半段没执行」一致。

## 第三轮：任务与 target 不匹配（2026-11-28，runner 实测 + 源码对照）

runner 上的报错演进（用户提供，已核实顺序）：
`Frameworks must have a Info.plist file` → `ToolchainUtil.findXcodePath:185`（DEVELOPER_DIR 为空）
→ `FrameworkTarget.init:98` 通过 → `UnsupportedOperationException: Archiving is not supported for this target`。

源码结论：**这不是配置错误，是任务选错了。**

| 任务 | 实现 | 调用链 | framework / xcframework 目标 |
|---|---|---|---|
| `createIPA` / `robovmArchive` | `ArchiveTask`（`shouldArchive()` 返回 true） | `AppCompiler.archive()` → `Target.archive()` | `AbstractTarget.archive()` 直接 `throw UnsupportedOperationException("Archiving is not supported for this target")`；`FrameworkTarget` 没有覆写 → **永远失败** |
| `robovmInstall` | `InstallTask`（`shouldArchive()` 返回 false） | `AppCompiler.install()` → `FrameworkTarget.doInstall()` | 生成 `GameRuntime.xcframework` 到 `<project>/build/robovm/` → **正确路径** |
| `robovmXcframework` / `createFramework` / `createXcframework` | 2.3.26 **不存在** | — | 之前脚本的候选名全部落空，实际一直落到 `createIPA` |

另外两条源码事实（直接推翻了两个常见写法）：

1. **`AppCompiler.compile()` 在 2.3.26 是 `private`**。公开入口只有 `build()` / `archive()` /
   `install()` / `launch()`。所以「javac 一个 MakeFramework 然后 `new AppCompiler(cfg).compile()`」
   在 2.3.26 编译期就过不去（`compile() has private access`）。正确序列是 **`build()` 然后 `install()`**。
2. `ConsoleLogger` 的构造函数要一个 `boolean`（verbose），无参构造不存在。

### 这一轮的改动

- `pipeline/scripts/build-version.sh`：从配置里读 `<target>`，framework/xcframework 时优先选
  `robovmInstall`（并保留 `createFramework` 等候选兜底），普通 iOS 目标仍走 `createIPA`；
  自动补 `DEVELOPER_DIR`（`xcode-select -p`）；gradle 输出落 `pipeline/build/<id>/gradle-aot.log`；
  失败时打印 `build/` 目录树再退出码 4，而不是只说一句「没找到产物」。
- `.ci/MakeFramework.java`：改成 `build()` + `install()` 序列，打印 `getTarget()` 的真实类名、
  archs、installDir、tmpDir，并在 install 后列目录；编译期已用 `javac -cp robovm-gradle-plugin.jar`
  验过（`javac OK`）。
- `.ci/fallback.sh`：去掉 `set -e`，加 `trap ... EXIT` → 无论怎么退出都会把 `/tmp/fallback.log`
  落盘并复制到 `_ci_out/`，同时 `tee` 到 stdout（Actions 日志里能直接看）；产物统一 stage 到
  `_ci_out/`，workflow 的 upload-artifact 已加 `_ci_out/**` 与 `pipeline/build/**/*.log`。
- workflow：AOT 步骤 `continue-on-error`，打包/上传 `if: always()`。

## 仍然只能在 macOS 上见分晓的

- `robovmInstall` 是否真能走到 `doInstall`（源码看是对的，但 Xcode/llvm 链接那一段只有 runner 能验）
- 全量 8956 类的链接时间与内存（narrow 能过、full 会不会 OOM，只有 runner 知道）
- framework 产物在未签名状态下的 codesign 步骤是否跳过（框架通常也要同证书签名）
- ObjC 头文件 / modulemap 如何进 `.framework/Headers` 与 `Modules`（2.3.26 不自动生成）

## 第四轮：install() 的后处理把产物留在半截（2026-11-28）

runner 上 `robovmInstall` 跑通了、`build/robovm/GameRuntime.xcframework` 目录出现了，但里面没有可用的
二进制；`make-registry.py` 因此不登记，宿主 App 引用残缺框架会在 Swift 编译阶段崩。这一轮把这段
源码拆到底，结论是**结构性的，换参数解决不了**。

### 源码链（`FrameworkTarget.installFramework`）

1. `mkdir frameworkDir`
2. `copyFile(binary → frameworkDir/GameRuntime)` ← 二进制在这一步就落地了
3. `super.doInstall(...)`（bundle / resources）
4. `ToolchainUtil.generateDsym` → `xcrun -sdk iphoneos -f dsymutil`
5. `xcrun strip -x`
6. **`if (!config.isEnableBitcode()) this.stripBitcode(executable)`** → `xcrun -sdk iphoneos -f bitcode_strip`
7. 最后才 `PropertyListParser.saveAsBinary(infoPlist → frameworkDir/Info.plist)`

而 `Config.isEnableBitcode()` 在 2.3.26 里是**硬编码 `return false`**，所以第 6 步**必然执行**。
`findXcodeCommand` 的实现是 `xcrun -sdk iphoneos -f <cmd>`，工具不存在就抛 `ExecuteException`。
也就是说：**只要 Xcode 里没有 `bitcode_strip`，install() 一定在第 6 步抛错，而二进制已经写进去了、
Info.plist 还没写** —— 正好对应「目录有、产物残缺、没有真实可执行文件」这个现象。

- 已源码证实：`isEnableBitcode()` 恒 false、`findXcodeCommand` 用 `xcrun -f`、Info.plist 是最后一步。
- 依赖 runner 证实的一点：这台 Xcode 到底有没有 `bitcode_strip`（新 Xcode 已随 bitcode 一并移除，
  但只有那台机器能证明）。如果日志里出现 `xcrun: error: unable to find utility "bitcode_strip"`，
  这条链就完全闭合。

### 因此这一轮不再依赖 install() 的后半段

`build-version.sh` 现在按三态决定动作（`pipeline/scripts/verify_framework.py`）：

| 校验结果 | 含义 | 动作 |
|---|---|---|
| 0 | 二进制 + 两层 Info.plist 齐全 | 直接用 |
| 2 | 二进制是有效 arm64 Mach-O，但 bundle 缺 Info.plist | **复用已链接的二进制**，`make-framework-bundle.sh` 重新组包，不重编 |
| 1 | 没有可执行文件 / 不是 arm64 | `MakeFramework` 调 `build()`（不调 `install()`）拿裸二进制，再自行组包 |

自行组包的目录严格对齐启动器与 `make-registry.py` 期望的路径：

```
Frameworks/Versions/<id>/GameRuntime.xcframework/
  Info.plist                        (AvailableLibraries / ios-arm64)
  ios-arm64/GameRuntime.framework/
    GameRuntime                     (arm64 Mach-O)
    Info.plist                      (CFBundleExecutable=GameRuntime)
    Headers/MobiLiteGame.h
    Modules/module.modulemap
```

本机验证（Linux，用合成的 arm64 Mach-O 跑通了全链）：组包 → `verify_framework.py` 返回 0 →
`make-registry.py` 写出 `versions.json` 并登记 `1.21.4`；「二进制有效但缺 plist」返回 2；
「无二进制 / x86 二进制」返回 1；in-place 重组包（源文件就在被删的目录里）也不丢源。

### 另一处裂缝：gradle 可执行文件

上一版 `.ci/fallback.sh` 调 `./gradlew`，而仓库路径上是 `/tmp/gradle-8.8/bin/gradle`，第一条命令就断。
现在 `build-version.sh` 与 `fallback.sh` 用同一个 `resolve_gradle()`：`$GRADLE_BIN` → `./gradlew` →
PATH 里的 `gradle` → `/tmp/gradle-8.8/bin/gradle`，找不到才以退出码 2 结束。

### 其他加固

- `.ci/fallback.sh` 不再自己挑任务，直接复用 `build-version.sh` 的自愈逻辑；`trap EXIT` 里 stage
  `versions.json`、IPA、`gradle-aot.log`、`makeframework.log`、以及每个版本的 `payload.tgz`；
  filebin 上传仅在 `FILEBIN_BIN` 存在时执行，且每个文件都打印 HTTP 码，失败写 `!!`，不再静默。
- `project.yml` 的 Embed 脚本改成调用 `verify_framework.py`，不通过的版本目录直接从 bundle 移除，
  避免残缺框架把宿主编译带崩；codesign 失败降级为 warning，不再 `exit 1`。


---

## 第六轮：真机 dlopen 成功、但入口契约整个是错的（2026-11-28）

真机日志（`launcher-2026-11-28 11-06-33.log`）第 147 行起，每次点启动都是同一句：

```
[ERR ] 二进制里没有 JLGameEntry 符号（确认是 MobiVM 产物且导出正常）
```

它不是「游戏崩了」，也不是「JVM 起不来」——`dlopen` 是成功的（失败会报 `dlopen 失败：...`），
卡在壳自己的入口判断上。两个独立的错误叠在一起：

### 错误一：`JLGameEntry` 这个符号根本不存在

把 `robovm-rt` / `robovm-objc` / `robovm-cocoatouch` / `robovm-gradle-plugin` 四个 jar
全量扫过（逐 class 匹配字节串 `JLGameEntry` / `JLGameShutdown`），命中 **0**。
真正导出的是 `FrameworkTarget.getTargetExportedSymbols()` 里那四个模式：

```
JNI_* / rvmInstantiateFramework / rvmInitializeFrameworkWithJVM / OBJC_CLASS_$_*
```

再加上 `librobovm-frameworksupport.a`（在 `robovm-dist-2.3.26-nocompiler.tar.gz` 的
`lib/vm/ios/arm64/` 下，`frameworksupport.m.o`）里的证据：

- 字符串：`__bcFrameworkPreloadClasses`、`__bcFrameworkSkipJavaVMStartup`、
  `JNI_CreateJavaVM() failed`、`Failed to preload class for framework`、`instantiate`
- 符号：`_rvmInstantiateFramework`、`_rvmInitializeFrameworkWithJVM`、`_initializer`（`__mod_init_func`）

结论：**framework 被 dlopen 时，module initializer 自己 `JNI_CreateJavaVM` 并预加载类**，
壳不需要、也不该自己起 JVM，更没有 `JLGameEntry` 可调。这个名字是早期 dylib 形态的臆想。

### 错误二：入口类用了 `@NativeClass`，所以永远不会注册到 ObjC runtime

`@NativeClass` 的语义是「这个 Java 类包着一个已存在的原生 ObjC 类」（导入方向）。
要导出方向必须是 `@CustomClass`（官方 `robovm-templates-ios-framework` 模板里
`Calculator`/`XxxDemo` 全用 `@CustomClass`，类方法用 `@Method(selector="hello")` 且方法体是
`public static`）。用 `@NativeClass` 的类不会被 compiler 收进「framework 要预加载的
@CustomClass 列表」，`NSClassFromString("MobiLiteGame")` 必然返回 nil。

### 这一轮的改法

| 位置 | 改动 |
|---|---|
| `MobiLiteGame.java` | `@NativeClass` → `@CustomClass`；入口第一行先打 stdout（日志口还没开时也有痕迹）；异常统一落 `game-<id>.log` 带 40 行栈 |
| `AOTRuntime.swift` | 删掉 `JLGameEntry` 分支与 `JLGameShutdown`；改成 `dlsym("rvmInstantiateFramework")` 判形态 → `NSClassFromString("MobiLiteGame")` → `perform("startWithConfig:", with: json)`；错误分成「不是 framework 产物 / 类没注册 / 类方法不存在」三种 |
| `Preflight.swift` | 入口项改成查 `rvmInstantiateFramework` + `MobiLiteGame` 字样（标明是弱证）；新增「MC 代码已编入」项，查 `net/minecraft/client/main/Main` |
| `GameBootstrap.java` | 反射调 `Main.main`（不直接引用，避免窄口径构建被 java.awt 拖死）；找不到就明确写「窄口径，只验证链路」；找到就带 14 个标准参数调用，异常落日志 |
| `build-version.sh` | 编完打印三行证物：MC 主类 / `rvmInstantiateFramework` / `MobiLiteGame` 在二进制里各命中几处；MC 为 0 时大声警告「点启动进不了游戏」 |

### 这一轮之后真机应该看到什么

- 成功：日志出现 `MobiLiteGame.startWithConfig 返回 0`，`versions/<id>/logs/game-1.21.4.log` 里有
  `bootstrap: ...` 几行 → 壳 → framework → JVM → Java 这条链**第一次真正闭合**。
- 若返回 4 或崩溃：日志里会有 `bootstrap: Main.main 抛出 ...` 或 `本版二进制里没有
  net/minecraft/client/main/Main`，指向下一个真问题（AWT/LWJGL 桥），而不是入口。

---

## 第七轮：`java.awt` 能修，但它不是墙；真正的墙是运行时版本（2026-11-28）

问题：AOT 一编到 `java/awt/Color` 这类地方就终止，能不能把 `java.awt` 补上？

答案：能补，而且补法是自动的（`pipeline/scripts/make-stub-jar.sh`，本机实测
84 个桩全部 `-Xverify:all` 通过）。但**光补 AWT 不进游戏**，因为缺口不止 AWT：

| 运行时 | 缺类总数 | 热路径 | 冷路径 |
|---|---|---|---|
| 2.3.26（原工装） | 209 | 108 | 101 |
| 3.0.1 | 84 | 0 | 84 |

- 2.3.26 的 rt 里**根本没有** `java/nio/file/*`、`java/time/*`、`java/util/stream/*`、
  `java/util/function/*`、`java/util/Optional`；而 1.21.4 读资源、开存档全靠这些，
  桩掉就是「编得过、跑起来立刻 NPE」。
- 3.0.1 的 rt 全都带着（连 `FileChannel` 都有）。同一份 client.jar 扫下来只剩 84 个
  冷路径类（AWT 18 / Swing 18 / JMX 14 / JFR 10 / sound 2 / java.lang 新类 8 / 其余若干）。

因此这一轮做了两件事：

1. **工装默认切到 3.0.1**
   - `pipeline/version-build/build.gradle`：`robovmVersion` 默认 `3.0.1`，回退用
     `-ProbovmVersion=2.3.26` 或 CI 输入 `robovm=2.3.26`。
   - workflow 新增输入 `robovm`（默认 3.0.1），运行时 jar 按该版本下载，
     `build-version.sh` 把 `-ProbovmVersion` 传进 gradle。
   - 已核对 3.0.1 的 `FrameworkTarget`：导出符号仍是
     `rvmInstantiateFramework / rvmInitializeFrameworkWithJVM / OBJC_CLASS_$_*`，
     `installFramework` 仍是 generateDsym → strip → bitcode_strip → 最后写 Info.plist
     （后处理依旧脆弱，我们"自行组包"的兜底继续有效）；`robovmInstall` 任务名不变；
     `.ci/MakeFramework.java` 分别用 2.3.26 与 3.0.1 的插件 jar 编译，都过。
2. **桩流水线**
   - `build-version.sh` 新增 2b/5 步：降级后立刻跑 `make-stub-jar.sh`，
     生成 `aot-input/jdk-stubs.jar`；`AOT_STUBS=0` 可关。
   - `make-stub-jar.sh` 会打印「真正缺的类 / 其中热路径几个」，热路径为 0 时才说
     干净，不为 0 就把名单列出来——不造"看着编过了"的假桩。

### 这一轮之后仍未解决的（别当成已解决）

- 桩是空壳：截图、皮肤这类走 AWT/ImageIO 的功能会失败（进游戏本身不依赖它）。
- `GL 桥`（`bridge/glfw-ios/GLFWIos.m` + `org/lwjgl/glfw/GLFW` 桥接类）仍未接进 AOT
  目标的 `forceLinkClasses` 白名单里；MC 起窗口的第一步就会要 GLFW。
- 3.0.1 的 AOT 没有在真机上跑过——这一轮只证明了「类解析全闭合」，没证明「能启动」。
