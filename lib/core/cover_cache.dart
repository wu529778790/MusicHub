/// 封面 URL 缓存 —— 行里没带 cover 时按源现取一次，进程内缓存。
///
/// 取不到（付费/超时）缓存空串，避免每次重绘都打接口；UI 拿空串画占位底。
library;

import 'song.dart';
import 'sources/http_session.dart';
import 'sources/registry.dart';

class CoverCache {
  CoverCache(this._session);

  final HttpSession _session;
  final Map<String, Future<String>> _cache = {};

  Future<String> urlOf(Song song) {
    if (song.cover.isNotEmpty) return Future.value(_https(song.cover));
    return _cache.putIfAbsent(
        '${song.src}/${song.id}', () => _fetch(song));
  }

  Future<String> _fetch(Song song) async {
    final src = sourceById(song.src);
    if (src == null) return '';
    try {
      final u = await src
          .cover(_session, song)
          .timeout(const Duration(seconds: 8));
      return _https(u);
    } catch (_) {
      return '';
    }
  }

  /// 部分源封面是 http 直链（Android 默认禁明文），统一升 https。
  static String _https(String u) =>
      u.startsWith('http://') ? 'https://${u.substring(7)}' : u;
}
