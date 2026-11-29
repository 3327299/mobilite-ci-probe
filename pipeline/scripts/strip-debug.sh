#!/usr/bin/env bash
# ============================================================
# 去掉 AOT 输入里的局部变量表。
#
# 为什么必须做：
#   RoboVM（Soot 读取器）解析 JvmDowngrader 重写过的字节码时会抛
#     Found LocalVariables do not refer to a variable with the same name
#   因为降级后局部变量槽位变了、表里的名字还是旧的。局部变量表只用于调试，
#   去掉不影响执行；行号表保留，游戏侧堆栈仍可读。
#
# 用法：ASM_JAR=<asm.jar> strip-debug.sh <jar-or-dir> [...]
# ============================================================
set -euo pipefail

[ -n "${ASM_JAR:-}" ] || { echo "error: 需要 ASM_JAR"; exit 1; }
[ -f "$ASM_JAR" ] || { echo "error: ASM_JAR 不存在：$ASM_JAR"; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
TOOLS="$HERE/../tools"
CLS="$TOOLS/strip-debug-classes"
JAVAC=${JAVAC:-javac}
JAVA=${JAVA:-java}

if [ ! -f "$CLS/StripDebug.class" ]; then
  mkdir -p "$CLS"
  "$JAVAC" -nowarn -cp "$ASM_JAR" -d "$CLS" "$TOOLS/StripDebug.java"
fi

process() {
  local j="$1"
  local tmp="$j.stripped.tmp"
  "$JAVA" -cp "$CLS:$ASM_JAR" StripDebug "$j" "$tmp"
  mv "$tmp" "$j"
}

for arg in "$@"; do
  if [ -d "$arg" ]; then
    while IFS= read -r j; do
      echo "[strip-debug] $j"
      process "$j"
    done < <(find "$arg" -maxdepth 4 -type f -name '*.jar')
  else
    echo "[strip-debug] $arg"
    process "$arg"
  fi
done
