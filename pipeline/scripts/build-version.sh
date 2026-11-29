#!/usr/bin/env bash
# ============================================================
# 单个版本的完整流水线：降级 → 组装 AOT 输入 → MobiVM AOT → 校验 → 落包 → 清单
#
# 用法：
#   AOT_SCOPE=narrow ./build-version.sh 1.21.4 <client.jar> <libs-dir>
#   AOT_SCOPE=full   ./build-version.sh 1.21.4 <client.jar> <libs-dir>
#
# 关于任务名（2.3.26 解包核对）：
#   createIPA / robovmArchive -> ArchiveTask -> Target.archive()
#     AbstractTarget.archive() 直接抛 "Archiving is not supported for this target"，
#     FrameworkTarget 没覆写 -> framework/xcframework 目标永远失败。
#   robovmInstall -> InstallTask -> AppCompiler.install() -> FrameworkTarget.doInstall()
#     这是唯一会落 xcframework 的任务。
#
# 但 doInstall 里还有三步 Xcode 工具：generateDsym(dsymutil)、strip -x、
#   stripBitcode(bitcode_strip)。bitcode_strip 在当前 Xcode 已不存在，
#   install() 会在 framework 目录已建好之后抛错，留下一个没有可执行文件的空壳。
# 所以本脚本在 install 之后必须校验二进制（macho_check.py）；校验不过就：
#   1) 删掉残缺产物（否则 make-registry 不登记、宿主 App 编译会被它带崩）
#   2) 改走 AppCompiler.build() 直接拿链接好的 Mach-O
#   3) 用 make-framework-bundle.sh 按 xcframework 目录结构自己拼，绕开全部 Xcode 后处理
#
# Gradle：优先 ./gradlew，其次 PATH 里的 gradle，再次 $GRADLE_BIN / /tmp/gradle-8.8/bin/gradle。
# ============================================================
set -euo pipefail

ID=${1:?用法: build-version.sh <versionID> <client.jar> <libs-dir> [version.json]}
MC_JAR=${2:?缺 client jar}
LIBS=${3:?缺 libraries 目录}
# 可选第 4 个参数：官方 version.json。assets 下载只认沙盒里的
# versions/<id>/version.json，包内这份是它唯一的来源。
VJSON=${4:-}

CLASS_VER=${CLASS_VER:-52}
AOT_SCOPE=${AOT_SCOPE:-narrow}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$ROOT/pipeline/build/$ID"
OUT_DIR="$ROOT/Frameworks/Versions/$ID"
AOT_INPUT_DIR="$WORK/aot-input"
VB="$ROOT/pipeline/version-build"
mkdir -p "$WORK" "$OUT_DIR" "$AOT_INPUT_DIR"

if [ -n "$VJSON" ]; then
  if [ -f "$VJSON" ]; then
    cp "$VJSON" "$OUT_DIR/version.json"
    echo "[build-version] version.json -> $OUT_DIR/version.json"
  else
    echo "[build-version] WARN: 传入的 version.json 不存在：$VJSON"
  fi
elif [ ! -f "$OUT_DIR/version.json" ]; then
  echo "[build-version] WARN: $OUT_DIR 缺 version.json，App 内「下载资源」会失败"
fi

stage() {
  mkdir -p "$WORK" 2>/dev/null || true
  echo "[$(date -u +%H:%M:%SZ)] $*" >> "${WORK:-/tmp}/stage.log" 2>/dev/null || true
  log "$*"
}

log() { echo "[build-version] $*"; }
die() { echo "[build-version] ERROR: $*" >&2; exit "${2:-4}"; }

# ---------- Xcode ----------
if [ -z "${DEVELOPER_DIR:-}" ] && command -v xcode-select >/dev/null 2>&1; then
  DEVELOPER_DIR="$(xcode-select -p || true)"; export DEVELOPER_DIR
fi
log "DEVELOPER_DIR=${DEVELOPER_DIR:-<unset>}"

# ---------- Gradle ----------
resolve_gradle() {
  if [ -n "${GRADLE_BIN:-}" ] && [ -x "$GRADLE_BIN" ]; then echo "$GRADLE_BIN"; return; fi
  if [ -x "$VB/gradlew" ]; then echo "$VB/gradlew"; return; fi
  if command -v gradle >/dev/null 2>&1; then command -v gradle; return; fi
  if [ -x /tmp/gradle-8.8/bin/gradle ]; then echo /tmp/gradle-8.8/bin/gradle; return; fi
  echo ""
}
GRADLE=$(resolve_gradle)
[ -z "$GRADLE" ] && die "找不到 gradle（./gradlew、PATH、/tmp/gradle-8.8/bin/gradle 都没有）" 2
log "gradle = $GRADLE"

# ---------- 1/5 降级 ----------
stage "==== 1/5 全量降级（客户端 + 依赖 → ${CLASS_VER}）===="
"$ROOT/pipeline/scripts/downgrade-all.sh" "$MC_JAR" "$LIBS" "$WORK/dg" "$CLASS_VER"
cp "$WORK/dg/client-shaded.jar" "$WORK/mc-downgraded.jar"

# ---------- 2/5 组装 AOT 输入 ----------
stage "==== 2/5 组装 AOT 输入（剔掉 LWJGL 的 GLFW 桩，并进我们的桥）===="
"$ROOT/pipeline/scripts/assemble-aot-input.sh" "$WORK/mc-downgraded.jar" "$WORK/dg/libs" "$AOT_INPUT_DIR"

# ---------- 2b/5 编译期桩（AWT / Swing / JMX / JFR 这类冷路径）----------
# 不做这步，AOT 会在 java/awt/Color 这种地方直接终止；做了也只是把断点往后挪一格，
# 热路径（java.nio.file / java.time / stream）脚本会点名，那批得靠真实实现。
if [ "${AOT_STUBS:-1}" = "1" ]; then
  stage "==== 2b/5 生成编译期桩 jar ===="
  set +e
  "$ROOT/pipeline/scripts/make-stub-jar.sh" "$WORK/mc-downgraded.jar" "$WORK/dg/libs" "$AOT_INPUT_DIR" 2>&1 | tee "$WORK/stubs.log"
  STUB_RC=${PIPESTATUS[0]}
  set -e
  log "stubs 退出码 = ${STUB_RC}（非 0 不影响后面，日志里能看到缺什么）"
fi

# ---------- 2d/5 桩改名 + 引用重映射 ----------
# jrt 全模块都在 Soot 的 bootclasspath 上，桩抢不过 JDK 自带类，只能改名:
#   java/awt/Color -> com/mobilite/shim/java/awt/Color
# 并把 AOT 输入里所有引用同步改过去（否则 Soot 仍会去解析 JDK 的桌面实现）。
if [ -f "$AOT_INPUT_DIR/jdk-stubs.jar" ] && [ -f "$AOT_INPUT_DIR/aot-input.jar" ]; then
  stage "==== 2d/5 桩搬到 shim 命名空间 + 引用重映射 ===="
  set +e
  ASM_CP="${ASM_CP:-${ASM_JAR:-}}" "$ROOT/pipeline/scripts/relocate-stubs.sh" "$AOT_INPUT_DIR" 2>&1 | tee "$WORK/relocate.log"
  RL_RC=${PIPESTATUS[0]}
  set -e
  [ "$RL_RC" -eq 0 ] || die "桩重映射失败 rc=${RL_RC}（不修就会退回 jdk.jfr.Event 冲突），详见 $WORK/relocate.log" 6
else
  stage "==== 2d/5 跳过（缺 jdk-stubs.jar 或 aot-input.jar）===="
fi

# ---------- 2c/5 去掉局部变量表 ----------
# RoboVM 的 Soot 读取器遇到 JvmDowngrader 改写后不一致的 LocalVariableTable 会直接中止：
#   Found LocalVariables do not refer to a variable with the same name
# 局部变量表只影响调试，去掉后执行不受影响；行号表保留，游戏日志仍能带行号。
if [ "${STRIP_DEBUG:-1}" = "1" ] && [ -n "${ASM_JAR:-}" ]; then
  stage "==== 2c/5 去掉局部变量表（AOT 输入）===="
  set +e
  "$ROOT/pipeline/scripts/strip-debug.sh" "$AOT_INPUT_DIR" 2>&1 | tee "$WORK/strip-debug.log"
  SD_RC=${PIPESTATUS[0]}
  set -e
  log "strip-debug 退出码 = ${SD_RC}"
  [ "$SD_RC" -eq 0 ] || log "  WARN: strip-debug 失败，AOT 可能再次撞 LocalVariableTable"
else
  stage "==== 2c/5 跳过去掉局部变量表（STRIP_DEBUG=${STRIP_DEBUG:-1} ASM_JAR=${ASM_JAR:-<unset>}）===="
fi

# ---------- 3/5 AOT ----------
stage "==== 3/5 MobiVM AOT（scope=${AOT_SCOPE}）===="
CONFIG="$VB/robovm.xml"
if [ "$AOT_SCOPE" = "narrow" ]; then
  CONFIG="$VB/robovm.narrow.xml"
  "$ROOT/pipeline/scripts/make-narrow-config.sh" "$VB/robovm.xml" "$CONFIG"
fi

TARGET_TYPE=$(python3 - "$CONFIG" <<'PY'
import re, sys
text = re.sub(r'<!--.*?-->', '', open(sys.argv[1], encoding="utf-8").read(), flags=re.S)
m = re.search(r'<target>\s*([A-Za-z0-9_-]+)\s*</target>', text)
print(m.group(1) if m else "ios")
PY
)
log "target = $TARGET_TYPE"

PICK=${GRADLE_TASK:-}
if [ -z "$PICK" ]; then
  case "$TARGET_TYPE" in
    framework|xcframework) PICK=robovmInstall ;;
    *) PICK=createIPA ;;
  esac
fi
log "用任务：$PICK"

GRADLE_LOG="$WORK/gradle-aot.log"
# robovm-gradle-plugin 3.0.1 的类里有 class 53（Java 9+），用 Java 8 跑会抛
#   org/robovm/compiler/log/Logger has been compiled by a more recent version ...
# 所以这里显式把 JAVA_HOME 钉到 JDK21，并用官方支持的 org.gradle.java.home 双保险。
if [ -n "${JDK21_HOME:-}" ] && [ -x "$JDK21_HOME/bin/java" ]; then
  export JAVA_HOME="$JDK21_HOME"
  export PATH="$JDK21_HOME/bin:$PATH"
  log "gradle JVM 钉到 JDK21：$JAVA_HOME"
else
  log "WARN: 没有 JDK21_HOME，沿用当前 JAVA_HOME=${JAVA_HOME:-<unset>}"
fi
stage "gradle java -version: $("${JAVA_HOME:-/usr/bin}/bin/java" -version 2>&1 | head -1)"
set +e
( cd "$VB" && "$GRADLE" -p "$VB" "$PICK" --no-daemon --stacktrace \
    -PversionID="$ID" -PaotInput="$AOT_INPUT_DIR" -PoutDir="$OUT_DIR" -ProbovmConfig="$CONFIG" \
    -ProbovmVersion="${ROBOVM_VERSION:-3.0.1}" -Dorg.gradle.java.home="${JAVA_HOME:-}" ) 2>&1 | tee "$GRADLE_LOG"
GRADLE_RC=${PIPESTATUS[0]}
set -e
if [ "$GRADLE_RC" != 0 ]; then
  # 只留根因：完整堆栈有几百行，tail 取不到 "What went wrong" 那一段
  echo "[build-version] gradle 失败 rc=${GRADLE_RC}，根因摘要："
  sed -n '/What went wrong/,+14p' "$GRADLE_LOG" 2>/dev/null | head -24 || true
  grep -m2 -E "has been compiled by a more recent version|Unsupported class file|error: |Exception in thread" \
       "$GRADLE_LOG" 2>/dev/null | head -8 || true
fi
log "gradle 退出码 = ${GRADLE_RC}（install 的后处理失败也会非 0，继续往下自查产物）"

# ---------- 4/5 校验 + 必要时补全或重建 ----------
# verify_framework.py 返回三态：
#   0 = 完整（二进制 + 两层 Info.plist 都在）
#   2 = 二进制有效但 bundle 残缺 —— installFramework() 是先拷二进制、最后写 Info.plist，
#       bitcode_strip 缺失时正好死在两者之间，这种情况不必重编，重新组包即可
#   1 = 二进制不可用，需要重新 build()
PRODUCT=$(find "$VB/build" -maxdepth 6 \( -name 'GameRuntime.xcframework' -o -name 'GameRuntime.framework' \) 2>/dev/null | head -1 || true)
log "install 产物：${PRODUCT:-<none>}"

VERIFY="$ROOT/pipeline/scripts/verify_framework.py"
if [ -n "$PRODUCT" ]; then
  rm -rf "$OUT_DIR/GameRuntime.xcframework" "$OUT_DIR/GameRuntime.framework"
  cp -R "$PRODUCT" "$OUT_DIR/"
  log "已拷入 ${OUT_DIR}，开始校验 bundle"
  set +e
  python3 "$VERIFY" "$OUT_DIR" --verbose
  VRC=$?
  set -e
  log "bundle 校验返回 $VRC"
else
  VRC=1
fi

if [ "$VRC" -eq 2 ]; then
  stage "==== 3b/5 bundle 残缺（典型：Info.plist 未写出），复用已链接的二进制重新组包 ===="
  RAWBIN=$(find "$OUT_DIR" -type f -name 'GameRuntime' 2>/dev/null | head -1 || true)
  [ -z "$RAWBIN" ] && die "校验说二进制有效但找不到它，逻辑矛盾" 4
  "$ROOT/pipeline/scripts/make-framework-bundle.sh" "$RAWBIN" "$OUT_DIR" \
      "$VB/Info.plist" "$VB/headers" "$VB/modules/module.modulemap"
  python3 "$VERIFY" "$OUT_DIR" --verbose || die "重新组包后校验仍不完整" 4
elif [ "$VRC" -ne 0 ]; then
  # 先找 gradle 已经链接好的裸二进制：install() 是在拷完二进制之后才失败的，
  # 它就在 build/robovm.tmp 里（插件把 tmpDir 设成 build/robovm.tmp）。
  # 这条路径不需要 RoboVM home，比走 MakeFramework 稳。
  MACHO="$ROOT/pipeline/scripts/macho_check.py"
  RAWBIN=""
  while IFS= read -r cand; do
    [ -f "$cand" ] || continue
    if python3 "$MACHO" "$cand" >/dev/null 2>&1; then RAWBIN="$cand"; break; fi
  done < <(find "$VB/build/robovm.tmp" "$OUT_DIR" -maxdepth 7 -type f -name 'GameRuntime' 2>/dev/null)

  if [ -n "$RAWBIN" ]; then
    stage "==== 3b/5 在 gradle 临时目录找到可用链接产物：$RAWBIN ===="
    log "（install() 只死在后处理，二进制已在；跳过 Xcode 后处理，自行组包）"
    "$ROOT/pipeline/scripts/make-framework-bundle.sh" "$RAWBIN" "$OUT_DIR" \
        "$VB/Info.plist" "$VB/headers" "$VB/modules/module.modulemap"
    python3 "$VERIFY" "$OUT_DIR" --verbose || die "自行组包后校验仍不完整" 4
  else
    stage "==== 3b/5 没有现成二进制，直接调 AppCompiler.build()（跳过 Xcode 后处理）===="
    CPJAR=$(find "$HOME/.gradle" "$HOME/.tools" "$ROOT" -name 'robovm-gradle-plugin*.jar' 2>/dev/null | grep -F "${ROBOVM_VERSION:-3.0.1}" | head -1 || true)
    [ -z "$CPJAR" ] && CPJAR=$(find "$HOME/.gradle" "$HOME/.tools" -name 'robovm-gradle-plugin*.jar' 2>/dev/null | head -1 || true)
    [ -z "$CPJAR" ] && die "找不到 robovm-gradle-plugin-*.jar（gradle 缓存与 .tools 都没有）" 3
    log "plugin jar = $CPJAR"
    mkdir -p "$WORK/mf"
    javac -proc:none -cp "$CPJAR" -d "$WORK/mf" "$ROOT/.ci/MakeFramework.java"
    RAW="$WORK/GameRuntime.bin"
    rm -f "$RAW"
    set +e
    java -cp "$WORK/mf:$CPJAR" MakeFramework "$CONFIG" "$AOT_INPUT_DIR" "$WORK/mfwork" "$RAW" 2>&1 | tee "$WORK/makeframework.log"
    MF_RC=${PIPESTATUS[0]}
    set -e
    log "MakeFramework 退出码 = $MF_RC"
    [ -f "$RAW" ] || die "MakeFramework 没有产出二进制（常见原因：ROBOVM_HOME 未设置），见 $WORK/makeframework.log" 4
    python3 "$MACHO" --verbose "$RAW" || die "$RAW 校验失败" 4
    grep -E "target class|target type|archs|linked binary" "$WORK/makeframework.log" || true

    stage "==== 3c/5 按 xcframework 目录结构自行组装 ===="
    "$ROOT/pipeline/scripts/make-framework-bundle.sh" "$RAW" "$OUT_DIR" \
        "$VB/Info.plist" "$VB/headers" "$VB/modules/module.modulemap"
    python3 "$VERIFY" "$OUT_DIR" --verbose || die "自行组包后校验不完整" 4
  fi
fi

BIN=$(find "$OUT_DIR" -type f -name 'GameRuntime' 2>/dev/null | head -1)

# ---------- 4b/5 证物检查：这一版到底编进了什么 ----------
# 真机侧「点启动」能不能进游戏，取决于二进制里有没有 MC 主类；
# 壳能不能调进来，取决于 framework 入口。这两个都用 strings 直接查，别猜。
if [ -n "$BIN" ] && [ -f "$BIN" ]; then
  stage "==== 4b/5 二进制证物（scope=${AOT_SCOPE}，${BIN}）===="
  MC_HIT=$(strings -a "$BIN" 2>/dev/null | grep -c -F "net/minecraft/client/main/Main" || true)
  ENTRY_HIT=$(strings -a "$BIN" 2>/dev/null | grep -c -F "rvmInstantiateFramework" || true)
  CLASS_HIT=$(strings -a "$BIN" 2>/dev/null | grep -c -F "MobiLiteGame" || true)
  log "  net/minecraft/client/main/Main: ${MC_HIT:-0} 处"
  log "  rvmInstantiateFramework:        ${ENTRY_HIT:-0} 处"
  log "  MobiLiteGame:                   ${CLASS_HIT:-0} 处"
  if [ "${MC_HIT:-0}" -eq 0 ]; then
    log "  WARN: 二进制里没有 MC 主类 —— 这一版只能验证 壳→JVM→Java 链路，点启动进不了游戏"
    log "  WARN: 要真进游戏，用 AOT_SCOPE=full（CI 里 inputs.scope=full）重编"
  fi
  if [ "${ENTRY_HIT:-0}" -eq 0 ]; then
    log "  WARN: 缺 rvmInstantiateFramework —— 不是 framework 产物，壳会直接报错"
  fi
  if [ "${CLASS_HIT:-0}" -eq 0 ]; then
    log "  WARN: 缺 MobiLiteGame 类名 —— 入口类没编进去（检查 @CustomClass 与 forceLinkClasses）"
  fi
fi

# ---------- 5/5 清单 ----------
stage "==== 5/5 刷新清单 ===="
python3 "$ROOT/pipeline/scripts/make-registry.py" "$ROOT/Frameworks/Versions"

python3 - "$ROOT/Frameworks/Versions/versions.json" "$ID" <<'PY' || die "versions.json 里没有 ${ID}，这一轮 AOT 不算成功" 5
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
sys.exit(0 if sys.argv[2] in [v["id"] for v in data.get("versions", [])] else 1)
PY

log "OK：$ID 已登记，二进制 $(du -h "$BIN" | cut -f1)"
