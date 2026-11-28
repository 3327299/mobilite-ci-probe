#!/usr/bin/env bash
# ============================================================
# 组装 AOT 输入：把「降级后的客户端 + 全部依赖 + 我们的桥接」并成**一个** jar
#
# 为什么必须合并且去重：
#   1) LWJGL 的 org.lwjgl.glfw.GLFW 是 JNI 实现，AOT 里没法用；我们自写的同名类要顶掉它。
#      两份同名类同时进链接器 = duplicate class，必须只留一份。
#   2) libs 里 62 个 jar 各自带 META-INF 签名文件，合并后必须删掉，否则校验会炸。
#
# 用法：assemble-aot-input.sh <shaded-client.jar> <libs-dir> <out-dir>
# ============================================================
set -euo pipefail
SHADED=${1:?缺降级后的 client jar}
LIBS=${2:?缺 libs 目录}
OUT=${3:?缺输出目录}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(cd "$(dirname "$OUT")" && pwd)/aot-tmp"
ROBOVM_RT="${ROBOVM_RT:-$HOME/.tools/robovm-rt.jar}"
# 3.0.x 把 org.robovm.rt.bro.*（NativeObject / VoidPtr）拆进了独立 artifact
# robovm-bro-bridge；2.3.26 里这些还在 rt 里。缺了它 javac 会报
# "cannot access NativeObject"，桥接类直接编不过。
ROBOVM_BRO="${ROBOVM_BRO:-$HOME/.tools/robovm-bro-bridge.jar}"
ROBOVM_OBJC="${ROBOVM_OBJC:-$HOME/.tools/robovm-objc.jar}"
ROBOVM_COCOA="${ROBOVM_COCOA:-$HOME/.tools/robovm-cocoatouch.jar}"
mkdir -p "$OUT"

echo "== 1) 摊开客户端 + 所有依赖 =="
rm -rf "$WORK/x"; mkdir -p "$WORK/x"
(cd "$WORK/x" && unzip -q "$SHADED")
n=0
for j in "$LIBS"/*.jar; do
  (cd "$WORK/x" && unzip -q -o "$j" 2>/dev/null || true)
  n=$((n+1))
done
echo "  摊开 $n 个依赖"

echo "== 2) 剔 LWJGL 的 GLFW 实现 + 各 jar 的签名文件 =="
# 只删 GLFW 本类和它的内部类；GLFWKeyCallbackI 这些接口是真 LWJGL 的 API，必须留着
find "$WORK/x/org/lwjgl/glfw" \( -name 'GLFW.class' -o -name 'GLFW\$*.class' \) -delete 2>/dev/null || true
rm -f "$WORK"/x/META-INF/*.SF "$WORK"/x/META-INF/*.RSA "$WORK"/x/META-INF/*.DSA 2>/dev/null || true
rm -rf "$WORK"/x/META-INF/versions 2>/dev/null || true   # 多版本 jar 的 ≤52 副本会打架

echo "== 3) 编译桥接 Java（--release 8）=="
for f in "$ROBOVM_RT" "$ROBOVM_OBJC" "$ROBOVM_COCOA"; do
  [ -f "$f" ] || { echo "error: 缺 ${f}（CI 里由 '拉 MobiVM 运行时 jar' 这一步准备）"; exit 1; }
done
mkdir -p "$WORK/bridge"
CP="$WORK/x:$ROBOVM_RT:$ROBOVM_OBJC:$ROBOVM_COCOA"
[ -f "$ROBOVM_BRO" ] && CP="$CP:$ROBOVM_BRO"
# 这里不能用 --release 8：桥接层要用 sun.nio.ch.DirectBuffer（拿真实地址）和
# org.robovm.rt.VM（malloc/memcpy/newDirectByteBuffer），这两样都在 MobiVM 的 rt 里，
# --release 8 会拿 ct.sym 把 sun.* 屏蔽掉。把 rt 当 bootclasspath 才对。
javac -source 8 -target 8 -proc:none -encoding UTF-8 \
  -bootclasspath "$ROBOVM_RT" -cp "$CP" -d "$WORK/bridge" \
  $(find "$ROOT/bridge/java" -name '*.java')

echo "== 4) 桥接类并入（同名类先把 jar 里那份删掉，保证桥接层优先）=="
# 桥接层覆盖的不只是 GLFW：opengl / openal / system / stb 的 JNI 实现都要被顶掉。
while IFS= read -r f; do
  rm -f "$WORK/x/$f"
done < <(cd "$WORK/bridge" && find . -name '*.class' -print)
cp -R "$WORK/bridge/." "$WORK/x/"
rm -f "$OUT/aot-input.jar"
(cd "$WORK/x" && zip -qr "$OUT/aot-input.jar" .)
echo "  输入：$OUT/aot-input.jar ($(du -h "$OUT/aot-input.jar" | cut -f1))"

# 自检：GLFW 只剩我们那份
if unzip -p "$OUT/aot-input.jar" org/lwjgl/glfw/GLFW.class >/dev/null 2>&1; then
  echo "  GLFW.class: 已由桥接层提供"
else
  echo "  warn: aot-input 里没有 GLFW.class —— 桥接没进去，AOT 会找不到 org.lwjgl.glfw.GLFW"
fi
