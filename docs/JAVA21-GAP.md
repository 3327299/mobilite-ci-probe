# 1.21.4 在 MobiVM 上缺什么（实测清单）

数据来源：真 `1.21.4` client.jar（8857 个类，全部 65）+ 官方 113 个依赖，
用 JvmDowngrader 2.0.1 全量降到 52，再用 JRE 8 `-Xverify:all` 逐个类校验，
最后拿 `robovm-rt 3.0.1` 的类表做差集。

## 三个实测结论

1. **降级是干净的**：裸露的 65 字节码 → 全部 52，降级器零警告；
   `-Xverify:all` 校验：**8956 类，ok=8956，fail=0**。
2. **目标版本不用停在 21**：MobiVM 只吃 ≤52，停下来编不了。
3. **MobiVM 3.0.1 的运行时比传言新**：`java.time` / `java.util.stream` /
   `java.nio.file` / `java.util.function` 全都有（2.3.27 才是缺这些的旧版）。
   所以「缺一堆 Java 8 API」这个担心，在 3.x 上不成立。

## 真正的缺口：195 个类

按来源分：

| 类别 | 个数 | 说明 |
|---|---|---|
| `java/awt` + `javax/swing` | 95 | 客户端本体与依赖都引用；MobiVM 没有 AWT/Swing |
| `java/lang`（management / invoke / ClassValue） | 11 | `ManagementFactory`（11 处）、`SerializedLambda`（9 处）、`ClassValue`（2 处） |
| `java/util` | 12 | 少量新 API |
| `javax/management`、`javax/naming`、`javax/script`、`javax/tools`、`javax/xml` | 57 | 几乎全来自 log4j / ASM 的可选路径，只有配置成那些 Appender 才会走到 |
| `javax/mail`、`javax/jms`、`javax/servlet` | 27 | 同上，且 Java 8 本身也没有；属于「引用得到、跑不到」 |
| 其它（beans / sound / imageio / rmi） | 6 | 零散 |

完整机器清单：`docs/gap-list-1.21.4.txt`（类名 / 引用次数 / 来自 MC 还是依赖 / 来源 jar / Java8 有没有）。

## 优先级

**P0（不做就编不过，或者一进游戏就炸）**

- `java/awt` 69 + `javax/swing` 26：写一份**签名齐全的空桩**（方法体 throw 或 return 默认值），
  只满足 AOT 链接与「headless 判断」这类擦边调用；真用到渲染/窗口的路径要么改走 UIKit，要么直接砍功能。
- ~~`java/lang/ClassValue`~~ ✅ 已写：`pipeline/bridge/stubs/src/java/lang/ClassValue.java`（真实现，弱引用表 + computeValue）
- ~~`java/lang/invoke/SerializedLambda`~~ ✅ 已写桩：`.../java/lang/invoke/SerializedLambda.java`（可加载可构造，readResolve 抛异常暴露问题）
- `java/awt` 69 + `javax/swing` 26：**还没写**，这是下一步主体工作量

**P1（能跑，但某些功能会抛异常）**

- `ManagementFactory`：MC 用它读内存/线程信息做 F3 面板与崩溃报告 → 给最小实现（返回占位 MXBean）。
- `javax/management`：只被 log4j 的 JMX 支持用，桩即可。

**P2（基本走不到）**

- `javax/mail` / `jms` / `servlet` / `script` / `tools` / `naming`：log4j、ASM 的可选依赖。
  给空桩只为「编译期能找到类」，运行期不该被触发。

## 怎么写这份桩包

1. 用 `docs/gap-list-1.21.4.txt` 当作业单，按包分批；
2. 每个类只写**被引用到的成员**（字段/方法签名），方法体 `throw new UnsupportedOperationException("stub")`；
3. 桩包本身降到 52，和游戏 jar 一起进 AOT 输入；
4. 桩包源码放 `pipeline/bridge/stubs/src/`，用 `pipeline/bridge/stubs/build.sh` 编成 jar（`--release 8`，
   实测能编 `java.*` 包）；`build-version.sh` 会自动把 `pipeline/bridge/` 下的 jar 带进 aot-input。

> 注意：桩只能解决「类找不到」。`ClassValue`、`SerializedLambda` 这种要真实现，
> `ManagementFactory` 要给能返回值的壳。不要图省事全写成 throw —— 会在启动早期就炸。

---

## 2026-11-28 修订：之前那份清单是拿 3.0.1 比的，而工装一直跑 2.3.26

重做了一遍，方法没变（1.21.4 官方 client.jar + 官方 113 依赖，ASM 逐常量池收集
`C/I/M/F` 四类引用，跟运行时类表做差集），但这次把两套运行时都量了：

| 运行时 | 缺失类 | 热路径（java.nio.file / java.time / stream / function / Optional / concurrent） | 冷路径（AWT / Swing / JMX / JFR / sound / java.lang 新类） |
|---|---|---|---|
| robovm 2.3.26 | 209 | **108** | 101 |
| robovm 3.0.1 | **84** | **0** | 84 |

热路径一个都没有，是因为 `robovm-rt 3.0.1` 里确实带着 `java/nio/file/*`、
`java/time/*`、`java/util/stream/*`、`java/util/function/*`、`java/util/Optional`，
`java/nio/channels/FileChannel` 也在；而 2.3.26 的 rt 里这些**一个都没有**
（实测：`java/util/function/Function`、`java/time/Instant`、`java/nio/file/Path`
在 2.3.26 的 rt jar 里全部不存在）。

所以结论要改：**「缺一堆 Java 8 API」这个问题在 2.3.26 上成立，在 3.0.1 上不成立。**
正确动作不是给 `java.awt` 单独打补丁，而是把工装的 `robovmVersion` 换成 3.0.1，
再用自动生成的桩把剩下 84 个冷路径类补齐。

### 桩怎么来的（`pipeline/scripts/make-stub-jar.sh`）

1. `pipeline/tools/ScanRefs.java`（ASM）扫目标 jar，输出每个缺失 owner 的
   类/接口/方法/字段引用，并且**区分 invokevirtual 与 invokestatic / invokeinterface**
   —— 这个区分是必须的：把实例方法造成 static，链接器会直接判不匹配。
2. 热路径包（`java/nio/file`、`java/nio/channels`、`java/time`、`java/util/stream`、
   `java/util/function`、`java/util/concurrent`、`java/lang/invoke`、`jdk/internal`、
   `sun/nio`）**一律不造桩**，只在日志里点名——桩了就是"编得过、跑起来 NPE"。
3. `pipeline/tools/GenStubs.java` 造 class：类/接口区分、异常类挂 RuntimeException、
   方法体返回 0 / null / false。
4. 产物落到 `aot-input/jdk-stubs.jar`，`build.gradle` 的 `fileTree(dir: aotInput)`
   自动吃进 classpath，不需要额外改 gradle。

本机实测（Linux，用官方 client.jar + 112 个依赖 jar）：

```
robovm 3.0.1 + 84 个桩 → 缺失类 0
桩 jar 全量 -Xverify:all 加载：ok=84 fail=0
robovm 2.3.26 + 101 个桩 → 仍缺 108（热路径），AOT 会断在那里
```
