#!/usr/bin/env bash
# ============================================================
# 把一个已经编好的版本文档化进包：拷到 Frameworks/Versions/<id>/ + 刷新清单
#
# 用法：
#   ./import-binary.sh 1.21.4 /path/to/GameRuntime.xcframework
#   ./import-binary.sh 1.21.4 /path/to/GameRuntime.dylib 21
#
# 注意：这一步只是「放进包源」，真正装到手机上还得重新打包 IPA 并签名。
#       iOS 不允许把外部文件丢进已安装的 App 再 dlopen —— 签名对不上。
# ============================================================
set -euo pipefail

ID=${1:?用法: import-binary.sh <versionID> <binary 或 .xcframework> [javaMajor]}
SRC=${2:?缺二进制路径}
JAVA_MAJOR=${3:-21}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DEST="$ROOT/Frameworks/Versions/$ID"

[ -e "$SRC" ] || { echo "error: 找不到 $SRC"; exit 1; }

mkdir -p "$DEST"
case "$SRC" in
  *.xcframework)
    rm -rf "$DEST/GameRuntime.xcframework"
    cp -R "$SRC" "$DEST/GameRuntime.xcframework" ;;
  *.framework)
    rm -rf "$DEST/GameRuntime.framework"
    cp -R "$SRC" "$DEST/GameRuntime.framework" ;;
  *.dylib)
    cp "$SRC" "$DEST/GameRuntime.dylib" ;;
  *)
    echo "error: 只认 .xcframework / .framework / .dylib"; exit 1 ;;
esac

echo "== 架构检查（真机只吃 arm64）=="
if command -v lipo >/dev/null 2>&1; then
  for f in "$DEST"/GameRuntime.dylib "$DEST"/GameRuntime.framework/GameRuntime \
           "$DEST"/GameRuntime.xcframework/ios-arm64/GameRuntime.framework/GameRuntime; do
    [ -f "$f" ] && echo "  $f: $(lipo -archs "$f" 2>/dev/null || echo '?')"
  done
else
  echo "  （没有 lipo，跳过；在 macOS 上跑才检查得了）"
fi

echo "== 入口符号检查 =="
for f in "$DEST"/GameRuntime.dylib "$DEST"/GameRuntime.xcframework/ios-arm64/GameRuntime.framework/GameRuntime; do
  [ -f "$f" ] || continue
  if strings "$f" 2>/dev/null | grep -q -F rvmInstantiateFramework; then
    echo "  OK: 找到 rvmInstantiateFramework（是 MobiVM framework 产物）"
  else
    echo "  warn: 没找到 rvmInstantiateFramework —— 不是 framework 产物，壳会拒绝加载"
  fi
done

echo "== 刷新 versions.json =="
python3 "$ROOT/pipeline/scripts/make-registry.py" "$ROOT/Frameworks/Versions"

echo "== 下一步 =="
echo "  cd \"$ROOT\" && xcodegen generate && xcodebuild -project MobiLite.xcodeproj -scheme MobiLite \\"
echo "      -configuration Release -sdk iphoneos -derivedDataPath build CODE_SIGNING_ALLOWED=NO"
