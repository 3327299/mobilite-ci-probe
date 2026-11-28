# 把 MC 版本内置进 IPA（CI 在 macOS 上跑）

## 一句话

源码里**不放** 100MB 的游戏数据；版本内容是「打 IPA 的那一刻」被下下来、降级、AOT 编成原生二进制、
再塞进 `Frameworks/Versions/1.21.4/` 的。所以仓库还是几十 KB，出来的 IPA 里是真的有版本。

## 为什么不能在我这边（Linux）编

MobiVM 的 AOT 链条是：`class → LLVM IR → arm64 → Xcode clang/lipo`。最后一步只有 macOS 有。
Linux 能做的：下载、降级、验证、打包 —— 这些我全跑通了（下面有实测数据）。

## 实测（2026-11-26，本机 Linux，真官方数据）

| 项 | 结果 |
|---|---|
| `client.jar` | 28,335,587 B（官方 piston-data，1.21.4） |
| 编译期依赖 | 62 个（跳过 `natives-*`，iOS 用 GLFW 桥接，不要 LWJGL 原生库） |
| 降级耗时 | 约 5 分钟（61 个依赖 + 客户端） |
| 降级产物 | `client-shaded.jar` 28MB，**8956 个类，全部 class version = 52** |
| 整体 out 目录 | 119MB（jar + libs） |

命令（我在 Linux 上就是这么跑的，可复现）：

```bash
python3 pipeline/scripts/fetch-vanilla.py 1.21.4 /tmp/mc1214
JVD_JAR=$HOME/.tools/jvmdowngrader-all.jar \
  ./pipeline/scripts/downgrade-all.sh /tmp/mc1214/client.jar /tmp/mc1214/libs /tmp/mc1214/out 52
```

## CI 怎么跑

`.github/workflows/build-ipa.yml`（手动触发，两个开关）：

- `version` 默认 `1.21.4`
- `aot=1` 真跑 MobiVM；`aot=0` 只出壳（探针用，几分钟）

流程：拉官方 → 降级全量 → 验类 → MobiVM AOT → XcodeGen 出未签名 IPA → 上传 artifact。

## 先说清楚会卡在哪（别抱错预期）

AOT 是封闭世界，没被静态引用到的类要 `forceLinkClasses` 点名，漏一个就是运行期 `NoClassNotFoundException`。
现在 `pipeline/version-build/robovm.xml` 里我只点了 `com.mobilite.game.**`，接 MC 要补
`net.minecraft.**` / `com.mojang.**`，一补就是 8956 类全编 ——runner 容易 OOM，也可能撞上：

1. **95 个 AWT/Swing 桩没写**（`ClassValue`、`SerializedLambda` 已写）。MC 走 headless 路径时不一定用得到，但一旦引用就 `NoClassDefFoundError`。
2. **GL 层**：MobiVM 编出来的代码要调 `libGLESv2`，桥接在 `bridge/glfw-ios/GLFWIos.m`，还没接进 AOT 目标。
3. **robovm 3.0.1 的 gradle 插件坐标**没核实过（`build.gradle` 现在默认 2.3.26）。

所以合理的第一次目标不是「进游戏」，而是：**编出二进制 → 装上 → 壳能 dlopen → 日志里出现第一行 MobiLiteGame 的输出**。
