# 正版登录（微软设备码流程）

## 为什么用设备码

手机上不适合弹网页表单/嵌入 WebView 登录。设备码流程只要：**申请一段短码 → 让用户在浏览器打开地址输入 → 壳轮询取 token**。

## 链路

```
1. POST https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode
      client_id=<CLIENT_ID>  scope=XboxLive.signin offline_access
   → device_code / user_code / verification_uri / interval / expires_in

2. 轮询 POST .../oauth2/v2.0/token
      grant_type=urn:ietf:params:oauth:grant-type:device_code
   → authorization_pending（继续） / access_token（成功） / authorization_declined（取消）

3. POST https://user.auth.xboxlive.com/user/authenticate      → XBL Token + uhs

4. POST https://xsts.auth.xboxlive.com/xsts/authorize         → XSTS Token + uhs + xuid
      （401 = 该账号没有 Xbox 档案 / 地区不支持）

5. POST https://api.minecraftservices.com/authentication/login_with_xbox
      identityToken = "XBL3.0 x=<uhs>;<xsts token>"           → access_token（约 24h）

6. GET  https://api.minecraftservices.com/entitlements/mcstore
      Bearer <mc token>  → 没有任何 minecraft 条目 = 没有拥有权，直接拒绝

7. GET  https://api.minecraftservices.com/minecraft/profile    → uuid / name / skins / capes
```

## 客户端 ID（真机上第一个坑）

老启动器通用的 `00000000402b5328` 现在不可用了，实测返回：

```
devicecode HTTP 400
{"error":"unauthorized_client",
 "error_description":"AADSTS700016: Application with identifier '00000000402b5328'
  was not found in the directory '9188040d-6c67-4c5b-b112-36a304b66dad'."}
```

这不是代码 bug，是那个应用不在消费者租户（MSA）目录里了。必须换成自己注册的应用：

1. 打开 <https://portal.azure.com> → **应用注册** → 新注册
   - 名称随便，**受支持的账户类型**选「任何组织目录中的账户和个人 Microsoft 账户」
2. 进 **认证** → 打开 **允许公共客户端流（Allow public client flows）= 是**
   （设备码流程必须要这个，不用配重定向 URI）
3. 复制 **应用程序(客户端) ID**（形如 `xxxxxxxx-xxxx-...`），填到 App 的「设置 → 微软登录」
4. 回「版本」页点登录，应当拿到 `user_code` 与 `microsoft.com/link`

> 也可以写进 Info.plist 的 `MobiLiteMSClientID`，或构建变量 `MOBILITE_MS_CLIENT_ID`。
> 设置页填的值优先级最高（UserDefaults key `mobilite.msClientID`）。

老的默认 ID（`00000000402b5328`）已从代码里移除，避免「点登录就报错但看不出原因」。

如果你想用自己注册的 Azure 应用：

1. Azure Portal 建应用 → 开启 **Allow public client flows**；
2. 在 Xcode 里给构建变量 `MOBILITE_MS_CLIENT_ID` 赋值，或直接改 Info.plist 的 `MobiLiteMSClientID`。

## 令牌续期

`access_token`（微软侧）过期后，用 `refresh_token` 走 `grant_type=refresh_token` 换新的；Minecraft 侧 token 过期（约 24h）就整条链路重跑一次。

`AppModel.launch()` 里每次启动前都调 `validSessionOrRefresh()`，所以用户看到的是"点启动就能进"，不用手动续。

## 安全迁移点（现在没做，发布前必须做）

当前把 `auth.json`（含 refresh_token）存在 **Documents** 下，这让用户能在「文件」App 里看到它，调试方便但不安全。

发布版应改成：

- `refresh_token` / `accessToken` 写 **Keychain**（`kSecClassGenericPassword`，`kSecAttrAccessibleAfterFirstUnlock`）；
- Documents 下只留 `uuid / name / expiresAt`，供 UI 显示；
- 删除账号时同时清 Keychain 与文件。

`TokenStore.swift` 里 `load/save/clear` 三个方法就是替换点，其余代码不用动。

## 授权流程逐条（照着做就能通）

### 第 0 步：注册自己的应用（唯一必须做的一次）

1. <https://portal.azure.com> → 搜索「应用注册 / App registrations」→ **新注册**
   - 名称：`MobiLite`
   - 受支持的账户类型：**任何组织目录中的账户和个人 Microsoft 账户**
   - 重定向 URI：**留空**（设备码流程不需要）
2. 进 **认证（Authentication）** → 拉到最下面 **允许公共客户端流 = 是**（这一步漏了会报 AADSTS700016 之外的另一串错）
3. 回 **概述**，复制 **应用程序(客户端) ID**

### 第 1 步：把 ID 填进 App

设置 → 微软登录 → 粘贴 → **保存** → 下面应显示「当前生效：`xxxxxxxx-…`」。

### 第 2 步：发起设备码

版本页 → **用微软账号登录（正版）** → 出现两行东西：

```
https://microsoft.com/link    ← 在浏览器打开
ABCD-1234                     ← 输这串码
```

码 15 分钟内有效。输完点授权，App 会自动继续轮询，成功后显示账号名。

### 第 3 步：链路的四个失败点（对号入座）

| 现象 | 原因 | 处理 |
|---|---|---|
| `AADSTS700016` | client ID 不存在 / 不是自己注册的 | 回第 0 步 |
| `XErr=2148916233` | 账号没有 Xbox 档案 | 用同账号登 xbox.com 建档案 |
| `XErr=2148916238` | **未成年账号被家庭安全拦** | 家长在 account.microsoft.com/family 批准，或改生日 |
| `没有 Minecraft: Java Edition 的拥有权` | 买在另一个账号/没有买 | 去 minecraft.net/me 核对 |

### 关于「我明明买过」

最常见的原因是**买在了另一个微软账号上**（比如 Java 版是用 Mojang 老账号迁移来的邮箱）。
核对办法：用这个账号登 <https://www.minecraft.net/me>，能看到 Java 版条目才算绑对了。

如果确认有拥有权但 App 说没有，把 `Documents/MobiLite/logs/launcher.log` 里 `entitlements` 那段发出来——
那里有微软返回的原始 JSON，一眼能看出是「空列表」还是「请求失败」。

## 离线账号（没有微软账号也能进游戏）

设置不了客户端 ID、或者登录一直被 AADSTS 挡住时，可以直接用离线账号：

- 版本页 → 「离线用户名（3–16 位）」→ **离线登录**
- UUID 按 Java 版老规矩算：`MD5("OfflinePlayer:<名字>")` 做成 v3 UUID。
  所以你和你朋友用**同一个名字**，客户端算出的 UUID 一致，局域网联机不会互相顶掉。
- 启动参数：`accessToken = "0"`、`offline = true`、`userType = legacy`。

**能做的**：单机生存/创造、局域网联机（对方也用离线且开 `online-mode=false`）、装资源包。
**不能做的**：进任何正版服务器（服务器会拿你给的空 token 去 sessionserver 校验，必然被拒）。

> 离线 UUID 是「可预测」的：任何人知道名字就能冒充。所以离线只适合自己玩和朋友小范围联机，
> 别在公开服上用。

## 两种账号并存

`auth.json` 里 `kind` 字段区分：`microsoft` / `offline`。切账号就是退出再登录，
版本隔离目录不受影响（存档跟版本走，不跟账号走）。
