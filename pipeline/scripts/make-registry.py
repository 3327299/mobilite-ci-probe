#!/usr/bin/env python3
"""扫描 Frameworks/Versions 目录，生成启动器读取的 versions.json。

只登记「真的有二进制」的版本；没有二进制的目录不写进清单，
启动器就不会给它显示「启动」按钮 —— 避免点了没反应。
"""
import json
import os
import sys
from pathlib import Path

ROOT = Path(sys.argv[1] if len(sys.argv) > 1 else "Frameworks/Versions")

BIN_CANDIDATES = [
    "GameRuntime.dylib",
    "GameRuntime.framework/GameRuntime",
    "GameRuntime.xcframework/ios-arm64/GameRuntime.framework/GameRuntime",
]

# 版本 → 原生所需 Java。1.21 起是 21；26.x 是 25。
def java_major(vid: str) -> int:
    parts = vid.split(".")
    try:
        major = int(parts[0])
    except ValueError:
        return 21
    if major >= 26:
        return 25
    if major == 1 and len(parts) >= 2:
        minor = int(parts[1])
        if minor >= 21:
            return 21
        if minor == 20 and len(parts) >= 3 and int(parts[2]) >= 5:
            return 21
        if minor >= 18:
            return 17
        if minor == 17:
            return 16
    return 8


def main() -> int:
    entries = []
    if not ROOT.exists():
        print(f"no versions dir: {ROOT}")
        return 0

    for d in sorted(p for p in ROOT.iterdir() if p.is_dir()):
        vid = d.name
        binary = None
        for cand in BIN_CANDIDATES:
            if (d / cand).is_file():
                binary = f"{vid}/{cand}"
                break
        if not binary:
            print(f"skip {vid}: 没有二进制（还没编完？）")
            continue
        assets = (d / "assets").is_dir()
        entries.append({
            "id": vid,
            "name": vid,
            "javaMajor": java_major(vid),
            "builtWith": "mobivm + jvmdowngrader",
            "binary": binary,
            "assetsInBundle": assets,
            "notes": "由 pipeline/scripts/build-version.sh 产出",
        })

    manifest = {"schema": 1, "versions": entries}
    out = ROOT / "versions.json"
    out.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"wrote {out} with {len(entries)} version(s): {[e['id'] for e in entries]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
