/// 封面 URL 缓存 —— 行里没带 cover 时按源现取一次，进程内缓存。
///
/// 取不到（付费/超时）负缓存 5 分钟，期内不再打接口（UI 画占位底），
/// 过期后允许重试——网络抖动导致的取不到不该让封面缺席整个会话。
library;

import 'dart:typed_data';

import 'song.dart';
import 'sources/http_session.dart';
import 'sources/registry.dart';

/// 封面图请求头：网易 CDN 对 Dart 默认 UA 直接回 403（实测 p1.music.126.net
/// Dart/3.11 → 403，浏览器 UA → 200）。
const Map<String, String> kCoverHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36',
};

class CoverCache {
  CoverCache(this._session);

  final HttpSession _session;
  final Map<String, Future<String>> _cache = {};

  /// 负缓存（取到空串）记录时间，TTL 过后清掉重试。
  final Map<String, DateTime> _negAt = {};
  static const _negTtl = Duration(minutes: 5);

  // ---- 封面图字节（CoverImage 用）----
  final Map<String, Future<Uint8List?>> _bytes = {};
  final Map<String, DateTime> _bytesFailAt = {};
  static const _maxBytesCache = 160;

  /// 取封面图原始字节（带内存 LRU 缓存 + 失败负缓存）。
  Future<Uint8List?> bytesOf(String raw) {
    final url = _https(raw);
    if (url.isEmpty) return Future.value(null);
    final failAt = _bytesFailAt[url];
    if (failAt != null) {
      if (DateTime.now().difference(failAt) < _negTtl) {
        return Future.value(null);
      }
      _bytesFailAt.remove(url);
      _bytes.remove(url);
    }
    // 命中就挪到队尾（最近使用）。
    final hit = _bytes.remove(url);
    if (hit != null) {
      _bytes[url] = hit;
      return hit;
    }
    // 容量满了只淘汰最久未用的一张，不整批清空——整批清空会让长列表滚动
    // 时整屏封面重新请求、闪烁。
    while (_bytes.length >= _maxBytesCache) {
      _bytes.remove(_bytes.keys.first);
    }
    final future = _fetchBytes(raw).then((b) {
      if (b == null) _bytesFailAt[url] = DateTime.now();
      return b;
    });
    _bytes[url] = future;
    return future;
  }

  Future<Uint8List?> _fetchBytes(String raw) async {
    final candidates = [
      _https(raw),
      if (raw.startsWith('http://')) raw, // https 升级失败回退原链接
    ];
    for (final u in candidates) {
      try {
        final r = await _session.get(u,
            headers: kCoverHeaders,
            timeout: const Duration(seconds: 10));
        if (r.ok && r.bodyBytes.isNotEmpty) return r.bodyBytes;
      } catch (_) {}
    }
    return null;
  }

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
