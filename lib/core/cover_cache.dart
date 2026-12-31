/// 封面 URL 缓存 —— 行里没带 cover 时按源现取一次，进程内缓存。
///
/// 取不到（付费/超时）负缓存 5 分钟，期内不再打接口（UI 画占位底），
/// 过期后允许重试——网络抖动导致的取不到不该让封面缺席整个会话。
library;

import 'song.dart';
import 'sources/http_session.dart';
import 'sources/registry.dart';

class CoverCache {
  CoverCache(this._session);

  final HttpSession _session;
  final Map<String, Future<String>> _cache = {};

  /// 负缓存（取到空串）记录时间，TTL 过后清掉重试。
  final Map<String, DateTime> _negAt = {};
  static const _negTtl = Duration(minutes: 5);

  Future<String> urlOf(Song song) {
    if (song.cover.isNotEmpty) return Future.value(_https(song.cover));
    final key = '${song.src}/${song.id}';
    final neg = _negAt[key];
    if (neg != null) {
      if (DateTime.now().difference(neg) < _negTtl) {
        return _cache.putIfAbsent(key, () => Future.value(''));
      }
      // 负缓存过期：允许重试（覆盖抖动场景）。
      _negAt.remove(key);
      _cache.remove(key);
    }
    return _cache.putIfAbsent(key, () async {
      final u = await _fetch(song);
      if (u.isEmpty) _negAt[key] = DateTime.now();
      return u;
    });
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
