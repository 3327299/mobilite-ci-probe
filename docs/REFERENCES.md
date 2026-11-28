# 外部参考资料（2026-11-27 现查）

## MobiVM（原 RoboVM 的社区 fork）

- 官网 <https://mobivm.github.io/>：AOT，字节码 → LLVM IR → 原生代码，无解释器。
- 上手文档 <https://mobivm.github.io/dev/>：**3.x 支持 Java 8 / Java 11 的大部分运行时特性，libcore 取 Android 12**；
  但 3.x 的 IDE/Gradle 插件目前只有 **snapshot** 版。这条直接影响我们要不要把 `robovmVersion` 从 2.3.26 升到 3.0.1：
  升上去能少踩 Java 8 API 的坑，代价是要吃 snapshot 的不稳定。
- 仓库 <https://github.com/MobiVM/robovm> 仍在维护（相关仓库页显示最近一次提交在近期）。
- 已知限制（RoboVM 时代就有的）：无运行期字节码加载、无动态 JNI、**iOS 必须有 Mac**。

## 最有用的一篇实践文（xcframework 路线）

<https://appdelegate.net/posts/java-on-ios/java-on-ios/>（2024-05）

要点对照 2.3.26 源码后的结论：

1. `<os>ios</os>` + `<arch>arm64</arch>` + `<target>xcframework</target>` 才能出 `.xcframework` 给 Swift 用。
   `FrameworkTarget.matches()` 在 2.3.26 里接受 `framework` / `xcframework`。
2. **教程里的 `headers/` + `modulemap` 配置在 2.3.26 不成立**：`Config` 类没有这两个 XML 字段，
   写进 `robovm.xml` 会直接 `ElementException`。头文件与 modulemap 文件仍留在
   `pipeline/version-build/headers/`、`modules/`，但要等后续步骤手动拷进 framework 的
   `Headers/` 与 `Modules/` 目录，Swift 才能 import。
3. 依赖没 link 进来时的表现是 **EXC_BAD_ACCESS**，不是 `NoClassDefFoundError` —— 调试时别往错方向查。
4. `forceLinkClasses` 用通配符最省事，但会让二进制变大；先宽后窄地收。
5. 该文作者当时的 MobiVM 只兼容 Java 7，Java 8 要「experimental build」；我们现在用的 2.3.26 有多新，得在 CI 上试一遍才知道。

## JvmDowngrader

- 文档 <https://jvmdowngrader.wagyourtail.xyz/>：除了 CLI，还有 Gradle 任务
  `xyz.wagyourtail.jvmdg.gradle.task.files.DowngradeFiles` / `ShadeFiles`，可以直接对 FileCollection 降级。
  → 以后如果想把「下载 → 降级」也塞进 Gradle（少一个 shell 步骤），走这个任务。
- Maven Central 坐标：`xyz.wagyourtail.jvmdowngrader:jvmdowngrader:2.0.1`，`-all.jar` 自带依赖，
  我们 CI 就是直接拉这个 all.jar（1.6MB 左右）。

## 没找到但想找的

- MobiVM 官方对 **大 classpath（≈9000 类）** 的编译内存/时间建议：文档里没有，只能在 runner 上实测。
- GLES 3 / MobileGlues 在 MobiVM 下的接入示例：没有公开案例，仍是我们自己拼。
