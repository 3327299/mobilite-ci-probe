# 版本隔离

## 布局

```
Documents/MobiLite/
  auth.json                       登录态（token；正式版要挪 Keychain）
  logs/launcher.log               壳日志
  shared/                         可跨版本共享的资源（现在留空）
  versions/
    1.21.4/
      saves/                      该版本专属存档
      resourcepacks/              该版本专属资源包
      options.txt                 首次启动写入的低配预设（不覆盖已有）
      natives/                    该版本解出的原生库
      logs/game-1.21.4.log        游戏侧日志
      session.json                本次启动参数快照（token 已打码）
```

## 规则

1. **按版本分目录**，不同版本的存档、设置、资源包互不污染。
2. 首次启动某版本时自动建目录，写一份低配 `options.txt`：

```
renderDistance:4
graphicsMode:0
particles:2
clouds:false
maxFps:260
enableVsync:false
soundCategory_master:0.0
```

`maxFps:260` 是游戏滑块的满格，等于「无限制」；`enableVsync:false` 是不让游戏自己再等 vblank。
启动器设置页改帧率/渲染距离/vsync 时，会在每次启动前把这几行重写进该版本的 options.txt（只动这几行，不动用户其他设置）。

注意：解除锁帧 ≠ 保证帧数。实际帧数由 GPU、分辨率、渲染距离、散热决定，AOT 只是去掉了字节码解释这一层。
另外 iOS 的画面合成节奏由系统决定，vsync 开关只能影响游戏侧的逻辑，没法真正绕过系统合成器。

3. 删除数据 = 删 `versions/<id>/` 整个目录（UI 里是二次确认的危险操作）。
4. 版本号做文件名时会过滤非法字符（`alphanumerics + . _ -`），避免路径注入。

## 为什么不做"全局共享存档"

不同版本的世界格式不一样（26.x 改了区块/数据版本），强行共享会得到"打开存档提示需要转换，转完回不去"。
要迁移时，让用户手动从 `版本A/saves` 复制到 `版本B/saves`，出问题也只坏一份。
