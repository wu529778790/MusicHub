/// 本地使用记忆 —— 搜索历史（musichub_search_history.json）与
/// 最近播放（musichub_recent_played.json）。
///
/// 两者都是小型最近使用列表：去重、最新在前、有上限，原子写落盘；
/// 读失败按空继续，不阻断启动。目录可注入（单测用临时目录）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';
import 'song.dart';

class SearchHistoryStore extends ChangeNotifier {
  SearchHistoryStore({Future<Directory> Function()? dir, this.maxItems = 12})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dir;
  final int maxItems;
  final List<String> _terms = [];
  bool loaded = false;

  /// 最新在前。
  List<String> get terms => List.unmodifiable(_terms);

  Future<File> _file() async {
    final docs = await _dir();
    return File(
        '${docs.path}${Platform.pathSeparator}musichub_search_history.json');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final raw = jsonDecode(await f.readAsString());
        if (raw is List) {
          for (final e in raw) {
            final t = e is String ? e.trim() : '';
            if (t.isEmpty || _terms.contains(t)) continue;
            _terms.add(t);
            if (_terms.length >= maxItems) break;
          }
        }
      }
    } catch (e) {
      debugPrint('[SearchHistory] 读取失败（按空历史继续）：$e');
    }
    loaded = true;
    notifyListeners();
  }

  /// 记录一次搜索：已有词挪到最前，超出上限丢最旧。
  Future<void> add(String raw) async {
    final term = raw.trim();
    if (term.isEmpty) return;
    _terms.remove(term);
    _terms.insert(0, term);
    while (_terms.length > maxItems) {
      _terms.removeLast();
    }
    notifyListeners();
    await _save();
  }

  Future<void> remove(String term) async {
    if (_terms.remove(term)) {
      notifyListeners();
      await _save();
    }
  }

  Future<void> clear() async {
    if (_terms.isEmpty) return;
    _terms.clear();
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await atomicWriteString(f, jsonEncode(_terms));
    } catch (e) {
      debugPrint('[SearchHistory] 保存失败：$e');
    }
  }
}

class RecentPlayedStore extends ChangeNotifier {
  RecentPlayedStore({Future<Directory> Function()? dir, this.maxItems = 30})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dir;
  final int maxItems;
  final List<Song> _songs = [];
  bool loaded = false;

  /// 最近播放，最新在前。
  List<Song> get songs => List.unmodifiable(_songs);

  static String _keyOf(Song s) => '${s.src}/${s.id}';

  Future<File> _file() async {
    final docs = await _dir();
    return File(
        '${docs.path}${Platform.pathSeparator}musichub_recent_played.json');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final raw = jsonDecode(await f.readAsString());
        if (raw is List) {
          final seen = <String>{};
          for (final e in raw) {
            if (e is! Map) continue;
            final s = Song.fromJson(e.cast<String, dynamic>());
            if (s.id.isEmpty || !seen.add(_keyOf(s))) continue;
            _songs.add(s);
            if (_songs.length >= maxItems) break;
          }
        }
      }
    } catch (e) {
      debugPrint('[RecentPlayed] 读取失败（按空记录继续）：$e');
    }
    loaded = true;
    notifyListeners();
  }

  /// 记一首（挪到最前 + 截断）；已经是第一条就不重复通知/写盘。
  Future<void> add(Song song) async {
    if (song.id.isEmpty) return;
    final key = _keyOf(song);
    if (_songs.isNotEmpty && _keyOf(_songs.first) == key) return;
    _songs.removeWhere((s) => _keyOf(s) == key);
    _songs.insert(0, song);
    while (_songs.length > maxItems) {
      _songs.removeLast();
    }
    notifyListeners();
    try {
      final f = await _file();
      await atomicWriteString(
          f, jsonEncode([for (final s in _songs) s.toJson()]));
    } catch (e) {
      debugPrint('[RecentPlayed] 保存失败：$e');
    }
  }

  Future<void> clear() async {
    if (_songs.isEmpty) return;
    _songs.clear();
    notifyListeners();
    try {
      final f = await _file();
      await atomicWriteString(f, '[]');
    } catch (e) {
      debugPrint('[RecentPlayed] 保存失败：$e');
    }
  }
}
