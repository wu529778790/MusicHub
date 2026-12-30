/// 音源接口 + 注册表 —— 旧版 music_source.leno 抽象的 Dart 版。
///
/// 这就是留给将来抽离的"缝"：壳子（引擎/播放器/UI）只认 MusicSource 与注册表；
/// 现在的实现是内置各平台 API；以后要抽成 TVBox/lx-source 式的独立源，
/// 只需把实现换成 HTTP 源协议的远程适配（lib/core/source_client.dart 已就绪），
/// 壳子零改动。
library;

import '../song.dart';
import 'http_session.dart';
import 'kuwo_source.dart';
import 'kugou_source.dart';
import 'netease_source.dart';
import 'qq_source.dart';

abstract class MusicSource {
  String get id; // 行协议第 8 段的取值："kuwo" / "netease" / ...
  String get name; // 中文显示名
  String get desc; // 一句话说明
  bool get canProbe; // 有没有阶段 B 探测（第三方聚合补直链/体积）
  bool get probeAlways; // 已有体积也再探一次（网易：升无损）
  int get searchTimeoutMs;
  int get probeTimeoutMs;

  /// 阶段 A 搜索。脏数据只丢该条；网络失败返回空列表（错误语义见引擎层）。
  Future<List<Song>> search(HttpSession c, String keyword, int limit);

  /// 阶段 B 逐行补直链/体积（原地改写返回同一行）；拿不到保持原样。
  Future<Song> probe(HttpSession c, Song row);

  /// 现取直链；空串 = 拿不到（付费/无权限/失效）。
  Future<String> direct(HttpSession c, String songId);

  /// 封面 URL；行里已带 cover 时引擎直接用，不调用本方法。
  Future<String> cover(HttpSession c, Song job);

  /// 歌词文本（已按 mode 过滤、可直接落盘 .lrc）；空串 = 没有歌词。
  Future<String> lyric(HttpSession c, Song job, String mode);
}

List<MusicSource> _registry() => [
      KugouSource(),
      KuwoSource(),
      NeteaseSource(),
      QqSource(),
    ];

/// 全部内置源（顺序 = 旧版 GUI 勾选顺序）。
List<MusicSource> allSources() => _registry();

/// id → 源；不认识返回 null（壳子按"未知源"报错，不再像旧版那样静默当 kuwo ✗）。
MusicSource? sourceById(String id) {
  for (final s in allSources()) {
    if (s.id == id) return s;
  }
  return null;
}
