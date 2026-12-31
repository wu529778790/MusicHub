/// 最近搜索 —— 本地 JSON 持久化（应用文档目录 musichub_recent.json）。
/// 去重置顶，最多留 10 条；首页「最近搜索」区直接展示，点击即搜。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';

class RecentSearches extends ChangeNotifier {
  List<String> _items = [];
  bool loaded = false;

  static const _max = 10;

  List<String> get items => List.unmodifiable(_items);

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final list = jsonDecode(await f.readAsString()) as List<dynamic>;
        _items = [
          for (final e in list)
            if (e is String && e.trim().isNotEmpty) e.trim()
        ];
      }
    } catch (e) {
      debugPrint('[RecentSearches] 读取失败（按空继续）：$e');
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> add(String kw) async {
    final k = kw.trim();
    if (k.isEmpty) return;
    _items
      ..remove(k)
      ..insert(0, k);
    if (_items.length > _max) _items = _items.sublist(0, _max);
    notifyListeners();
    await _save();
  }

  Future<void> clear() async {
    _items = [];
    notifyListeners();
    await _save();
  }

  Future<File> _file() async {
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}${Platform.pathSeparator}musichub_recent.json');
  }

  Future<void> _save() async {
    try {
      final f = await _file();
      await atomicWriteString(f, jsonEncode(_items));
    } catch (e) {
      debugPrint('[RecentSearches] 保存失败：$e');
    }
  }
}
