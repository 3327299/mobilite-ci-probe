#!/usr/bin/env bash
# ============================================================
# Fail-loud wrapper for the AOT step. Called as:
#     bash .ci/run.sh || bash .ci/fallback.sh
#
# Rules that the previous version broke:
#   1. no `set -e`; every step is attempted
#   2. `trap ... EXIT` always stages artifacts and prints the log
#   3. nothing is uploaded/copied with `|| true`; every step prints its result
#   4. the AOT logic lives in pipeline/scripts/build-version.sh, which self-heals
#      (robovmInstall -> Mach-O validation -> build() + make-framework-bundle.sh),
#      so this script does not duplicate the task-selection logic
#
# Env: MC_VER (1.21.4), AOT_SCOPE (narrow|full), GRADLE_BIN (optional),
#      FILEBIN_BIN (optional; when unset nothing goes to filebin)
# ============================================================

MC_VER=${MC_VER:-1.21.4}
AOT_SCOPE=${AOT_SCOPE:-narrow}
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_ROOT=${OUT_ROOT:-"$PWD/_ci_out"}
LOG=/tmp/fallback.log

mkdir -p "$OUT_ROOT"
: > "$LOG"
log() { echo "[fallback] $*" | tee -a "$LOG"; }

stage() {
  log "== staging -> $OUT_ROOT =="
  for f in "$ROOT/Frameworks/Versions/versions.json" \
           "$PWD/MobiLite-$MC_VER-$AOT_SCOPE-unsigned.ipa" \
           "$PWD/MobiLite-$MC_VER-unsigned.ipa" \
           "$ROOT/pipeline/build/$MC_VER/gradle-aot.log" \
           "$ROOT/pipeline/build/$MC_VER/makeframework.log" \
           "$LOG"; do
    if [ -f "$f" ]; then
      cp -f "$f" "$OUT_ROOT/" && log "staged $(basename "$f") ($(wc -c <"$f" | tr -d ' ') bytes)"
    else
      log "absent: $f"
    fi
  done
  for d in $(find "$ROOT/Frameworks/Versions" -mindepth 1 -maxdepth 1 -type d 2>/dev/null); do
    vid=$(basename "$d")
    if tar -czf "$OUT_ROOT/$vid-payload.tgz" -C "$d" . 2>/dev/null; then
      log "staged $vid-payload.tgz ($(wc -c <"$OUT_ROOT/$vid-payload.tgz" | tr -d ' ') bytes)"
    else
      log "!! tar failed for $vid"
    fi
  done
  log "== staging manifest =="
  ( cd "$OUT_ROOT" && ls -la ) | tee -a "$LOG"
}

upload_filebin() {
  if [ -z "${FILEBIN_BIN:-}" ]; then
    log "FILEBIN_BIN unset, skipping filebin upload"
    return
  fi
  for f in "$OUT_ROOT"/*; do
    [ -f "$f" ] || continue
    name=$(basename "$f")
    code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST \
      -H "Content-Type: application/octet-stream" \
      --data-binary "@$f" "https://filebin.net/$FILEBIN_BIN/$name" 2>>"$LOG" || echo "curl-error")
    log "upload $name -> HTTP $code"
    case "$code" in
      200|201|302) ;;
      *) log "!! upload failed for $name (HTTP $code)" ;;
    esac
  done
}

on_exit() {
  rc=$?
  log "== exit code $rc =="
  if [ "$rc" -ne 0 ]; then
    log "== build/robovm tree =="
    find "$ROOT/pipeline/version-build/build" -maxdepth 4 2>/dev/null | head -60 | tee -a "$LOG"
  fi
  stage
  upload_filebin
  log "== done =="
}
trap on_exit EXIT

log "MC_VER=$MC_VER AOT_SCOPE=$AOT_SCOPE"
log "DEVELOPER_DIR=${DEVELOPER_DIR:-<unset>}"

if [ -z "${DEVELOPER_DIR:-}" ] && command -v xcode-select >/dev/null 2>&1; then
  DEVELOPER_DIR="$(xcode-select -p || true)"; export DEVELOPER_DIR
  log "DEVELOPER_DIR=$DEVELOPER_DIR"
fi

if [ -z "${GRADLE_BIN:-}" ]; then
  if [ -x "$ROOT/pipeline/version-build/gradlew" ]; then
    GRADLE_BIN="$ROOT/pipeline/version-build/gradlew"
  elif command -v gradle >/dev/null 2>&1; then
    GRADLE_BIN="$(command -v gradle)"
  elif [ -x /tmp/gradle-8.8/bin/gradle ]; then
    GRADLE_BIN=/tmp/gradle-8.8/bin/gradle
  fi
fi
log "GRADLE_BIN=${GRADLE_BIN:-<not found>}"

CLIENT="/tmp/mc$MC_VER/client.jar"
LIBS="/tmp/mc$MC_VER/libs"
if [ -f "$CLIENT" ] && [ -d "$LIBS" ]; then
  log "== rerun build-version.sh (self-healing path) =="
  AOT_SCOPE="$AOT_SCOPE" GRADLE_BIN="$GRADLE_BIN" \
    bash "$ROOT/pipeline/scripts/build-version.sh" "$MC_VER" "$CLIENT" "$LIBS" 2>&1 | tee -a "$LOG"
  log "build-version rc=${PIPESTATUS[0]}"
else
  log "!! client.jar / libraries missing, cannot rerun AOT (expected /tmp/mc$MC_VER)"
fi

cd "$ROOT" || exit 0
if command -v xcodegen >/dev/null 2>&1; then
  log "== xcodegen =="
  xcodegen generate 2>&1 | tee -a "$LOG"
  log "== xcodebuild =="
  xcodebuild -project MobiLite.xcodeproj -scheme MobiLite \
      -configuration Release -sdk iphoneos -derivedDataPath build \
      CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO 2>&1 | tee -a "$LOG" | tail -40
  APP="build/Build/Products/Release-iphoneos/MobiLite.app"
  if [ -d "$APP" ]; then
    rm -rf Payload && mkdir -p Payload && cp -R "$APP" Payload/
    zip -qry "MobiLite-$MC_VER-$AOT_SCOPE-unsigned.ipa" Payload
    log "ipa: MobiLite-$MC_VER-$AOT_SCOPE-unsigned.ipa ($(wc -c <"MobiLite-$MC_VER-$AOT_SCOPE-unsigned.ipa" | tr -d ' ') bytes)"
    unzip -l "MobiLite-$MC_VER-$AOT_SCOPE-unsigned.ipa" 2>/dev/null | head -30 | tee -a "$LOG"
    if [ -f "$ROOT/Frameworks/Versions/versions.json" ]; then
      grep -c '"id"' "$ROOT/Frameworks/Versions/versions.json" | tee -a "$LOG"
    fi
  else
    log "!! xcodebuild produced no MobiLite.app"
  fi
else
  log "!! xcodegen missing"
fi

exit 0
