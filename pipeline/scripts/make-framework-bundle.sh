#!/usr/bin/env bash
# ============================================================
# Assemble a valid game framework without touching Xcode tools.
#
# Why: FrameworkTarget.doInstall() runs generateDsym -> dsymutil, strip -x and
# stripBitcode -> bitcode_strip. On current Xcode the bitcode_strip helper no
# longer exists, so install() throws *after* the framework directory exists,
# leaving a shell with no executable. That shell then poisons the host app build.
#
# This script takes the freshly linked Mach-O (from AppCompiler.build(), i.e.
# <tmpDir>/<executableName>) and lays out:
#
#   GameRuntime.xcframework/
#     Info.plist
#     ios-arm64/GameRuntime.framework/
#       GameRuntime              <- the linked binary, validated
#       Info.plist
#       Headers/*.h              <- optional
#       Modules/module.modulemap <- optional
#
# Usage:
#   ./make-framework-bundle.sh <binary> <out-version-dir> <info.plist> [headers-dir] [modulemap]
# ============================================================
set -euo pipefail

BIN=${1:?usage: make-framework-bundle.sh <binary> <out-version-dir> <info.plist> [headers-dir] [modulemap]}
OUT=${2:?缺输出目录（Frameworks/Versions/<id>）}
PLIST=${3:?缺 framework 的 Info.plist}
HEADERS=${4:-}
MODULEMAP=${5:-}
NAME=${IMAGE_NAME:-GameRuntime}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK="$ROOT/pipeline/scripts/macho_check.py"

if [ ! -f "$BIN" ]; then
  echo "error: binary not found: $BIN" >&2
  exit 3
fi

# The bundle rebuild deletes the whole xcframework, and the caller may pass a
# binary that lives inside it. Stage a copy first so the source cannot vanish.
TMPBIN=$(mktemp "${TMPDIR:-/tmp}/gameruntime.XXXXXX")
trap 'rm -f "$TMPBIN"' EXIT
cp "$BIN" "$TMPBIN"
chmod +x "$TMPBIN"

if ! python3 "$CHECK" --verbose "$TMPBIN"; then
  echo "error: $BIN is not a usable arm64 Mach-O; refusing to build a bundle around it" >&2
  exit 3
fi

XC="$OUT/$NAME.xcframework"
FW="$XC/ios-arm64/$NAME.framework"

rm -rf "$XC"
mkdir -p "$FW/Headers" "$FW/Modules"

cp "$TMPBIN" "$FW/$NAME"
chmod +x "$FW/$NAME"
cp "$PLIST" "$FW/Info.plist"

if [ -n "$HEADERS" ] && [ -d "$HEADERS" ]; then
  cp "$HEADERS"/*.h "$FW/Headers/" 2>/dev/null || true
fi
if [ -n "$MODULEMAP" ] && [ -f "$MODULEMAP" ]; then
  cp "$MODULEMAP" "$FW/Modules/module.modulemap"
fi

cat > "$XC/Info.plist" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>AvailableLibraries</key>
    <array>
        <dict>
            <key>LibraryIdentifier</key>
            <string>ios-arm64</string>
            <key>LibraryPath</key>
            <string>$NAME.framework</string>
            <key>SupportedArchitectures</key>
            <array>
                <string>arm64</string>
            </array>
            <key>SupportedPlatform</key>
            <string>ios</string>
        </dict>
    </array>
    <key>CFBundlePackageType</key>
    <string>XFWK</string>
    <key>XCFrameworkFormatVersion</key>
    <string>1.0</string>
</dict>
</plist>
PLISTEOF

# final gate: the exact path the launcher and make-registry.py look for
FINAL="$FW/$NAME"
python3 "$CHECK" --verbose "$FINAL" || { echo "error: bundle binary failed validation" >&2; exit 4; }

echo "bundle ok:"
python3 - "$XC" <<'PYEOF'
import os, sys
root = sys.argv[1]
for dp, _, fs in os.walk(root):
    for f in sorted(fs):
        p = os.path.join(dp, f)
        print("  %s (%d bytes)" % (os.path.relpath(p, root), os.path.getsize(p)))
PYEOF
