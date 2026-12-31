/// 首页 last-good 缓存 —— 上次成功拉到的推荐歌单与热门新歌（musichub_home_cache.json）。
///
/// 冷启动先把缓存画出来（不再空白/骨架干等网络），后台再静默刷新覆盖；
/// 读失败/坏文件按无缓存继续，不阻断首页。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';
import 'home_feed.dart';
import 'song.dart';

class HomeCacheData {
  const HomeCacheData({
    this.playlists = const [],
    this.hotSongs = const [],
    this.charts = const [],
    this.savedAt,
  });

  final List<PlaylistCard> playlists;
  final List<Song> hotSongs;
  final List<PlaylistCard> charts;

  /// 写入时间；旧版本缓存文件没有该字段时为 null（视为已过期，会刷新一次）。
  final DateTime? savedAt;

  /// “今日推荐”有效期：默认 24 小时内直接用缓存，不再请求网易随机推荐。
  bool isFresh({DateTime? now, Duration ttl = const Duration(hours: 24)}) {
    final at = savedAt;
    if (at == null) return false;
    final age = (now ?? DateTime.now()).difference(at);
    return age >= Duration.zero && age < ttl;
  }
}

class HomeCacheStore {
  HomeCacheStore({Future<Directory> Function()? dir})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dir;

  Future<File> _file() async {
    final docs = await _dir();
    return File('${docs.path}${Platform.pathSeparator}musichub_home_cache.json');
  }

  Future<HomeCacheData?> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return null;
      final playlists = <PlaylistCard>[];
      final rawPl = raw['playlists'];
      if (rawPl is List) {
        for (final e in rawPl) {
          final c = PlaylistCard.fromJson(e);
          if (c != null) playlists.add(c);
        }
      }
      final hot = <Song>[];
      final rawHot = raw['hotSongs'];
      if (rawHot is List) {
        for (final e in rawHot) {
          if (e is! Map) continue;
          final s = Song.fromJson(e.cast<String, dynamic>());
          if (s.id.isNotEmpty) hot.add(s);
        }
      }
      final charts = <PlaylistCard>[];
      final rawCharts = raw['charts'];
      if (rawCharts is List) {
        for (final e in rawCharts) {
          final c = PlaylistCard.fromJson(e);
          if (c != null) charts.add(c);
        }
      }
      if (playlists.isEmpty && hot.isEmpty && charts.isEmpty) return null;
      final rawAt = raw['savedAt'];
      final ms = rawAt is num ? rawAt.toInt() : int.tryParse('$rawAt') ?? 0;
      return HomeCacheData(
        playlists: playlists,
        hotSongs: hot,
        charts: charts,
        savedAt: ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms) : null,
      );
    } catch (e) {
      debugPrint('[HomeCache] 读取失败（按无缓存继续）：$e');
      return null;
    }
  }

  Future<void> save(List<PlaylistCard> playlists, List<Song> hotSongs,
      {List<PlaylistCard> charts = const [], DateTime? savedAt}) async {
    try {
      final f = await _file();
      await atomicWriteString(
        f,
        jsonEncode({
          'version': 1,
          'savedAt': (savedAt ?? DateTime.now()).millisecondsSinceEpoch,
          'playlists': [for (final p in playlists) p.toJson()],
          'hotSongs': [for (final s in hotSongs) s.toJson()],
          'charts': [for (final c in charts) c.toJson()],
        }),
      );
    } catch (e) {
      debugPrint('[HomeCache] 保存失败：$e');
    }
  }
}
