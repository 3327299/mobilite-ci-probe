#!/usr/bin/env bash
# ============================================================
# 把「编译期桩」整体搬进 com/mobilite/shim/ 命名空间，并把 AOT 输入里的引用同步重映射。
#
# 为什么必须这么做（实测证据，不是猜）：
#   robovm 3.0.1 的 Java9RuntimePath 把 jrt:/modules 下**所有模块**塞进 Soot 的
#   bootclasspath，而 classpath 排在 bootclasspath 之后。于是 jdk.jfr.Event / java.awt.*
#   这些 JDK 自带类永远由 JDK 提供，我们的桩既抢不过它，又会撞
#     Attempting to add method void <init>() to class jdk.jfr.Event,
#     but the class already has a method with that signature.
#   把桩改名后：Soot 只在 classpath 里看到 com/mobilite/shim/...，桌面 JDK 的实现
#   （以及它那一堆 native）就永远不会被当成可达代码链进 iOS 二进制。
#
# 用法：relocate-stubs.sh <aot-input 目录>
#   ASM_CP   : asm / asm-tree / asm-commons 三个 jar 的 classpath
# ============================================================
set -euo pipefail

AOT_IN=${1:?用法: relocate-stubs.sh <aot-input 目录>}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="${WORK:-$ROOT/pipeline/build/stubs}"
SHIM_PREFIX="com/mobilite/shim"

STUB="$AOT_IN/jdk-stubs.jar"
AI="$AOT_IN/aot-input.jar"

[ -f "$STUB" ] || { echo "[relocate] 没有 $STUB，跳过"; exit 0; }
[ -f "$AI" ] || { echo "[relocate] 没有 $AI，跳过"; exit 0; }

JH="${JAVA_HOME:-}"
JAVA_BIN="${JAVA_BIN:-${JH:+$JH/bin/java}}"
JAVAC_BIN="${JAVAC_BIN:-${JH:+$JH/bin/javac}}"
[ -x "$JAVA_BIN" ] || JAVA_BIN="$(command -v java || true)"
[ -x "$JAVAC_BIN" ] || JAVAC_BIN="$(command -v javac || true)"
if [ ! -x "$JAVA_BIN" ] || [ ! -x "$JAVAC_BIN" ]; then
  echo "[relocate] 找不到 java/javac（JAVA_HOME=${JH:-<unset>}），跳过"
  exit 0
fi
ASM_CP="${ASM_CP:-}"
[ -z "$ASM_CP" ] && { echo "[relocate] 缺 ASM_CP（asm/asm-tree/asm-commons），跳过"; exit 0; }

mkdir -p "$WORK/relocate-tools" "$WORK"
"$JAVAC_BIN" -proc:none -cp "$ASM_CP" -d "$WORK/relocate-tools" "$ROOT/pipeline/tools/Relocate.java"

# ---------- 1) 生成映射表：桩 jar 里每个类 X -> com/mobilite/shim/X ----------
MAP="$WORK/relocate-map.txt"
python3 - "$STUB" "$SHIM_PREFIX" "$MAP" <<'PY'
import sys, zipfile, os
stub, prefix, out = sys.argv[1:4]
z = zipfile.ZipFile(stub)
names = [n[:-6] for n in z.namelist() if n.endswith(".class")]
lines = ["# 桩 -> shim 命名空间（由 relocate-stubs.sh 自动生成）"]
for n in names:
    lines.append("%s %s/%s" % (n, prefix, n))
open(out, "w").write("\n".join(lines) + "\n")
print("[relocate] 映射表：%d 个类" % len(names))
PY

if [ "$(grep -vc '^#' "$MAP" 2>/dev/null || echo 0)" -eq 0 ]; then
  echo "[relocate] 桩 jar 是空的，什么都不用搬"
  exit 0
fi

# ---------- 2) 搬桩自身：内部名 + entry 名一起改 ----------
cp "$STUB" "$STUB.orig"
"$JAVA_BIN" -cp "$WORK/relocate-tools:$ASM_CP" Relocate "$STUB.orig" "$STUB.new" "$MAP" --rename-entries
mv "$STUB.new" "$STUB"
rm -f "$STUB.orig"

# ---------- 3) 重映射 AOT 输入里的所有引用（不搬 entry，MC 类名必须原样） ----------
"$JAVA_BIN" -cp "$WORK/relocate-tools:$ASM_CP" Relocate "$AI" "$AI.remap" "$MAP"
mv "$AI.remap" "$AI"

# ---------- 4) 校验：桩里不该再有原名的类；AOT 输入不该再有对这些原名的新引用 ----------
python3 - "$STUB" "$AI" "$MAP" <<'PY'
import sys, zipfile, re, collections
stub, ai, mapf = sys.argv[1:4]
old = [l.split()[0] for l in open(mapf) if l.strip() and not l.startswith("#")]
zs = zipfile.ZipFile(stub)
entries = set(n[:-6] for n in zs.namelist() if n.endswith(".class"))
left = sorted(set(old) & entries)
print("[relocate] 桩 jar：%d 个类，仍在原名空间的：%d" % (len(entries), len(left)))
if left:
    print("[relocate]   !! 没搬干净的：" + ", ".join(left[:8]))

za = zipfile.ZipFile(ai)
# 只看两种"真残留"形态：类型描述符 L<name>; 与字符串字面 "<name>"。
# 不能直接用裸子串匹配：com/mobilite/shim/jdk/jfr/Event 里也含 jdk/jfr/Event。
left_desc = left_str = 0
bad = []
for n in za.namelist():
    if not n.endswith(".class"):
        continue
    d = za.read(n)
    for o in old:
        c1 = d.count(b"L" + o.encode() + b";")
        c2 = d.count(b'"' + o.encode() + b'"')
        if c1 or c2:
            left_desc += c1
            left_str += c2
            if len(bad) < 5:
                bad.append("%s(%d/%d)" % (o, c1, c2))
print("[relocate] aot-input 残留：类型描述符 %d 处 / 字符串字面 %d 处（都应为 0）"
      % (left_desc, left_str))
if bad:
    print("[relocate]   !! 残留样例：" + ", ".join(bad))
PY

echo "[relocate] 完成：桩已搬进 $SHIM_PREFIX，AOT 输入引用已同步"
