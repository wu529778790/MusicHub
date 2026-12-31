/// 封面 URL 缓存 —— 行里没带 cover 时按源现取一次，进程内缓存。
///
/// 取不到（付费/超时）负缓存 5 分钟，期内不再打接口（UI 画占位底），
/// 过期后允许重试——网络抖动导致的取不到不该让封面缺席整个会话。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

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
  CoverCache(this._session, {Future<Directory> Function()? dir})
      : _dir = dir ?? getTemporaryDirectory;

  final HttpSession _session;
  final Future<Directory> Function() _dir;
  final Map<String, Future<String>> _cache = {};

  /// 负缓存（取到空串）记录时间，TTL 过后清掉重试。
  final Map<String, DateTime> _negAt = {};
  static const _negTtl = Duration(minutes: 5);

  // ---- 封面图字节（CoverImage 用）----
  final Map<String, Future<Uint8List?>> _bytes = {};
  final Map<String, DateTime> _bytesFailAt = {};
  static const _maxBytesCache = 160;

  // ---- 磁盘缓存（冷启动/离线免重新下载）----
  static const int _maxDiskFiles = 400;
  Future<Directory>? _cacheDirFuture;
  int _diskWrites = 0;

  Future<Directory> _cacheDir() {
    return _cacheDirFuture ??= () async {
      final base = await _dir();
      final d = Directory(
          '${base.path}${Platform.pathSeparator}musichub_cover_cache');
      if (!await d.exists()) await d.create(recursive: true);
      return d;
    }();
  }

  Future<File> _diskFile(String url) async {
    final dir = await _cacheDir();
    final name = sha1.convert(utf8.encode(url)).toString();
    return File('${dir.path}${Platform.pathSeparator}$name.img');
  }

  Future<Uint8List?> _readDisk(String url) async {
    try {
      final f = await _diskFile(url);
      if (!await f.exists()) return null;
      final b = await f.readAsBytes();
      if (b.isEmpty) return null;
      return b;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeDisk(String url, Uint8List bytes) async {
    try {
      final f = await _diskFile(url);
      await f.writeAsBytes(bytes, flush: false);
      _diskWrites++;
      if (_diskWrites % 20 == 0) await _pruneDisk();
    } catch (_) {}
  }

  /// 磁盘上限：超过 [_maxDiskFiles] 按最后修改时间淘汰最旧的（放到后台做）。
  Future<void> _pruneDisk() async {
    try {
      final dir = await _cacheDir();
      final files = <File>[];
      await for (final e in dir.list(followLinks: false)) {
        if (e is File && e.path.endsWith('.img')) files.add(e);
      }
      if (files.length <= _maxDiskFiles) return;
      final stats = <(File, DateTime)>[];
      for (final f in files) {
        try {
          stats.add((f, (await f.stat()).modified));
        } catch (_) {}
      }
      stats.sort((a, b) => a.$2.compareTo(b.$2));
      final drop = stats.length - _maxDiskFiles;
      for (var i = 0; i < drop; i++) {
        try {
          await stats[i].$1.delete();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('[CoverCache] 清理磁盘缓存失败：$e');
    }
  }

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
    final future = _fetchWithDisk(raw, url);
    _bytes[url] = future;
    return future;
  }

  /// 先看磁盘（命中免网络），没有才走网络并顺手写盘。
  Future<Uint8List?> _fetchWithDisk(String raw, String url) async {
    final fromDisk = await _readDisk(url);
    if (fromDisk != null) return fromDisk;
    final b = await _fetchBytes(raw);
    if (b == null) {
      _bytesFailAt[url] = DateTime.now();
      return null;
    }
    unawaited(_writeDisk(url, b));
    return b;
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
