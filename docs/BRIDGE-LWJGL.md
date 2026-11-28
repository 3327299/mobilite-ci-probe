# LWJGL replacement layer (v26)

## What this is

MobiVM AOT cannot run LWJGL: `org.lwjgl.system.JNI` is native, and
`NativeMethodCompiler` turns an unbound native into a stub that calls
`bcResolveNative` and **silently returns 0 when the symbol is missing**. A
silent 0 means "GL works, but draws nothing" - undebuggable.

So the whole `org.lwjgl` surface MC touches is replaced by Java classes with
the same names and the same descriptors, implemented on top of:

| Need | Provider |
|---|---|
| native memory | `org.robovm.rt.VM` (`malloc`/`free`/`memcpy`/`memset`/`getInt`/`setInt`...) |
| wrap a native block as a buffer | `VM.newDirectByteBuffer(address, capacity)` |
| buffer address | `sun.nio.ch.DirectBuffer.address()` (every direct buffer in RoboVM implements it) |
| GL / GLES calls | `@Bridge(symbol = "glXxx", optional = true)` against the `OpenGLES` framework |
| window / context / input | existing `MobiGLFW` (`bridge/glfw-ios/GLFWIos.m`) |

## Coverage

Measured, not estimated: `pipeline/tools/CheckLwjglRefs.java` compares every
`org/lwjgl` constant-pool reference in the official 1.21.4 `client.jar`
against the compiled bridge tree.

```
checked=392  missingMethod=0  missingField=0  missingClass=0
```

392 = 292 method refs + 8 field refs + 92 class/interface refs. Descriptors
match exactly, which is what AOT needs.

## What is actually implemented

| Area | State |
|---|---|
| `system.MemoryUtil` / `MemoryStack` / `PointerBuffer` / `Pointer` | real, over `VM.malloc` + `DirectBuffer.address()`; no fake address table |
| `opengl.GL11` / `GL13` / `GL14` / `GL15` / `GL20` / `GL20C` / `GL30` / `GL32` / `GL32C` | mapped to ES2/ES3 symbols; unmappable four are logged/thrown, not faked |
| `glfw.GLFW` + callbacks + `GLFWVidMode` / `GLFWImage` | real window via `MobiGLFW`, one 1179x2556@60 mode, input ring unchanged |
| `openal` (`AL10` / `ALC10` / `ALC` / `AL`) | **silent backend**: device "opens", every call no-ops. Boots without audio instead of aborting |
| `stb`, `util/freetype`, `util/tinyfd` | generated shims that throw `LWJGL shim not implemented: <name>` |

Anything unimplemented throws with its own name. That is deliberate: the first
failure names the module, instead of a black screen.

## The four desktop-only GL calls

`glDrawPixels`, `glGetTexImage`, `glGetTexLevelParameteri` throw;
`glLogicOp`, `glPolygonMode` log once and do nothing. None of them are on the
render hot path in 1.21.4.

## Known walls (not solved by this layer)

1. **GLSL**. MC compiles GLSL 150 core shaders. ES 3.0 wants `300 es` plus
   precision qualifiers and different built-ins. The bridge will faithfully
   report the driver's compile log via `glGetShaderInfoLog`, but the shaders
   themselves still have to be rewritten (that is what GL4ES/ANGLE do for
   other iOS ports).
2. **FreeType**. MC 1.21 builds its font atlas through `org.lwjgl.util.freetype`
   (25 call sites). iOS ships no libfreetype, so this needs either a
   cross-compiled freetype or a CoreText-based replacement for the 25 entries.
3. **ES 3.0 vs GL 3.2**. Instancing, VAO, UBO, MRT are fine; `glDrawElementsBaseVertex`,
   geometry shaders, `glMapBuffer` are not there. `GL15.glMapBuffer` is emulated
   through `glMapBufferRange` using the size recorded at `glBufferData`.

## Build-time notes

- `assemble-aot-input.sh` compiles the bridge with
  `-source 8 -target 8 -bootclasspath <robovm-rt>` **not** `--release 8`,
  because `sun.nio.ch.DirectBuffer` and `org.robovm.rt.VM` live in the MobiVM
  rt and `--release 8` hides `sun.*`.
- After compiling, every class the bridge provides is deleted from the merged
  input tree before the bridge is copied in, so a jar can never shadow it.
- `robovm.xml` gained `<pattern>org.lwjgl.**</pattern>`: without it the tree
  shaker drops shim classes that only MC reflects into.
- `GLFWIos.m` gained `startWithWidth:height:scale:`, `framebufferWidth`,
  `framebufferHeight`. The old Java side declared selectors that did not exist
  in the `.m` (struct-returning `framebufferSize` only); narrow builds never
  called them, so it was invisible until now.

## Verification status

- Verified locally: compiles clean against robovm-rt/objc/cocoatouch 3.0.1 +
  bro-bridge; 392/392 refs covered.
- Not verified: any runtime behaviour on device. Nothing in this layer has run
  on iOS yet.

---

# 追加：字体与着色器（这轮把最后两条"启动必经"补掉了）

## FreeType -> 纯 Java TrueType 引擎

MC 1.21 的字体图集走 `org.lwjgl.util.freetype` 的 25 个调用点，iOS 上没有
libfreetype。这轮没有走"CoreText 桥"（要改 ObjC，没法在本机验证），而是写了
`TtfFont`：glyf/loca/cmap(4/6/12)/hmtx 解析 + 二次曲线展平 + 4x4 超采样填充。

- 已实现：`FT_Init_FreeType` / `FT_New_Memory_Face` / `FT_Set_Pixel_Sizes` /
  `FT_Load_Glyph` / `FT_Select_Charmap` / `FT_Get_First_Char` / `FT_Get_Next_Char` /
  `FT_Get_Font_Format` / `FT_Error_String` / `FT_Done_*`，以及
  `FT_Face.glyph()` / `FT_GlyphSlot.{bitmap,advance,bitmap_left,bitmap_top}` /
  `FT_Bitmap.{width,rows,pixel_mode,buffer}` / `FT_Vector.{x,y,set,malloc}`。
- 已支持复合字形（ARGS_ARE_XY_VALUES + 2x2 矩阵），够覆盖拉丁附加符号。
- 语料验证：本机拿 DejaVuSans.ttf 渲染 A/g/M，16px，输出轮廓与字形一致
  （A 宽 11 高 12，advance=701/64≈10.96px）。
- 不支持的：CFF 轮廓（OTF）、hinting、kerning。CFF 字体仍能解析、仍报 advance，
  但字模为空并在日志里点名一次。
- 字模缓冲区按 slot 复用，重载时释放，不会每个字漏一块 direct memory。

## GLSL 150 -> 300 es 运行时改写

`org.lwjgl.opengl.GlslEs` 在 `glShaderSource` 落地前改文本：版本行替换成
`#version 300 es`、插入 `precision highp float/int;`、删掉 `#extension GL_ARB_*` 与
`layout(location=...)`（ES 3.0 没有显式 attrib location）、`texture2D/Cube` -> `texture`、
老式 `varying/attribute` 与 `gl_FragColor` 兜底成 in/out + 自定义 out。

MC 1.21 的 core shader 本身已经是 in/out + 自定义输出的写法，所以主要就是版本行和精度声明。
改不动的部分（比如 ES 3.0 真没有的内建）不会被悄悄吞掉——驱动会通过
`glGetShaderInfoLog` 把原文吐回来。

本机对三段样例（顶点 / 片元 / 老式写法）做了文本级验证，输出顺序正确：
`#version 300 es` -> 两条 precision -> 自定义 out -> 原体。

## MC 启动参数按 1.21.4 的真实 option 表对齐

从 `net/minecraft/client/main/Main.class` 的字符串表里核对，1.21.4 认的参数是
demo / disableMultiplayer / disableChat / fullscreen / fullscreenWidth / fullscreenHeight /
width / height / username / version / gameDir / assetsDir / assetIndex / uuid /
accessToken / clientId / xuid / userType / versionType / resourcePackDir / quickPlay*。
**没有 `--nativesDir`**，原来传了会让 joptsimple 直接抛 UnrecognizedOptionError。
已删掉，补上 `--fullscreenWidth/Height`、`--clientId`、`--xuid`。

## 仍在 throw 的只剩四个桌面专有 GL 入口

`GL11.glDrawPixels` / `glGetTexImage` / `glGetTexLevelParameteri` 抛异常，
`GL15.glMapBuffer` 在没有尺寸记录时抛异常。其余全部有实现或明确的静默降级。

## 验证状态

- 本机：bridge 86 个源文件编译零错；392/392 引用覆盖；字体渲染有真实语料；
  GLSL 改写有文本级用例。
- 设备：零运行。这一版仍然是"纸面完整"，能不能进游戏只有真机知道。
