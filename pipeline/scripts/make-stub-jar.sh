#!/usr/bin/env bash
# ============================================================
# 生成「编译期桩 jar」，喂给 MobiVM 的 AOT classpath。
#
# 解决什么问题：MobiVM 的链接器遇到「引用了但找不到的类」会直接终止编译
# （java/awt/Color not found）。MC 1.21.4 里有一批这样的一次性/冷路径引用
# （AWT / Swing / ImageIO / JMX / JFR / javax.sound），它们的答案是桩。
#
# 不解决什么：java.nio.file / java.time / java.util.stream / java.util.function /
# java.util.Optional 这些是热路径（只要一跑就用到），桩会让它在读资源时 NPE，
# 必须换成真实实现（desugar_jdk_libs 路线），这不是本脚本的职责。脚本会把这些
# 「不能桩」的包单独打出来，别自欺欺人。
#
# 用法：make-stub-jar.sh <client.jar 或降级后 jar> <libs 目录> <aot-input 目录>
# ============================================================
set -euo pipefail

TARGET=${1:?用法: make-stub-jar.sh <jar> <libs-dir> <aot-input-dir>}
LIBS=${2:?缺 libs 目录}
AOT_IN=${3:?缺 aot-input 目录}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TOOLS="$ROOT/pipeline/tools"
OUT_JAR="$AOT_IN/jdk-stubs.jar"
WORK="${WORK:-$ROOT/pipeline/build/stubs}"
ASM_JAR="${ASM_JAR:-$HOME/.tools/asm.jar}"
CLS="${CLS:-$WORK/tools}"

mkdir -p "$WORK" "$CLS" "$AOT_IN"

ROBOVM_RT="${ROBOVM_RT:-$HOME/.tools/robovm-rt.jar}"
ROBOVM_OBJC="${ROBOVM_OBJC:-$HOME/.tools/robovm-objc.jar}"
ROBOVM_COCOA="${ROBOVM_COCOATOUCH:-$HOME/.tools/robovm-cocoatouch.jar}"
ROBOVM_BRO="${ROBOVM_BRO:-$HOME/.tools/robovm-bro-bridge.jar}"

have_jars() {
  local out=""
  for j in "$ROBOVM_RT" "$ROBOVM_OBJC" "$ROBOVM_COCOA" "$ROBOVM_BRO"; do
    [ -f "$j" ] && out="$out$j:"
  done
  for j in "$LIBS"/*.jar; do [ -f "$j" ] && out="$out$j:"; done
  echo "${out%:}"
}

if [ ! -f "$ASM_JAR" ]; then
  echo "[stubs] 拉 asm（只有 125KB，用来读 class 文件）"
  mkdir -p "$(dirname "$ASM_JAR")"
  curl -fsSL -o "$ASM_JAR" \
    "https://repo1.maven.org/maven2/org/ow2/asm/asm/9.7/asm-9.7.jar"
fi

echo "[stubs] 编译工具"
JAVAC_BIN="${JAVAC_BIN:-$(command -v javac || true)}"
[ -z "$JAVAC_BIN" ] && JAVAC_BIN="/home/user/jdk21/bin/javac"
[ -x "$JAVAC_BIN" ] || { echo "error: 找不到 javac（设 JAVAC_BIN）" >&2; exit 3; }
JAVA_BIN="${JAVA_BIN:-$(dirname "$JAVAC_BIN")/java}"
"$JAVAC_BIN" -proc:none -cp "$ASM_JAR" -d "$CLS" \
  "$TOOLS/ScanRefs.java" "$TOOLS/GenStubs.java"

echo "[stubs] 扫引用：$(basename "$TARGET")"
"$JAVA_BIN" -cp "$CLS:$ASM_JAR" ScanRefs "$TARGET" "$(have_jars)" "$WORK/refs.txt"

echo "[stubs] 生成 skip 清单（已有的类不重复造）"
python3 - "$TARGET" "$LIBS" "$WORK/refs.txt" "$WORK/skip.txt" "$ROBOVM_RT" "$ROBOVM_OBJC" "$ROBOVM_COCOA" "$ROBOVM_BRO" <<'PY'
import sys, zipfile, glob, os
target, libs, refs, skip = sys.argv[1:5]
extra = sys.argv[5:]
known = set()
jars = [target] + list(extra) + sorted(glob.glob(os.path.join(libs, "*.jar")))
for j in jars:
    try:
        z = zipfile.ZipFile(j)
    except Exception:
        continue
    known.update(n[:-6] for n in z.namelist() if n.endswith(".class"))
open(skip, "w").write("\n".join(sorted(known)) + "\n")
owners = set()
for line in open(refs):
    p = line.split()
    if len(p) < 2 or p[1].startswith("[") or p[1] in known:
        continue
    owners.add(p[1])
print("[stubs] 真正缺的类：%d" % len(owners))
hot = sorted(o for o in owners if any(o.startswith(h + "/") for h in
    "java/nio/file java/nio/channels java/time java/util/stream java/util/function java/util/concurrent java/lang/invoke jdk/internal sun/nio".split()))
warm = sorted(owners)
print("[stubs] 其中热路径（桩了会埋雷，本脚本不造）：%d" % len(hot))
open(os.path.join(os.path.dirname(refs), "hot.txt"), "w").write("\n".join(hot) + "\n")
open(os.path.join(os.path.dirname(refs), "owners.txt"), "w").write("\n".join(warm) + "\n")
PY

# 热路径的类也写进 skip：宁可不生成，也不留一个"看起来编过了、跑起来就 NPE"的假桩
if [ -s "$WORK/hot.txt" ]; then cat "$WORK/hot.txt" >> "$WORK/skip.txt"; fi

echo "[stubs] 生成桩"
"$JAVA_BIN" -cp "$CLS:$ASM_JAR" GenStubs "$WORK/refs.txt" "$OUT_JAR" "$WORK/skip.txt"

HOT_N=$(grep -c . "$WORK/hot.txt" 2>/dev/null || true)
if [ "${HOT_N:-0}" -gt 0 ] && [ "$(head -c1 "$WORK/hot.txt")" != "" ]; then
  echo "[stubs] !! 下面这些类没有桩，AOT 仍会在这里断（需要真实实现）："
  sed 's/^/    /' "$WORK/hot.txt" | head -30
  echo "    ...共 $HOT_N 个"
else
  echo "[stubs] 热路径缺口：0（当前运行时的 rt 已经带 java.time / nio.file / stream / function）"
fi

N_STUB=$(unzip -l "$OUT_JAR" 2>/dev/null | grep -c '\.class$' || true)
echo "[stubs] 产物：${OUT_JAR}（${N_STUB:-?} 个类；AOT classpath 用 fileTree 自动吃）"
if [ "${N_STUB:-0}" -eq 0 ]; then
  echo "[stubs] WARN: 一个桩都没造，AOT 可能报 class not found（见 jrt.txt / refs.txt）"
fi
