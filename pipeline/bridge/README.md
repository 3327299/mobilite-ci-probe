# bridge/

这里放「Java 世界和 iOS 原生世界之间」的那一层。

```
stubs/           java.* 缺类的补丁（ClassValue / SerializedLambda 已写；AWT 待补）
extract-amethyst.sh  从 Amethyst 包里抽出可复用的 GL 资产（MobileGlues / EGL / 参考代码）
vendor-ios/          上一步的产物（不进版本库，体积 200MB 级，跑脚本生成）
../bridge/glfw-ios/  窗口 + EGL 上下文层（ObjC，不依赖 JVM）
../bridge/java/      MobiVM 侧的替代类（org.lwjgl.glfw.GLFW 的 AOT 版）
```

`build-version.sh` 会把本目录下所有 `*.jar` 带进 AOT 输入，所以桩包编完自动生效。
