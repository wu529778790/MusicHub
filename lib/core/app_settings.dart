/// 应用设置 —— 本地 JSON 持久化（应用文档目录 musichub_settings.json）。
///
/// 目前只有文件命名顺序：'name_artist'（歌名 - 歌手，默认）或 'artist_name'
/// （歌手 - 歌名）。脏值/坏文件一律回落默认，不阻断启动。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';

class AppSettings extends ChangeNotifier {
  AppSettings({Future<Directory> Function()? dir})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dir;
  bool loaded = false;

  static const String namingNameArtist = 'name_artist';
  static const String namingArtistName = 'artist_name';
  static const List<String> namingOrders = [namingNameArtist, namingArtistName];

  String _namingOrder = namingNameArtist;

  /// 下载文件命名顺序；保证只会是 [namingOrders] 之一。
  String get namingOrder => _namingOrder;

  Future<File> _file() async {
    final docs = await _dir();
    return File('${docs.path}${Platform.pathSeparator}musichub_settings.json');
  }

  Future<void> load() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final raw = jsonDecode(await f.readAsString());
        if (raw is Map) {
          final v = raw['namingOrder'];
          if (v is String && namingOrders.contains(v)) {
            _namingOrder = v;
          }
        }
      }
    } catch (e) {
      debugPrint('[AppSettings] 读取失败（按默认设置继续）：$e');
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> setNamingOrder(String order) async {
    if (!namingOrders.contains(order) || order == _namingOrder) return;
    _namingOrder = order;
    notifyListeners();
    try {
      final f = await _file();
      await atomicWriteString(
          f, jsonEncode({'version': 1, 'namingOrder': _namingOrder}));
    } catch (e) {
      debugPrint('[AppSettings] 保存失败：$e');
    }
  }

  /// 展示文案。
  static String namingOrderLabel(String order) =>
      order == namingArtistName ? '歌手 - 歌名' : '歌名 - 歌手';
}
