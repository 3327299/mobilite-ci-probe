#!/usr/bin/env bash
# ============================================================
# 把「客户端 + 全部依赖」一起降级到 52。
#
# 为什么必须全降：1.21.4 的 113 个依赖里，78 个类文件版本高于 52
# （datafixerupper/authlib/logging/text2speech 是 61，lwjgl 是 60，jtracy 是 65）。
# 只降 client.jar 的产物在 Java 8 上验证会死 2500+ 个类——那些不是 MC 的问题，
# 是依赖没降。
#
# 用法：
#   ./downgrade-all.sh <client.jar> <libs-dir> <out-dir> [classVersion]
#
# 产物：<out-dir>/client.jar + <out-dir>/libs/*.jar（全部 ≤52）
# ============================================================
set -euo pipefail
CLIENT=${1:?用法: downgrade-all.sh <client.jar> <libs-dir> <out-dir> [classVersion]}
LIBS=${2:?缺 libs 目录}
OUT=${3:?缺输出目录}
CLASS_VER=${4:-52}

JVD_JAR="${JVD_JAR:-$HOME/.tools/jvmdowngrader-all.jar}"
[ -f "$JVD_JAR" ] || { echo "error: 缺 jvmdowngrader-all.jar"; exit 1; }
mkdir -p "$OUT/libs"

echo "== 依赖（逐个降级；分不清是 jar 还是目录，一律走 .tmp.jar）=="
n_dg=0; n_cp=0
for f in "$LIBS"/*.jar; do
  b=$(basename "$f")
  cp "$f" "$OUT/libs/$b"
  # 输出名必须以 .jar 结尾：jvmdg 见不到 .jar 就当目录摊开写，后面 mv 会撞车
  if java -jar "$JVD_JAR" -c "$CLASS_VER" downgrade -t "$OUT/libs/$b" "$OUT/libs/$b.tmp.jar" >/dev/null 2>&1; then
    mv "$OUT/libs/$b.tmp.jar" "$OUT/libs/$b"; n_dg=$((n_dg+1))
  else
    rm -rf "$OUT/libs/$b.tmp.jar"; n_cp=$((n_cp+1))
  fi
done
echo "  降级 $n_dg 个 / 原样 $n_cp 个"

echo "== 客户端（classpath 带上已降级的依赖，否则会报 could not find class）=="
CP_ARGS=()
for j in "$OUT"/libs/*.jar; do CP_ARGS+=(-cp "$j"); done
java -jar "$JVD_JAR" -c "$CLASS_VER" downgrade -t "$CLIENT" "$OUT/client.jar" "${CP_ARGS[@]}"
java -jar "$JVD_JAR" -c "$CLASS_VER" shade -p mobilite -t "$OUT/client.jar" "$OUT/client-shaded.jar"

# jvmdg 的「无前缀」桩类：shade 只改主 jar 里的引用，桩类内部互相引用仍是 xyz/…
# 不补一份无前缀的，运行时撞上 MissingStubError / Utils 这类路径就 NoClassDefFoundError。
API_JAR="${API_JAR:-}"
if [ -n "$API_JAR" ] && [ -f "$API_JAR" ]; then
  java -jar "$JVD_JAR" -c "$CLASS_VER" downgrade -t "$API_JAR" "$OUT/libs/_jvmdg-stubs-unprefixed.jar"
  echo "  已放入无前缀桩包（${CLASS_VER}）"
else
  echo "  warn: 没给 API_JAR，无前缀桩包缺失（少数异常/工具路径可能 NoClassDefFoundError）"
fi

ls -lh "$OUT/client-shaded.jar"
echo "下一步：pipeline/verify/verify.sh 验一遍再进 AOT"
