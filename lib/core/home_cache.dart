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
  const HomeCacheData({this.playlists = const [], this.hotSongs = const []});
  final List<PlaylistCard> playlists;
  final List<Song> hotSongs;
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
      if (playlists.isEmpty && hot.isEmpty) return null;
      return HomeCacheData(playlists: playlists, hotSongs: hot);
    } catch (e) {
      debugPrint('[HomeCache] 读取失败（按无缓存继续）：$e');
      return null;
    }
  }

  Future<void> save(List<PlaylistCard> playlists, List<Song> hotSongs) async {
    try {
      final f = await _file();
      await atomicWriteString(
        f,
        jsonEncode({
          'version': 1,
          'playlists': [for (final p in playlists) p.toJson()],
          'hotSongs': [for (final s in hotSongs) s.toJson()],
        }),
      );
    } catch (e) {
      debugPrint('[HomeCache] 保存失败：$e');
    }
  }
}
