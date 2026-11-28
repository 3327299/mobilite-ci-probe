# MobiLite 构建 RUNBOOK（主方案 + 副方案）

> 用途：把"该不该动手"变成填空题。主方案照着走，副方案按条件对号，不符合条件就不许动。

## 0. 每次 run 之前：30 秒静态自检（不花配额）

```
bash -n pipeline/scripts/*.sh                  # 必须无输出
python3 -c "import yaml,sys;yaml.safe_load(open('.github/workflows/build-ipa.yml'))"  # 不报错
grep -c "门禁" .github/workflows/build-ipa.yml   # 必须 >0
grep -cE "2a2|StripDebug|soot" pipeline/scripts/*.sh  # 必须 0
git ls-files | grep -E "patch_.*\.py|build\.yml$"     # 必须为空
git diff --stat                                # 必须为空（源码就是包里的原样）
```

任一条不过，就先修这一条，别 dispatch。

## 主方案（Main）：一次 run 跑到底

### M1 仓库准备
1. 把 v32（或 v33）整份推成仓库内容，checkout 是唯一来源。
2. 删掉"从附件/网盘取源码再 cp -R"的步骤。
3. 去掉 `on: push`，只留 `workflow_dispatch`。
4. 删掉历史残留：`.github/workflows/build.yml`、`.ci/patch_*.py`。

### M2 dispatch 输入
| 输入 | 值 |
|---|---|
| version | `1.21.4` |
| aot | `1` |
| scope | `full` |
| robovm | `3.0.1` |

不要改 workflow 里任何默认值——`AOT_IN` 那类"改默认"的做法只会多一个炸点。

### M3 执行中
只看标记，不干预：`1/5 → 2/5 → 2b/5 → 3/5 → 3b/5 或 3c/5 → 4b/5 → 5/5`。
预计 40–90 分钟（含降级约 10–20 分钟）。

### M4 验收（四项，缺一项视为未完成）
```
AOT 步骤最后 60 行
find Frameworks/Versions -name GameRuntime  →  file  →  du -h
python3 pipeline/scripts/verify_framework.py Frameworks/Versions/1.21.4; echo rc=$?
stat -f%z MobiLite-1.21.4-unsigned.ipa
```

### M5 装机（企业证书，没电脑）
1. 用手机签名工具导入 p12 + mobileprovision。
2. **先签内层再签外层**：签名工具里开"深度签名 / 签名所有可执行文件"；
   手动路径是 `codesign -s "iPhone Distribution: XXX" .../GameRuntime` 再签 `.app`。
3. 装完信任证书（设置 → 通用 → VPN与设备管理）。
4. 点启动，看日志第一行是否出现 `[MobiGLFW] EGL = built-in EAGL (system OpenGLES ES3)`。

---

## 副方案（Fallback）：按条件对号

### 先用"耗时"归类
| 红了的时间 | 归类 | 含义 |
|---|---|---|
| ≤5 分钟 | 编译/配置 | 静态问题，重跑无意义 |
| 10–25 分钟 | 下载/降级/桩 | 环境或依赖问题 |
| 30–90 分钟 | AOT 本体 | 真实断点 |
| >90 分钟 | 打包/超时 | 打包或资源问题 |

### F1 红在 `ObjC/Swift 编译冒烟`（≤5 分钟）
贴 `error:` 那 3–5 行（文件名+行号）。
**禁止**改 `bridge/glfw-ios/*.m`——那是另一端维护的文件，改了只会叠错。
处理：等修好的包，整份替换。

### F2 红在 `1/5` 或 `2/5`（下载/降级）
- 日志是 404 / timeout / DNS：**允许原样重跑一次**（与代码无关）。
- 其它：贴该步骤最后 40 行，停手。

### F3 红在 `2b/5`（桩 jar）
- `Could not find ... asm` 或 rt 下载失败：确认 `robovm=3.0.1`，**允许原样重跑一次**。
- `unbound variable` / 语法类错误：说明有人改过脚本，`git checkout -- pipeline/scripts` 后重推。

### F4 红在 `3/5`（gradle / AOT）
按关键字分三类，只允许处理第一类：
- `OutOfMemory` / `GC overhead` → 只改 `pipeline/version-build/gradle.properties` 的 `-Xmx`（6g→8g），重跑。
- `Could not find com.mobidevelop.robovm:robovm-gradle-plugin:3.0.1` → 依赖没下到，贴日志，不许手工塞 jar。
- 其它异常（`ElementException` / `Info.plist` / `Archiving is not supported`）→ 贴 `pipeline/build/1.21.4/gradle-aot.log` 最后 60 行，停手。

### F5 `3/5` 退出码非 0，但出现 `3b/5` 或 `3c/5`
正常自愈路径（`bitcode_strip` 收尾会失败），**不要干预**。
只看 `4b/5` 三项：字节数 ~45–50MB / `arm64` / bundle 完整（两个 Info.plist）。

### F6 红在「门禁 · 必须有内置运行时」
说明 AOT 没产出，等价于 F4 或 F5。回看 AOT 日志，不要删门禁、不要改 `verify_framework.py` 判定。

### F7 红在「门禁 · IPA 体积」（< 8MB）
- 出现 `warning: 1.21.4 未通过 verify_framework.py，移出 bundle` → bundle 残缺，回 F5。
- 没有该行 → Embed 脚本没跑，贴 `XcodeGen + 出未签名 IPA` 最后 30 行。

### F8 全绿但点启动没反应 / 秒退
- 日志无 `[MobiGLFW] EGL = built-in EAGL` → **内层没签名**，不是 EGL 问题：
  重签时先签 `Frameworks/Versions/1.21.4/.../GameRuntime`，再签 `.app`。
- 有 EGL 行但随后中断 → 贴 `game-1.21.4.log` 全文。

### F9 超时（>150 分钟仍在跑）
取消（别拖到 300 分钟），贴已产出的最后 40 行。

### F10 源码拿不到（附件/链接失效）
最小替换：只换三个文件
`bridge/glfw-ios/GLFWIos.m`、`bridge/glfw-ios/MobiEGL.m`、`.github/workflows/build-ipa.yml`，
其余保持仓库现状。换完 `git diff --stat` 必须只有这三个文件。

### F11 全绿、能进主菜单之后的下一轮（不是 fallback，是排期）
按日志优先级改：shader 编译错误（带 ES 行号） > 缺 GL 入口（点名即知） > Java 侧 `System.exit`/反射。
注意：改 `bridge/java/**` 或 `GameBootstrap` 必须重跑 AOT（~1 小时）；
只改 Swift 壳可以 `aot=0` 重打包（~10 分钟）。

---

## 禁止清单（任一条都会白烧一次配额）
1. sed / heredoc 改源码 → 只允许整份文件替换。
2. 从附件或网盘在 runner 里取源码 → 只允许 checkout。
3. `on: push` 触发 full AOT。
4. `continue-on-error` 当成功；没人看 4b 就打包。
5. 红了不贴日志先"试试别的方法"。
6. 删门禁、改 verify 判定来让流程变绿。

## 配额账（macOS 10 倍折算）
- 一次 2 分钟失败 ≈ 20 配额分钟
- 一次 full（1–2 小时）≈ 600–1200 配额分钟
- 免费私有仓库每月 2000 配额分钟

结论：**用 1000 去验 20 的事，是最贵的浪费。** 五步自检能挡掉九成"两分钟红"。
