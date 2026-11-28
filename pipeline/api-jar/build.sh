#!/usr/bin/env bash
# ============================================================
# 生成「Java api 桩包」：把目标 JDK 的标准库表面降级到能喂给 MobiVM 的类文件版本。
#
# 已在 Linux 上用 JvmDowngrader 2.0.1 实测通过（JDK 11 → 1.2MB jar，类文件全 52）。
#
#   java -jar jvmdowngrader-all.jar -c 52 debug downgradeApi <输出.jar>
#
# -c 是「目标类文件版本」：52 = Java 8。MobiVM 只吃 ≤52。
# 要拿到 Java 21 的 API 表面，必须用 JDK 21 跑这条命令（它降级的是「当前 JDK」的 api）。
# ============================================================
set -euo pipefail

CLASS_VER="${CLASS_VER:-52}"                       # MobiVM 上限：52
JDK_IN="${JDK_IN:-$HOME/.jdks/jdk-21}"             # 必须 >= 你要的 API 版本
JVD_JAR="${JVD_JAR:-$HOME/.tools/jvmdowngrader-all.jar}"
OUT="${OUT:-$(cd "$(dirname "$0")/../.." && pwd)/pipeline/out/api-java21-down52.jar}"

mkdir -p "$(dirname "$OUT")"

if [ ! -f "$JVD_JAR" ]; then
  echo "error: 找不到 jvmdowngrader-all.jar：$JVD_JAR"
  echo "       Maven: xyz.wagyourtail.jvmdowngrader:jvmdowngrader:2.0.1:all"
  echo "       或 https://github.com/unimined/JvmDowngrader/releases"
  exit 1
fi

# 用目标 JDK 跑，否则拿到的还是旧 JDK 的 API
JAVA_BIN="$JDK_IN/bin/java"
[ -x "$JAVA_BIN" ] || JAVA_BIN="$(command -v java)"

echo "== 生成 api 桩包（类文件版本 ${CLASS_VER}，JDK=${JDK_IN}）=="
"$JAVA_BIN" -jar "$JVD_JAR" -c "$CLASS_VER" debug downgradeApi "$OUT"

ls -lh "$OUT"
echo "下一步：把它当 -cp 喂给 downgrade.sh（脚本里 API_JAR 默认就读这里）"
