#!/usr/bin/env bash
# 从 robovm.xml 生成「窄口径」配置：只 link 自己的包，不把 8956 个 MC 类全编进去。
# 目的：几分钟内先验证「gradle 能出产物 → 壳能 dlopen → 日志有第一行」。
set -euo pipefail
SRC=${1:?缺源 robovm.xml}
DST=${2:?缺输出路径}
python3 - "$SRC" "$DST" <<'PY'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
text = open(src, encoding="utf-8").read()
# 去掉 net.minecraft.** / com.mojang.** 这两条整行
text = re.sub(r'\s*<pattern>(net\.minecraft|com\.mojang)\.\*\*</pattern>', '', text)
text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
open(dst, "w", encoding="utf-8").write(text)
print("wrote", dst)
PY
