/// HTTP 源协议客户端（docs/源协议草案.md v0.2）——壳子唯一内置的取数通道。
///
/// 口径（docs/源协议草案.md v0.2 · 2026-12-29 定稿）：
///   · 基址/响应里的 url / cover 只收 http:// https://（httpUrlOk 白名单）；
///   · /info 超时 3s；超时值钳位 1s..120s（脏值回落默认）；
///   · id 命名空间 = `remote:<base>:<id>`，接口请求里的 src 传服务端自报 id；
///   · 错误语义：search 显式抛错（界面要能报"源服务挂了"），
///     probe/direct/cover/lyric 静默降级返回空（不阻塞主流程）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'song.dart';

// ==================== 纯函数（离线可测）====================

/// 只允许 http/https 且不含空白/控制字符（file:// javascript: 本地路径一律拒绝）。
bool httpUrlOk(String u) {
  final t = u.trim().toLowerCase();
  if (!t.startsWith('http://') && !t.startsWith('https://')) return false;
  for (final code in t.codeUnits) {
    if (code <= 32 || code == 127) return false;
  }
  return true;
}

/// 基址规整：去首尾空白 + 去尾部斜杠；不合法返回 ''（调用方跳过该源）。
String remoteBase(String u) {
  var s = u.trim();
  if (!httpUrlOk(s)) return '';
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// 源 id 命名空间：避免与内置源/另一台服务撞车。
String remoteNsid(String base, String sid) =>
    'remote:${remoteBase(base)}:$sid';

/// 超时钳位：<=0 回落默认，1s..120s。
int clampTimeoutMs(int v, int dflt) {
  if (v <= 0) return dflt;
  if (v < 1000) return 1000;
  if (v > 120000) return 120000;
  return v;
}

// ==================== 数据 ====================

/// /info 里的一条源描述（能力位语义与内置 MusicSource 一致）。
class RemoteSourceInfo {
  final String id;
  final String name;
  final String desc;
  final bool enabled;
  final bool canProbe;
  final bool probeAlways;
  final int searchTimeoutMs;
  final int probeTimeoutMs;

  const RemoteSourceInfo({
    required this.id,
    this.name = '',
    this.desc = '远程源',
    this.enabled = true,
    this.canProbe = true,
    this.probeAlways = false,
    this.searchTimeoutMs = 20000,
    this.probeTimeoutMs = 6000,
  });

  factory RemoteSourceInfo.fromJson(Map<String, dynamic> j) =>
      RemoteSourceInfo(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        desc: (j['desc'] ?? '远程源').toString(),
        enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
        canProbe: j['can_probe'] is bool ? j['can_probe'] as bool : true,
        probeAlways:
            j['probe_always'] is bool ? j['probe_always'] as bool : false,
        searchTimeoutMs:
            clampTimeoutMs(_int(j['search_timeout_ms'], 20000), 20000),
        probeTimeoutMs: clampTimeoutMs(_int(j['probe_timeout_ms'], 6000), 6000),
      );

  static int _int(dynamic v, int dflt) =>
      v is int ? v : int.tryParse('$v') ?? dflt;
}

/// 歌词文本（lrc = 可直接落盘的文本；lrcx = 逐字时间标签旁车）。
class LyricResult {
  final String lrc;
  final String lrcx;
  const LyricResult({this.lrc = '', this.lrcx = ''});
  bool get isEmpty => lrc.isEmpty && lrcx.isEmpty;
}

class SourceException implements Exception {
  final String message;
  SourceException(this.message);
  @override
  String toString() => message;
}

// ==================== 客户端 ====================

class SourceClient {
  final String base;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10);

  SourceClient(String rawBase) : base = remoteBase(rawBase) {
    if (base.isEmpty) {
      throw ArgumentError('源服务地址不合法（只收 http/https）：$rawBase');
    }
  }

  Map<String, String> get _headers =>
      {'Accept': 'application/json', 'User-Agent': 'MusicHub'};

  /// GET /info —— 源清单与能力位。启动加载用；失败由调用方决定跳过。
  Future<List<RemoteSourceInfo>> fetchInfo(
      {Duration timeout = const Duration(seconds: 3)}) async {
    return parseInfo(base, await _get('/info', timeout));
  }

  /// GET /search —— 显式抛错（网络异常/非 2xx/非 JSON 对象），由上层报到界面。
  Future<List<Song>> search(String src, String kw, {int limit = 30}) async {
    final body = await _get(
      '/search?src=${Uri.encodeQueryComponent(src)}'
      '&kw=${Uri.encodeQueryComponent(kw)}&limit=$limit',
      const Duration(seconds: 20),
    );
    final root = _decodeObject(body);
    final rows = root['rows'];
    final out = <Song>[];
    if (rows is List) {
      for (final it in rows) {
        if (it is Map<String, dynamic>) {
          final s = Song.fromJson(it);
          if (s.id.isNotEmpty) out.add(_sanitize(s));
        }
      }
    }
    return out;
  }

  /// POST /probe —— 补直链/体积；失败原样返回。空字段与 bytes=0 不覆盖原值。
  Future<Song> probe(String src, Song row) async {
    try {
      final req = await _open('POST', '/probe');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'src': src,
        'rows': [row.toJson()],
      }));
      final res = await req.close().timeout(const Duration(seconds: 6));
      if (res.statusCode != HttpStatus.ok) return row;
      final root =
          _decodeObject(await utf8.decodeStream(res).timeout(const Duration(seconds: 6)));
      final rows = root['rows'];
      if (rows is List && rows.isNotEmpty && rows.first is Map<String, dynamic>) {
        return _mergeProbe(row, Song.fromJson(rows.first as Map<String, dynamic>));
      }
      return row;
    } catch (_) {
      return row;
    }
  }

  /// GET /direct —— 现取直链；拿不到返回 ''。
  Future<String> direct(String src, String id) async {
    final u = await _stringField('/direct?src=$src&id=${Uri.encodeQueryComponent(id)}', 'url');
    return httpUrlOk(u) ? u : '';
  }

  /// GET /cover —— 封面 URL；行里已带封面时上层不调用本端点。
  Future<String> cover(String src, String id) async {
    final u = await _stringField('/cover?src=$src&id=${Uri.encodeQueryComponent(id)}', 'url');
    return httpUrlOk(u) ? u : '';
  }

  /// GET /lyric —— {lrc, lrcx}；落盘留在壳子侧（含 .lrcx 旁车）。
  Future<LyricResult> lyric(String src, String id,
      {String mode = 'both'}) async {
    try {
      final body = await _get(
        '/lyric?src=$src&id=${Uri.encodeQueryComponent(id)}&mode=$mode',
        const Duration(seconds: 15),
      );
      final root = _decodeObject(body);
      return LyricResult(
        lrc: (root['lrc'] ?? '').toString().trim(),
        lrcx: (root['lrcx'] ?? '').toString().trim(),
      );
    } catch (_) {
      return const LyricResult();
    }
  }

  void close() => _http.close(force: true);

  // ---------- 内部 ----------

  Future<String> _get(String pathAndQuery, Duration timeout) async {
    final req = await _open('GET', pathAndQuery);
    final res = await req.close().timeout(timeout);
    final body = await utf8.decodeStream(res).timeout(timeout);
    if (res.statusCode != HttpStatus.ok) {
      throw SourceException('源服务返回 HTTP ${res.statusCode}');
    }
    return body;
  }

  Future<String> _stringField(String pathAndQuery, String field) async {
    try {
      final root = _decodeObject(await _get(pathAndQuery, const Duration(seconds: 6)));
      return (root[field] ?? '').toString().trim();
    } catch (_) {
      return '';
    }
  }

  Future<HttpClientRequest> _open(String method, String pathAndQuery) async {
    try {
      final req = await _http.openUrl(method, Uri.parse('$base$pathAndQuery'));
      _headers.forEach(req.headers.set);
      return req;
    } catch (e) {
      throw SourceException('无法连接源服务：$e');
    }
  }

  Map<String, dynamic> _decodeObject(String body) {
    final root = jsonDecode(body);
    if (root is! Map<String, dynamic>) {
      throw SourceException('源服务返回的不是 JSON 对象');
    }
    return root;
  }

  Song _sanitize(Song s) => Song(
        id: s.id,
        name: s.name,
        artist: s.artist,
        album: s.album,
        duration: s.duration,
        ext: s.ext,
        sizeText: s.sizeText,
        bytes: s.bytes,
        src: s.src,
        url: httpUrlOk(s.url) ? s.url : '',
        cover: httpUrlOk(s.cover) ? s.cover : '',
      );

  Song _mergeProbe(Song old, Song fresh) => old.copyWith(
        url: fresh.url.isNotEmpty ? fresh.url : null,
        ext: fresh.ext.isNotEmpty ? fresh.ext : null,
        bytes: fresh.bytes > 0 ? fresh.bytes : null,
      );
}

// ==================== /info 解析（纯函数，供离线测试）====================

/// /info 响应体 → 源列表；坏 JSON / 缺 id 的条目跳过，不抛。
List<RemoteSourceInfo> parseInfo(String base, String body) {
  final out = <RemoteSourceInfo>[];
  if (remoteBase(base).isEmpty) return out;
  final dynamic root;
  try {
    root = jsonDecode(body);
  } catch (_) {
    return out;
  }
  if (root is! Map<String, dynamic>) return out;
  final sources = root['sources'];
  if (sources is! List) return out;
  for (final it in sources) {
    if (it is Map<String, dynamic>) {
      final info = RemoteSourceInfo.fromJson(it);
      if (info.id.isNotEmpty) out.add(info);
    }
  }
  return out;
}
