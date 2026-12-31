<div align="center">

<img src="docs/images/icon.png" width="96" alt="MusicHub">

# MusicHub

**多音源聚合音乐播放器** —— 搜索 · 边下边播 · 无损下载 · 歌词

酷狗 · 酷我 · 网易云 · QQ 音乐，一次搜索聚合四源结果

</div>

## 特性

- **四源聚合搜索**：酷狗 / 酷我 / 网易云 / QQ 音乐同时检索，合并去重排序；单个音源超时/失败不影响其他源，可单独重试
- **边下边播**：分片下载引擎（1MB 分片 / 断点续传），点击播放即开始缓存，不用等整首下完
- **无损下载**：优先取 FLAC 母带/无损，拿不到自动回落 MP3；试听片段自动判别并标记
- **歌词同步**：.lrc / .lrcx（逐字）歌词解析，播放页滚动显示
- **收藏与下载管理**：收藏夹、下载队列、已下载本地播放
- **在线更新**：启动自动检查 GitHub Release，发现新版本弹窗一键升级（Android 下载完自动唤起安装器；Windows 自动解压打开资源管理器覆盖）

## 界面

| 搜索 | 播放 | 下载 | 设置 |
| :---: | :---: | :---: | :---: |
| ![搜索](docs/images/search.png) | ![播放](docs/images/player.png) | ![下载](docs/images/downloads.png) | ![设置](docs/images/settings.png) |

## 下载安装

### Android

1. 到 [Releases](https://github.com/wu529778790/MusicHub/releases/latest) 下载最新 APK（`MusicHub-vX.Y.Z-arm64.apk`）
2. 安装时系统会询问「允许安装未知来源应用」，授权即可
3. 之后每次启动 App 会自动检查新版本，弹窗提示「发现新版本」，点「立即升级」即可完成下载与安装

### Windows

1. 到 [Releases](https://github.com/wu529778790/MusicHub/releases/latest) 下载最新便携包（`MusicHub-vX.Y.Z-windows-x64.zip`）
2. 解压到任意目录（不要解压到 `Program Files` 这类需要管理员权限的位置），双击 `musichub.exe` 运行
3. 首次运行如遇 SmartScreen 提示「已保护你的电脑」，点「更多信息 → 仍要运行」
4. App 内更新：启动自动检查新版本，点「立即升级」下载完成后会自动解压并打开资源管理器——关掉旧版，把新文件夹里的内容覆盖到旧版目录即可

> 目前提供 Android arm64 包与 Windows x64 便携包；macOS / iOS 为目标平台，代码已在仓库但尚未出包。

## ⚠️ 风险提示与免责声明

- 本项目**仅供个人学习与技术研究使用，请勿用于任何商业用途**。
- 本软件**不存储、不上传、不分发任何音频文件**，所有搜索结果与音频数据均来自第三方平台的公开接口，版权归原平台及版权方所有。
- 请在下载试听后 **24 小时内删除**相关文件；如果喜欢这些音乐，请到官方平台付费支持正版。
- 第三方接口随时可能变动失效，本项目不保证功能持续可用，也不对使用本软件产生的任何后果承担责任。
- 如本项目内容侵犯了您的权益，请通过 [Issue](https://github.com/wu529778790/MusicHub/issues) 联系，我会第一时间处理。
- **使用本软件即表示你已阅读并同意以上条款。**

## 架构

```
lib/
  core/            纯 Dart，零 Flutter 依赖，全部有单测
    song.dart            歌曲模型（源协议 JSON ↔ 壳子）
    source_client.dart   HTTP 源协议客户端（docs/源协议草案.md v0.2，抽离时启用）
    downloader.dart      分片下载引擎（1MB 分片 / 断点续传 / Range 起点校验）
    heuristics.dart      试听片段判据 / 下载可行性过滤
    lyrics.dart          .lrc / .lrcx（逐字标签旁车）文本处理
    crypto/              加密层（金标向量锁死）：kuwo_des / netease_weapi + 共用大数工具
    sources/             内置四源（真接口已验证）
      registry.dart        MusicSource 接口 + 注册表（抽离的"缝"：换远程适配即可）
      http_session.dart    共享 HTTP 会话（TLS 关闭校验收口在此）+ 尺寸/后缀工具
      kugou_source.dart    酷狗（免签名三档 + Res 母带 + CDN key）
      kuwo_source.dart     酷我（signed 4 通道 + DES 兜底 + 直链魔数校验）
      netease_source.dart  网易（weapi 搜索/批量直链/封面）
      qq_source.dart       QQ（musicu.fcg + QIMEI36 + vkey 逐级回落 + 落月 V2 兜底）
      thirdparty.dart      第三方聚合直链（jfjt/vkeys/baka/HYW，probe 升无损）
      *_lyric.dart         歌词四模块（酷我 xor+zlib+gb18030 / 网易 weapi 并行 / 酷狗 krcs / QQ fcg）
    updater.dart         在线更新（GitHub Release 302 直查 + 断点续传下载 + 安装：Android 唤起安装器 / Windows 解压覆盖）
  ui/
    theme.dart           设计系统令牌（汽水音乐式中性深灰）
    update_dialog.dart   启动更新弹窗（发现新版本 → 一键升级 → 自动安装）
  main.dart        应用壳子（底部导航 搜索/收藏/下载/设置 + 迷你播放条）；
                   Windows/Linux 播放经 just_audio_media_kit（mpv）桥接
```

**音源形态（2026-12-30 拍板）**：四源用 Dart 直接内置进 app（Android 跑不了独立
源服务，且个人使用无需部署）；实现严格按 `MusicSource` 接口写在注册表里 ——
这就是将来抽成 TVBox/lx-source 式独立源的"缝"：届时把实现搬出仓库、注册表换
成 `source_client.dart` 的远程适配，壳子零改动。加密算法（酷我 DES 变体 /
weapi / QIMEI RSA）全部带金标向量测试，逐字节对齐。

**真接口冒烟**：`dart run tools/smoke_sources.dart [kugou|kuwo|netease|qq] [关键词]`
—— 搜索 → 取直链 → 封面 → 歌词一条龙（开发期手动跑，不进回归）。

**保留的踩坑口径**：
- 试听片段判据：码率 < 5.5KB/s（无损 < 20KB/s）且时长 ≥ 60s
- 下载顺序追加写、文件前缀自洽 ⇒ 边下边播的前提
- Range 起点不符 / 服务端无视 Range ⇒ 拒绝追加，防重复前缀
- `search` 显式报错、`probe/direct/cover/lyric` 静默降级

## 开发

```bash
flutter pub get
flutter test          # core 层单测（本地起假源服务/假 CDN，离线可跑）
flutter analyze
flutter run           # android / macos / windows
```
