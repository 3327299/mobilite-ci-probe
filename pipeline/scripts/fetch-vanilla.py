#!/usr/bin/env python3
"""拉一份官方 Minecraft 客户端（客户端 jar + 全部编译期依赖库）。

只拉编译/降级需要的东西：
  · client.jar
  · libraries 里带 artifact 的 jar（跳过 natives-*，iOS 用不到 LWJGL 原生库）

用法：
  python3 fetch-vanilla.py 1.21.4 /tmp/mc1214

产物：
  <out>/client.jar
  <out>/libs/*.jar
  <out>/<ver>.json        （官方 version json，留着查 assetIndex / mainClass）
实测（1.21.4）：client.jar 28MB，非原生依赖 62 个。
"""
import json
import os
import sys
import urllib.request

MANIFEST = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"


def get(url: str, path: str) -> None:
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    urllib.request.urlretrieve(url, path)
    print(f"  ok {os.path.basename(path)}  {os.path.getsize(path) // 1024} KB", flush=True)


def main() -> int:
    vid = sys.argv[1] if len(sys.argv) > 1 else "1.21.4"
    out = sys.argv[2] if len(sys.argv) > 2 else "/tmp/mc" + vid
    os.makedirs(os.path.join(out, "libs"), exist_ok=True)

    manifest_path = os.path.join(out, "manifest.json")
    get(MANIFEST, manifest_path)
    manifest = json.load(open(manifest_path, encoding="utf-8"))
    hit = [v for v in manifest["versions"] if v["id"] == vid]
    if not hit:
        print(f"error: manifest 里没有 {vid}")
        return 1

    vjson = os.path.join(out, f"{vid}.json")
    get(hit[0]["url"], vjson)
    d = json.load(open(vjson, encoding="utf-8"))

    print(f"== {vid}  client.jar ==")
    get(d["downloads"]["client"]["url"], os.path.join(out, "client.jar"))

    print("== libraries（跳过 natives）==")
    n = 0
    for lib in d["libraries"]:
        art = lib.get("downloads", {}).get("artifact")
        if not art or "natives" in lib["name"]:
            continue
        g, a, ver = lib["name"].split(":")[:3]
        get(art["url"], os.path.join(out, "libs", f"{a}-{ver}.jar"))
        n += 1
    print(f"完成：client.jar + {n} 个依赖 → {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
