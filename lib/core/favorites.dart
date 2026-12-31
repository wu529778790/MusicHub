/// 收藏夹 —— 本地 JSON 持久化（应用文档目录 musichub_favorites.json）。
///
/// 按源+歌曲 id 记 key，整首歌的元数据一起存（离线列表可完整展示/播放重搜）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';
import 'song.dart';

class FavoritesStore extends ChangeNotifier {
  final Map<String, Song> _byKey = {};
  bool loaded = false;

  static String keyOf(Song s) => '${s.src}/${s.id}';

  bool isFav(Song s) => _byKey.containsKey(keyOf(s));

  /// 插入序（收藏先后），UI 直接按这个展示。
  List<Song> get songs => _byKey.values.toList(growable: false);

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List<dynamic>;
        for (final e in list) {
          if (e is Map) {
            final s = Song.fromJson(e.cast<String, dynamic>());
            _byKey.putIfAbsent(keyOf(s), () => s);
          }
        }
      }
    } catch (e) {
      debugPrint('[Favorites] 读取失败（按空收藏继续）：$e');
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> toggle(Song s) async {
    final removed = _byKey.remove(keyOf(s)) != null;
    if (!removed) _byKey[keyOf(s)] = s;
    notifyListeners();
    await _save();
  }

  Future<File> _file() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}musichub_favorites.json');
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await atomicWriteString(
          f, jsonEncode([for (final s in _byKey.values) s.toJson()]));
    } catch (e) {
      debugPrint('[Favorites] 保存失败：$e');
    }
  }
}
