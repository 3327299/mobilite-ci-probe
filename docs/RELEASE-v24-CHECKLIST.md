# v24 改动清单 + 编译期注意事项（2026-11-28）

## 1. 改动（相对 v22 / 你手上那份 v20-patched）

### 入口契约（真机"启动不了"的直接原因）

| 文件 | 改了什么 | 为什么 |
|---|---|---|
| `pipeline/version-build/src/main/java/com/mobilite/game/MobiLiteGame.java` | `@NativeClass("MobiLiteGame")` → `@CustomClass("MobiLiteGame")` | `@NativeClass` 是导入方向（Java 类包着已有 ObjC 类），永远不会注册到 ObjC runtime；`NSClassFromString("MobiLiteGame")` 必然 nil |
| 同上 | 入口第一行先 `System.out.println`，异常带 40 行栈落 `game-<id>.log` | 日志口 `GameLog` 要解析完 JSON 才开，解析失败时原来一个字都留不下 |
| `Sources/Runtime/AOTRuntime.swift` | 删掉 `JLGameEntry` / `JLGameShutdown` 两处 dlsym；改为 `rvmInstantiateFramework` 判形态 → `NSClassFromString` → `perform("startWithConfig:", with:)` | `JLGameEntry` 在 4 个 MobiVM jar 里全量搜 0 命中，是我早期凭 dylib 形态臆想的名字 |
| 同上 | 报错分三类：不是 framework 产物 / 类没注册 / 类方法不存在 | 三种原因对应三种修法，混成一句"没有 JLGameEntry"没用 |
| `pipeline/version-build/headers/MobiLiteGame.h` | 返回类型 `NSInteger` → `NSNumber *`，删掉不存在的 `+shutdown`，去掉"契约 A/B"旧说法 | Java 侧返回的是 `NSNumber`，头写错了照头调用会崩 |

### 运行时版本

| 文件 | 改了什么 | 为什么 |
|---|---|---|
| `pipeline/version-build/build.gradle` | `robovmVersion` 默认 `3.0.1`（可 `-ProbovmVersion=2.3.26` 回退） | 2.3.26 的 rt 里**没有** `java.nio.file` / `java.time` / `java.util.stream` / `java.util.function` / `java.util.Optiona`，缺 209 个类、其中 108 热路径；3.0.1 只缺 84 个、**热路径 0** |
| `.github/workflows/build-ipa.yml` | 新增输入 `robovm`（默认 3.0.1）；运行时 jar 按该版本下载；`build-version.sh` 透传 `-ProbovmVersion` | 原来 jar 写死 2.3.26，跟 gradle 会不一致 |
| 同上 | 新增一步拉 `robovm-bro-bridge`（3.x 才有，404 就跳过） | **3.x 把 `org.robovm.rt.bro.*`（`NativeObject` / `VoidPtr`）拆成独立工件**；缺了 javac 报 `cannot access NativeObject`，我们的 Java 和 GL 桥全都编不过 |
| `pipeline/scripts/assemble-aot-input.sh` | 桥接 javac 的 classpath 追加 `$ROBOVM_BRO` | 同上 |
| `pipeline/scripts/build-version.sh` | gradle 调用追加 `-ProbovmVersion="${ROBOVM_VERSION:-3.0.1}"` | 同上 |

### 编译期桩（AWT 那一批）

| 文件 | 改了什么 |
|---|---|
| `pipeline/scripts/make-stub-jar.sh`（新） | 扫引用 → 造 `aot-input/jdk-stubs.jar` → 打印"缺几个 / 热路径几个" |
| `pipeline/tools/ScanRefs.java`（新） | ASM 扫常量池，输出 `C/I/M/F` 四类引用，**区分 invokevirtual / invokestatic / invokeinterface** |
| `pipeline/tools/GenStubs.java`（新） | 造 class（V1_8）：类/接口分开、异常类挂 `RuntimeException`、方法体返回 0/null/false |
| `pipeline/scripts/build-version.sh` | 新增 2b/5 步调用它（`AOT_STUBS=0` 可关） |

### 其它

| 文件 | 改了什么 |
|---|---|
| `Sources/Runtime/Preflight.swift` | 入口项改查 `rvmInstantiateFramework` + `MobiLiteGame`（标为弱证）；新增"MC 代码已编入"项（查 `net/minecraft/client/main/Main`）；恢复 `version.json` 检查 |
| `Sources/Versions/VersionStorage.swift` | 恢复 `seedVersionJSONIfNeeded`（包内 → 沙盒） |
| `Sources/Runtime/BinaryImport.swift`、`pipeline/scripts/import-binary.sh` | 判据从 `JLGameEntry` 改成 `rvmInstantiateFramework` |
| `GameBootstrap.java` | 反射调 `Main.main`（14 个标准参数），找不到就明写"窄口径"；只用 `java.io`，不用 `java.nio.file` |
| `build-version.sh` | 编完打印三行证物：MC 主类 / `rvmInstantiateFramework` / `MobiLiteGame` 各命中几处 |
| `docs/` | ARCHITECTURE 契约重写、JAVA21-GAP 修订、AOT-BUILD-NOTES 第六/七轮 |

## 2. 编译期注意事项（按时间顺序，踩到就知道是哪一条）

1. **`robovm-bro-bridge` 必须是 3.x 的独立工件**。2.3.26 的 rt 里含 bro 类，3.0.1 的 rt 里只有 12 个 `org/robovm` 类、`NativeObject` 不在。CI 与脚本已处理；本地手跑 gradle 时若只 `implementation robovm-rt` 会报 `cannot access NativeObject`。
2. **`<mainClass>` 会被当成 root class 并强制存在**（3.0.1 `AppCompiler` 第 197 行：`Main class ... not found` 直接抛）。所以 `mainClass` 指着的 `com.mobilite.game.MobiLiteGame` 不能被删、不能被 tree shaker 摇掉——它同时还是入口类，正好互相保护。
3. **`forceLinkClasses` 里不带 `*` 的模式必须能加载到类**，否则 `Root class %s not found`。带 `**` 的模式匹配为空只会警告。所以别写 `org.lwjgl.glfw.GLFW` 这种精确名去赌它一定在输入 jar 里。
4. **桩 jar 落在 `aot-input/`，gradle 用 `fileTree(dir: aotInput, include: '*.jar')` 自动吃**，所以工具代码（`com.mobilite.game.*`）的 javac classpath 里也会出现 `java/awt/*` 桩。因为 `--release 8` + ct.sym 的存在，业务代码**不要引用** AWT/Swing；一旦引用，javac 会去 ct.sym 和桩之间挑，容易报 `cannot access`。
5. **桩只造冷路径**。`make-stub-jar.sh` 里硬编码的热路径包（`java/nio/file`、`java/nio/channels`、`java/time`、`java/util/stream`、`java/util/function`、`java/util/concurrent`、`java/lang/invoke`、`jdk/internal`、`sun/nio`）永远不会生成桩，只会打印名单。3.0.1 下这份名单应该是空的；如果 CI 日志里它不空，说明运行时 jar 版本又退回去了。
6. **`GenStubs` 造错方向会当场失败**：把 invokevirtual 的方法造成 static，链接器报"期望实例方法"；该是 interface 的造成 class，报"期望接口"。所以 `ScanRefs` 必须记录 opcode，不能只记 owner。
7. **AOT 的 framework 后处理仍然会死**（3.0.1 的 `installFramework` 顺序没变：拷二进制 → dsym → strip → bitcode_strip → 最后写 Info.plist），所以"三态校验 + 自行组包"的兜底继续是必需品，别因为它这次没报错就删。
8. **反射调 `Main.main`**：`Class.forName` 能找到的前提是 `net.minecraft.**` 被 force-link（full 口径才有）。窄口径下必然 `ClassNotFound`，代码里是 catch 掉返回 0 并写日志，不是崩溃。
9. **CI 超时**：full 口径要编 8956 类 + 84 桩，`timeout-minutes: 300` 可能不够（macos runner 上限 6h）。第一次 full 建议把它临时提到 360，并留 `continue-on-error` 看日志。
10. **JDK 选择**：CI 最后 `setup-java` 是 JDK 8，`make-stub-jar.sh` 用的 `javac/java` 可能落到 JDK 8 上。ASM 9.7 与两个工具都是 Java 8 兼容的，能跑；但脚本已留 `JAVAC_BIN` / `JAVA_BIN` 覆盖口，出问题优先怀疑这里。

## 3. 这一版仍然没解决（别当已解决）

- **GL 桥没接进 forceLink**。`robovm.xml` 只有 `com.mobilite.game.**` / `net.minecraft.**` / `com.mojang.**`；`org.lwjgl.glfw.GLFW`（我们自写的桥接类）只靠"被 MC 引用"被动保留。tree shaker 是 aggressive，桥接类里的静态初始化、回调字段有被摇掉的风险。
- **AWT 桩是空壳**：截图、皮肤走 `BufferedImage`/`ImageIO` 会失败（进主菜单不依赖这条）。
- **3.0.1 从未真机跑过**：本轮只证明"类解析全闭合"（`robovm 3.0.1 + 84 桩 → 缺失类 0`），没证明能启动。
- **`probes/` 里还留着 `JLGameEntry` 的旧文案**，那是探针工程，不参与构建，暂时没清。
