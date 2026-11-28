#!/usr/bin/env bash
# 探针构建（Mac 上跑）
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

echo "==== 1/3 编 AOT 产物（探针 A）===="
if [ "${SKIP_AOT:-0}" != "1" ]; then
  mkdir -p Frameworks
  ( cd aot && { [ -x ./gradlew ] && ./gradlew createIPA -PoutDir="$HERE/Frameworks" || gradle createIPA -PoutDir="$HERE/Frameworks"; } )
  # gradle 产物名不固定，这里自动找并改名，省得你手动改
  found=$(find "$HERE" -maxdepth 4 \( -name 'ProbeRuntime*.dylib' -o -name 'ProbeRuntime' \) | head -1)
  if [ -n "$found" ] && [ "$found" != "$HERE/Frameworks/ProbeRuntime.dylib" ]; then
    cp "$found" "$HERE/Frameworks/ProbeRuntime.dylib"
    echo "已把 $found 复制成 Frameworks/ProbeRuntime.dylib"
  fi
  ls -lh Frameworks/ 2>/dev/null || echo "warn: Frameworks/ 还是空的，探针 A 会报「包里没有」"
else
  echo "跳过 AOT（SKIP_AOT=1），只验探针 B"
fi

echo "==== 2/3 生成 Xcode 工程 ===="
command -v xcodegen >/dev/null || { echo "缺 xcodegen：brew install xcodegen"; exit 1; }
command -v xcodebuild >/dev/null || { echo "缺 xcodebuild：装 Xcode 并 xcode-select --install"; exit 1; }
xcodegen generate

echo "==== 3/3 构建 ===="
xcodebuild -project MobiProbe.xcodeproj -scheme MobiProbe -sdk iphoneos \
  -configuration Debug -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
echo "产物：build/Build/Products/Debug-iphoneos/MobiProbe.app"
echo
echo "装到设备后：点两个按钮，然后把 文件 App 里 App 目录下的 probe-result.txt 发出来。"
echo "实时控制台日志：xcrun devicectl device process launch --console --device <UDID> com.mobilite.probe"
echo "用你惯用的方式自签（AltStore / Sideloadly / 自签脚本）"
