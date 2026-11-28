#!/usr/bin/env bash
# ============================================================
# 把 MC 客户端 jar 降级到 MobiVM 能吃的类文件版本，并把 jvmdg 运行时 shade 进去。
#
# 用法：
#   ./downgrade.sh <mc-client.jar> <libs-dir> <out.jar> [classVersion]
#
# 真实 CLI（JvmDowngrader 2.0.1，本环境已实测）：
#   java -jar all.jar -c 52 downgrade -t in.jar mid.jar -cp a.jar -cp b.jar
#   java -jar all.jar -c 52 shade     -p mobilite -t mid.jar out.jar
#
# 关于「降到多少」——这点必须说清楚：
#   · Minecraft 1.21.x 的字节码是 65（Java 21）
#   · MobiVM 的编译器只接受 ≤52（Java 8）的类文件
#   · 所以流水线的终点永远是 52；「Java 21」指的是**API 表面**（java.time / stream /
#     nio.file …），靠 api 桩包 + backport 补，而不是把类文件停在 65。
#   停在 65 的产物 MobiVM 直接编不了，等于白跑一遍。
# ============================================================
set -euo pipefail

IN_JAR=${1:?用法: downgrade.sh <mc-client.jar> <libs-dir> <out.jar> [classVersion]}
LIBS_DIR=${2:?缺少 libraries 目录}
OUT_JAR=${3:?缺少输出路径}
CLASS_VER=${4:-52}

HERE="$(cd "$(dirname "$0")" && pwd)"
JVD_JAR="${JVD_JAR:-$HOME/.tools/jvmdowngrader-all.jar}"
API_JAR="${API_JAR:-$HERE/../out/api-java21-down52.jar}"
MID_JAR="${MID_JAR:-${OUT_JAR%.jar}-pre.jar}"
SHADE_PREFIX="${SHADE_PREFIX:-mobilite}"

[ -f "$JVD_JAR" ] || { echo "error: 缺 jvmdowngrader-all.jar ($JVD_JAR)"; exit 1; }
[ -f "$API_JAR" ] || { echo "error: 缺 api 桩包 ($API_JAR)，先跑 pipeline/api-jar/build.sh"; exit 1; }

# libraries 目录里所有 jar 都要上 classpath，否则解析不到父类/接口会漏改
CP_ARGS=(-cp "$API_JAR")
while IFS= read -r j; do CP_ARGS+=(-cp "$j"); done < <(find "$LIBS_DIR" -name '*.jar' -type f)

echo "== 降级 → 类文件版本 $CLASS_VER =="
echo "  in : $IN_JAR"
echo "  cp : $((${#CP_ARGS[@]} / 2)) 个 jar"
"$(command -v java)" -jar "$JVD_JAR" -c "$CLASS_VER" downgrade -t "$IN_JAR" "$MID_JAR" "${CP_ARGS[@]}"

echo "== shade jvmdg 运行时（前缀 ${SHADE_PREFIX}）=="
java -jar "$JVD_JAR" -c "$CLASS_VER" shade -p "$SHADE_PREFIX" -t "$MID_JAR" "$OUT_JAR"

ls -lh "$OUT_JAR"
echo
echo "提示：降级过程会打印「缺符号」警告，那份清单就是后续要补桩/换 backport 的工作量。"
echo "      留着输出别丢。"
