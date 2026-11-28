#!/usr/bin/env bash
# ============================================================
# 从 Amethyst（Pojav 的 iOS 分支）的完整源码包里，把「我们真正能用的那几块」抽出来。
#
# 用法：
#   ./extract-amethyst.sh /path/to/Amethyst-iOS-complete.zip
#
# 产物：pipeline/bridge/vendor-ios/
#   Frameworks/  libEGL.framework / libGLESv2.framework / libMoltenVK.dylib
#                libgl4es_114.dylib / libGLESv2 / libshaderc.dylib / libopenal.dylib
#                liblwjgl*.dylib（这些是 JNI 版，只做参考，AOT 用不了）
#   MobileGlues/ 桌面 GL→GLES 翻译器源码（需在 Mac 上 cmake 出 .dylib）
#   jars/        lwjgl 的自定义 iOS 版 jar + caciocavallo（AWT 后端参考）
#   refs/        gl_bridge.m / egl_bridge.m / GLFW.java：EGL 与窗口的参考实现
#
# 不抽的东西：xcodeproj、Xcode 资产、JIT 相关（dyld_patch_platform.m 等）——
# 我们走 AOT，不用 JIT，那部分对我们没有价值。
# ============================================================
set -euo pipefail
ZIP=${1:?用法: extract-amethyst.sh <Amethyst-iOS-complete.zip>}
OUT="$(cd "$(dirname "$0")" && pwd)/vendor-ios"

command -v unzip >/dev/null || { echo "error: 需要 unzip"; exit 1; }
[ -f "$ZIP" ] || { echo "error: 找不到 $ZIP"; exit 1; }

mkdir -p "$OUT"/{Frameworks,MobileGlues,jars,refs}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "== 解包（只挑需要的）=="
unzip -q "$ZIP" \
  'Natives/resources/Frameworks/*' \
  'Natives/external/MobileGlues/*' \
  'Natives/ctxbridges/*' \
  'Natives/egl_bridge.m' \
  'Natives/awt_xawt/*' \
  'JavaApp/libs/lwjgl/*' \
  'JavaApp/libs/caciocavallo*/*' \
  'JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java' \
  -d "$TMP" 2>/dev/null || true

cp -R "$TMP"/Natives/resources/Frameworks/* "$OUT/Frameworks/" 2>/dev/null || true
cp -R "$TMP"/Natives/external/MobileGlues/*  "$OUT/MobileGlues/" 2>/dev/null || true
cp -R "$TMP"/JavaApp/libs/lwjgl/*             "$OUT/jars/" 2>/dev/null || true
cp -R "$TMP"/JavaApp/libs/caciocavallo* "$OUT/jars/" 2>/dev/null || true
cp "$TMP"/Natives/ctxbridges/*.m "$TMP"/Natives/ctxbridges/*.h "$OUT/refs/" 2>/dev/null || true
cp "$TMP"/Natives/egl_bridge.m "$OUT/refs/" 2>/dev/null || true
cp "$TMP"/Natives/awt_xawt/*.m "$OUT/refs/" 2>/dev/null || true
cp "$TMP"/JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java "$OUT/refs/GLFW-pojav.java" 2>/dev/null || true

echo
echo "抽出来的大小："
du -sh "$OUT"/* 2>/dev/null
cat <<'NOTE'

下一步（都在 Mac 上）：
  1) cd pipeline/bridge/vendor-ios/MobileGlues/src/main/cpp
     cmake -G Xcode -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 ...
     → 产出 libmobileglues.dylib，放进 App 的 Frameworks/
  2) bridge/glfw-ios/GLFWIos.m 会被壳工程编译，dlopen 找 libmobileglues.dylib
  3) lwjgl*.dylib 是 JNI 版，AOT 下不可用，只当符号表参考
NOTE
