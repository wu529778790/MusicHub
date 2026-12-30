# MusicHub

多音源音乐播放器壳子：搜索、边下边播、下载、歌词。Flutter 实现，目标平台
Android / Windows / macOS / iOS。

> 本仓库 2026-12-30 重起：旧 LenoLang 实现整体归档在 [`legacy/`](legacy/)（仅作
> 迁移期参考，迁移完成后删除），git 历史已丢弃、全新开始。

## 架构

```
lib/
  core/            纯 Dart，零 Flutter 依赖，全部有单测（对应旧版"离线可测"层）
    song.dart            歌曲模型（源协议 JSON ↔ 壳子）
    source_client.dart   HTTP 源协议客户端（docs/源协议草案.md v0.2，抽离时启用）
    downloader.dart      分片下载引擎（1MB 分片 / 断点续传 / Range 起点校验）
    heuristics.dart      试听片段判据 / 下载可行性过滤
    lyrics.dart          .lrc / .lrcx（逐字标签旁车）文本处理
    crypto/              加密层（金标向量锁死）：kuwo_des / netease_weapi + 共用大数工具
    sources/             内置四源（自旧版 Leno 移植，真接口已验证）
      registry.dart        MusicSource 接口 + 注册表（抽离的"缝"：换远程适配即可）
      http_session.dart    共享 HTTP 会话（TLS 关闭校验收口在此）+ 尺寸/后缀工具
      kugou_source.dart    酷狗（免签名三档 + Res 母带 + CDN key）
      kuwo_source.dart     酷我（signed 4 通道 + DES 兜底 + 直链魔数校验）
      netease_source.dart  网易（weapi 搜索/批量直链/封面）
      qq_source.dart       QQ（musicu.fcg + QIMEI36 + vkey 逐级回落 + 落月 V2 兜底）
      thirdparty.dart      第三方聚合直链（jfjt/vkeys/baka/HYW，probe 升无损）
      *_lyric.dart         歌词四模块（酷我 xor+zlib+gb18030 / 网易 weapi 并行 / 酷狗 krcs / QQ fcg）
  ui/
    theme.dart           设计系统令牌（汽水音乐式中性深灰，自旧版 ui_theme.leno 移植）
  main.dart        应用骨架（搜索页 + 底部播放条占位）
```

**音源形态（2026-12-30 拍板）**：四源用 Dart 直接内置进 app（Android 跑不了独立
源服务，且个人使用无需部署）；实现严格按 `MusicSource` 接口写在注册表里 ——
这就是将来抽成 TVBox/lx-source 式独立源的"缝"：届时把实现搬出仓库、注册表换
成 `source_client.dart` 的远程适配，壳子零改动。加密算法（酷我 DES 变体 /
weapi / QIMEI RSA）全部带旧版金标向量测试，逐字节对齐。

**真接口冒烟**：`dart run tools/smoke_sources.dart [kugou|kuwo|netease|qq] [关键词]`
—— 搜索 → 取直链 → 封面 → 歌词一条龙（开发期手动跑，不进回归）。

**源与壳分离**：壳子不内置任何音源 API，取数只走
[HTTP 源协议](docs/源协议草案.md)（源服务独立部署，任意语言实现）——TVBox 形态。
安全边界：基址/直链/封面只收 `http://` `https://`，其余 scheme 一律拒绝。

**保留的踩坑口径**（旧版沉淀，移植时别删）：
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

`legacy/` 是旧 LenoLang 实现的完整归档（含 `AGENTS.md` 的写法沉淀与两份路线
文档），迁移期间查阅用，勿在此目录继续开发。
