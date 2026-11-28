# 架构与契约

## 三层

| 层 | 是什么 | 谁负责 |
|---|---|---|
| 容器 | iOS App（一个 IPA） | Swift 壳 |
| 壳 | 登录、版本选择、隔离目录、启动参数、日志 | Swift（`Sources/`） |
| 游戏 | 每个版本一份 MobiVM AOT 二进制 | 构建期产物（`Frameworks/Versions/<id>/`） |

壳**不碰** GL、不碰 tick、不解析 jar、不启动 JVM。它只把「你是谁、去哪读文件、视口多大」交给游戏。

## 壳 → 游戏 的唯一契约（MobiVM framework target）

依据：`robovm-gradle-plugin 2.3.26` 的 `FrameworkTarget.getTargetExportedSymbols()` 返回

```
JNI_* / rvmInstantiateFramework / rvmInitializeFrameworkWithJVM / OBJC_CLASS_$_*
```

`librobovm-frameworksupport.a` 里的 `frameworksupport.m` 带一个
`__attribute__((constructor))` 的 module initializer：**framework 被 dlopen 时它自己
调 `JNI_CreateJavaVM`，并把编译期收集到的所有 `@CustomClass` 类注册到 ObjC runtime。**
所以壳不需要、也不能自己起 JVM。

Java 入口：

```java
@CustomClass("MobiLiteGame")                    // 必须是 @CustomClass
public class MobiLiteGame extends NSObject {
    @Method(selector = "startWithConfig:")
    public static NSNumber startWithConfig(String json) { … }   // 返回 0 = 正常退出
}
```

Swift 壳：

```swift
dlopen(path, RTLD_NOW | RTLD_LOCAL)             // 构造函数在这里起 JVM
dlsym(h, "rvmInstantiateFramework")              // 只用于判定"是不是 framework 产物"，不调用
NSClassFromString("MobiLiteGame")                // 预加载完成后立刻可见
perform(NSSelectorFromString("startWithConfig:"), with: json as NSString)   // → NSNumber
```

**不存在 `JLGameEntry` 这个 C 符号。** 在 robovm-rt / robovm-objc / robovm-cocoatouch /
robovm-gradle-plugin 四个 jar 里全量搜都搜不到，它是早期凭 dylib 形态臆想的名字，
真机上就表现为「二进制里没有 JLGameEntry 符号」，而且会挡住后面一切。

## 启动参数（唯一的接口）

`GameLaunchConfig`（Swift）/ `LaunchConfig`（Java）字段必须一一对应：

```
versionID, javaMajor,
gameDir, savesDir, assetsDir, nativesDir, logsDir,
username, uuid, accessToken, skinVariant,
memoryMB, renderWidth, renderHeight, locale, fullscreen
```

- 落盘到 `versions/<id>/session.json` 时会**把 accessToken 打成 \*\*\***，方便排查 URL/路径问题又不泄露。
- 真正的 token 只在这个 JSON 里传一次，不落盘、不写日志（日志里只打长度）。

## 为什么必须退出再切版本

每个版本的 AOT 产物自带：

- 自己的桥接/桩类（同名类可能两套）
- 自己的 native 绑定表（`RTLD_LOCAL` 也挡不住全局符号重名）
- 自己的线程/GL 上下文

同一个进程里同时持有两份 → 谁先注册谁生效，表现就是"切过去黑屏""某个版本渲染错乱"。
所以切换语义固定为：**stop → 回壳 → start 另一个**。

## 失败时先看哪里

| 现象 | 先查 |
|---|---|
| 点了没反应 | `versions.json` 里有没有这个版本、对应二进制在不在（设置页/日志都有） |
| 启动立刻返回非 0 | 壳日志 + `Documents/MobiLite/versions/<id>/logs/game-<id>.log` |
| dlopen 失败 | 签名 TeamID 是否与 App 一致；`ArchCheck` 是否报 x86_64 |
| 报「这不是 MobiVM framework 产物」 | 二进制里缺 `rvmInstantiateFramework`：产物形态不对 |
| 报「ObjC 类 MobiLiteGame 没注册上」 | Java 入口类用了 `@NativeClass`（要用 `@CustomClass`），或被 tree shaker 删了 |
