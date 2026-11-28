# 怎么「导入一个版本」

先说清楚：**MobiLite 里的「版本」不是能丢进去的文件，而是一段和主 App 同签名的原生二进制。**
所以「导入版本」= 重新打一次 IPA（带着那份二进制），再装一次。App 里没有「选文件导入」的入口，有也不能用：

- iOS 只加载和主 App 同一签名的代码；
- 从「文件」App 拷进 Documents 的 dylib 没签名 → `dlopen` 报 `code signature invalid`；
- 只有越狱设备例外（你不走这条）。

## 路径 A：CI 上编（你的情况）

1. Actions → `Build MobiLite IPA`，`aot=1`。CI 里 `build-version.sh` 会把产物拷进
   `Frameworks/Versions/<id>/` 并自动写 `versions.json`，最后打的 IPA 里就带着它。
2. 下 artifact 里的 `MobiLite-<id>-unsigned.ipa`，用你平时的方式签名安装。
3. 打开 App → 版本页出现 `1.21.4` → 点「启动游戏」→ 预检（除 assets）应全绿
   → 点「下载必要资源」≈104MB（186 个文件）→ 再启动。

## 路径 B：本机手工导（有 Mac / 已有产物）

```bash
./pipeline/scripts/import-binary.sh 1.21.4 /path/to/GameRuntime.xcframework
# 或 ./pipeline/scripts/import-binary.sh 1.21.4 /path/to/GameRuntime.dylib 21
```

脚本干四件事：拷进 `Frameworks/Versions/1.21.4/`、`lipo -archs` 查架构、
`strings` 查 `rvmInstantiateFramework` 导出与 `MobiLiteGame` 类名、刷新 `versions.json`。

重新出包：

```bash
xcodegen generate
xcodebuild -project MobiLite.xcodeproj -scheme MobiLite -configuration Release \
  -sdk iphoneos -derivedDataPath build CODE_SIGNING_ALLOWED=NO
mkdir -p Payload && cp -R build/Build/Products/Release-iphoneos/MobiLite.app Payload/
zip -qry MobiLite-1.21.4-unsigned.ipa Payload
```

## 路径 C：二进制有、清单空，手写一份

`Frameworks/Versions/versions.json` 是唯一真源（启动器不扫目录，避免加载没登记的东西）：

```json
{
  "schema": 1,
  "versions": [
    {
      "id": "1.21.4",
      "name": "1.21.4",
      "javaMajor": 21,
      "builtWith": "mobivm + jvmdowngrader",
      "binary": "1.21.4/GameRuntime.dylib",
      "assetsInBundle": false,
      "notes": "手工登记"
    }
  ]
}
```

`binary` 相对 `Frameworks/Versions/`，两种写法都认：
`1.21.4/GameRuntime.dylib`，或
`1.21.4/GameRuntime.xcframework/ios-arm64/GameRuntime.framework/GameRuntime`。

## 诊断怎么告诉你导进来了没

诊断页「内置版本」：

- `0 个` → 清单空，二进制没进包（**你现在就是这个状态**）
- `1 个：1.21.4` 但下面有红条 → 二进制在，架构/符号/账号某项没过，红条写具体原因
- 全绿 → 直接点启动
