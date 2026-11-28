#!/usr/bin/env bash
# ============================================================
# AOT 之前的字节码闸门：拿真 JRE 8 的 verifier 把每个类加载一遍。
#
# 已实测（1.21.4 全栈）：8956 类 → ok=8956 fail=0。
#
# 需要：
#   · JRE8（含 rt.jar）—— 校验器是「Java 8 到底认不认这套字节码」的唯一标准
#   · JDK 11+ 的 javac（用来编 V.java，--release 8）
#
# 用法：
#   ./verify.sh <downgraded-dir>       # 里面要有 client-shaded.jar 与 libs/
# ============================================================
set -euo pipefail
DIR=${1:?用法: verify.sh <downgraded-dir>}
JRE8_HOME="${JRE8_HOME:-${JRE8_HOME:-/usr/lib/jvm/jre8}}"
JAVAC="${JAVAC:-$(command -v javac)}"
HERE="$(cd "$(dirname "$0")" && pwd)"
MAIN_JAR=${MAIN_JAR:-$DIR/client-shaded.jar}

[ -x "$JRE8_HOME/bin/java" ] || { echo "error: 需要 JRE8：JRE8_HOME=$JRE8_HOME"; exit 1; }
[ -f "$MAIN_JAR" ] || { echo "error: 找不到 $MAIN_JAR"; exit 1; }

TMP=$(mktemp -d)
"$JAVAC" --release 8 -d "$TMP" "$HERE/V.java" 2>/dev/null

CP="$MAIN_JAR:$TMP"
for j in "$DIR"/libs/*.jar; do CP="$CP:$j"; done

echo "== 校验 ${MAIN_JAR}（JRE 8, -Xverify:all）=="
"$JRE8_HOME/bin/java" -Xverify:all -Xmx2g -cp "$CP" V "$MAIN_JAR"
