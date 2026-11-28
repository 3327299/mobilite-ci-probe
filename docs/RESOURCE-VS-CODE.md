# 「下载游戏」能下什么、不能下什么

| 东西 | 能不能在 App 里下载 | 原因 |
|---|---|---|
| `assets`（1.21.4 index「19」实测 406.0MB / 4041 个文件） | ✅ 可以 | 纯数据文件，沙盒里随便放 |
| 其中声音 | 302.2MB | 可不下载（静音进游戏） |
| 去掉声音后的必要资源 | 103.8MB / 186 个文件（lang 89.4 + textures 10.8 + font 1.7） | ✅ 默认只下这部分 |
| 存档 / 资源包 / options | ✅ 本来就在本地 | — |
| 版本二进制（MobiVM 编出来的 dylib/framework） | ❌ 不行 | iOS 只允许加载**和主 App 同一签名**的代码；从网络下来的可执行片段 dlopen 会被 `code signature invalid` 直接拒 |
| Java 运行时（JRE） | ❌ 不行 | 同上，它本身也是可执行代码 |

所以启动器里的分工是：

- **二进制**：随 IPA 分发，构建阶段就编好（`Frameworks/Versions/<id>/`），并和主 App 一起被签名。
- **资源**：可以包内，也可以 App 内下载（`AssetsDownloader`，写到 `Documents/MobiLite/versions/<id>/assets/`，结构是 `indexes/<id>.json` + `objects/xx/<hash>`）。
- **version.json**：构建阶段把它拷进版本目录，App 靠它找官方 assetIndex。

由此推出来的两个推论，别绕：

1. 「软件内编译」不可行 —— 编译产物就是代码，代码不能在手机上生成再加载。
2. 「下载另一个版本」= 下载那个版本的**二进制**，所以也不可行；多版本只能是 IPA 里放多份二进制（每份 40–70MB）。
