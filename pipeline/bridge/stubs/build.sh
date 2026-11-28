#!/usr/bin/env bash
# 把 bridge/stubs/src 下的 java.* 补丁类编成 jar（类文件目标 52），随 aot-input 一起进 MobiVM。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
JAVAC="${JAVAC:-javac}"
JAR_TOOL="${JAR_TOOL:-jar}"
OUT="$HERE/stubs.jar"

TMP=$(mktemp -d)
find "$HERE/src" -name '*.java' > "$TMP/list.txt"
"$JAVAC" --release 8 -nowarn -d "$TMP/out" @"$TMP/list.txt"
"$JAR_TOOL" cf "$OUT" -C "$TMP/out" .
rm -rf "$TMP"
echo "stubs.jar → $OUT"
