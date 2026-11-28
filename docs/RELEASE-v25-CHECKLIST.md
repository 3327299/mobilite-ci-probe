# v25：13:50 那次启动的判读 + 下一道墙（LWJGL）

## 1. 这次日志到底证明了什么

```
13:50:08 [INFO] 启动 1.21.4 · ...
13:50:08 [INFO] MobiLiteGame.startWithConfig 返回 0
```

- **链路闭合，是第一次**：dlopen 成功 → framework 的 module initializer 起好 JVM →
  `NSClassFromString("MobiLiteGame")` 拿到类 → `+startWithConfig:` 被真的调用到。
  这四步以前一直是断的（`JLGameEntry` 那版连类都找不到）。
- **"返回 0" 不是成功**。它是 `GameBootstrap` 在 `Class.forName("net.minecraft.client.main.Main")`
  失败后的兜底返回值 —— 也就是**窄口径构建**：二进制里只有 `com.mobilite.game.**` 四个类 +
  MobiVM 运行时，没有 MC。截图里那条橙色项（"MC 代码已编入 · 窄口径构建：二进制里没有 MC 主类"）
  就是同一件事的另一种说法。
- 49.8MB 这个体积对应的是 **framework 运行时**（MobiVM 引擎 + 入口 4 类 + 桩），
  不是"内置了 1.21.4 游戏代码"。真把 8956 个类编进去，二进制会明显更大。

所以现在的准确状态是：**壳 → JVM → Java 入口这条线通了；游戏代码还没上机。**

## 2. 下一道墙不是 AWT，是 LWJGL（实测数据）

用官方 1.21.4 client.jar（28,335,587 B）扫常量池引用，只统计对 `org/lwjgl/**` 的：

| 子系统 | 被引用类 | 方法引用 |
|---|---|---|
| glfw | 37 | 76 |
| opengl | 18 | 117 |
| openal | 9 | 34 |
| system | 5 | 33 |
| util（freetype/tinyfd） | 7 | 26 |
| stb | 4 | 6 |
| **合计** | **80** | **292** |

对照实现方式：

- `lwjgl-3.3.3.jar` 里 **0 处** `org/robovm` 注解 → 它不是 RoboVM 绑定，是纯 JNI/dlsym 派。
- `org.lwjgl.system.JNI` 的方法全是 `native`（`invokePB/invokeC/invokePP...`），
  `MemoryUtil` 也有 native（`nmemAlloc` 之类）。
- RoboVM 对"没有 `@Bridge` 的 native 方法"的编法（`NativeMethodCompiler.createNative`）：
  生成一个 thunk → 调 `bcResolveNative(...)` → **解析不到就返回 0/null**，不是抛错。
  含义：full 口径**大概率编得过**，但运行期表现是"GL 调用全是空操作（黑屏）"或
  "`MemoryUtil` 返回 null 直接 NPE"，而不是编译失败。

我们目前的桥只覆盖 GLFW 的十来个入口（`bridge/java/org/lwjgl/glfw/GLFW.java`），
opengl / openal / system / stb / util 全为 0。**这才是 full 之后要打的仗。**

顺带把 AWT 从怀疑名单里划掉：3.0.1 缺的 84 个类里 AWT 只占 18 个，且全在非启动路径
（截图/皮肤/输入法），进主菜单用不到；桩已经把它们盖住了。

## 3. 本版改了什么（基于你上传的 v24 可编译源码）

| 文件 | 改动 | 目的 |
|---|---|---|
| `GameBootstrap.java` | 窄口径分支 `return 0` → `return 6`，并把 `Class.forName` 抛的东西写进日志 | 0 的语义是"正常退出"，用它冒充成功正是这次日志误导人的原因 |
| `AOTRuntime.swift` | 新增 `explain(rc)`：0/1/2/3/4/6 各有中文解释，日志打 `返回 6：窄口径二进制…` | 以后光看启动器日志就知道死在哪一层，不用再去翻游戏日志 |
| 同上 | 启动结束固定打印游戏侧日志路径 `<gameDir>/logs/game-<id>.log` 与字节数 | 用户不用猜日志在哪；`GameLog` 的命名本来就是固定的 |
| 同上 | `.nonZeroExit` 的文案改成走 `explain` | 原来只写"返回码 6"，等于没说 |
| `docs/` | 本文件 | — |

## 4. full 口径的预期（写在这里，免得下次再惊讶）

1. 编译：8956 类 + 75/84 桩 + 292 个 LWJGL native 声明。桩数比你这次报的 75 和我这边 84
   不一致，是 have 集合不同（你把 bro-bridge 也扫进去了），不影响"热路径 0"。
2. 链接：`bcResolveNative` 找不到符号不会中断链接，所以链接期大概率**过**。
3. 运行期按顺序最可能撞：
   - `MemoryUtil.nmemAlloc` 返回 null → MC 初始化 stage 直接 NPE（最早、最好认）；
   - 或 `GL.createCapabilities()` 之后所有 `glXxx` 空操作 → 黑屏但线程活着；
   - `ALC10.alcOpenDevice` 返回 0 → 声音初始化崩（可用空音频设备桩绕过）。
4. 顺序建议：先 full 编一次，**不要**同时动桥。拿 `build.log` + 真机回显的 rc + 游戏日志，
   再按"先 memory → 再 GL → 最后 audio"补 Java 侧替身层。一次只动一层。
