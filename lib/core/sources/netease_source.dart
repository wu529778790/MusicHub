/// 网易云音乐源 —— 旧版 netease_core.leno 的移植。
///
/// 实测口径（别丢）：
///   · 搜索用老路径 /weapi/search/get（新版 cloudsearch 回 50000005）；
///   · 必须带 Referer: https://music.163.com/；base64 '+' 必须转义 %2B；
///   · 未登录拿不到 flac（请求 lossless 会被降级 320k）⇒ 统一按 exhigh 请求；
///   · 批量取直链响应顺序与请求不一致 ⇒ 按 id 归位；
///   · 无损全部来自第三方聚合（probe 阶段升 flac）。
library;

import 'dart:convert';

import '../crypto/netease_weapi.dart';
import '../song.dart';
import 'http_session.dart';
import 'netease_lyric.dart';
import 'registry.dart';
import 'thirdparty.dart';

const String kNeteaseUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
const String _base = 'https://music.163.com';
const String _level = 'exhigh'; // standard=128k / exhigh=320k

/// 网易封面统一 `?param=500y500` 档（原图常是 1.9MB PNG，500 档 ~50-500KB）。
String coverWithSize(String pic, int size) {
  if (pic.isEmpty) return '';
  var n = size < 64 ? 64 : size;
  final q = pic.indexOf('?');
  final base = q >= 0 ? pic.substring(0, q) : pic;
  return '$base?param=${n}y$n';
}

Map<String, String> _parseBatchCovers(String body) {
  final out = <String, String>{};
  try {
    final root = jsonDecode(body);
    if (root is! Map || root['songs'] is! List) return out;
    for (final it in root['songs'] as List) {
      if (it is! Map) continue;
      final sid = '${asInt(it['id'])}';
      var pic = asStr(((it['al'] as Map?)?['picUrl']));
      if (pic.isEmpty) pic = asStr(((it['album'] as Map?)?['picUrl']));
      if (sid != '0' && pic.isNotEmpty) out[sid] = coverWithSize(pic, 500);
    }
  } catch (_) {}
  return out;
}

/// 批量查歌曲详情 → { id: 500 档封面 }（免 weapi 加密的公开接口）。
Future<Map<String, String>> batchCovers(HttpSession c, List<String> ids) async {
  if (ids.isEmpty) return {};
  final cj = ids.map((i) => '{"id":$i}').join(',');
  try {
    final resp = await c.get(
        '$_base/api/v3/song/detail?c=${Uri.encodeComponent('[$cj]')}',
        headers: {'User-Agent': kNeteaseUa, 'Accept': '*/*'},
        timeout: const Duration(seconds: 15));
    if (!resp.ok) return {};
    return _parseBatchCovers(resp.body);
  } catch (_) {
    return {};
  }
}

Map<String, int> _parseBatchSizes(String body) {
  final out = <String, int>{};
  try {
    final root = jsonDecode(body);
    if (root is! Map || root['data'] is! List) return out;
    for (final it in root['data'] as List) {
      if (it is! Map) continue;
      final sid = '${asInt(it['id'])}';
      final sz = asInt(it['size']);
      if (sid != '0' && sz > 0) out[sid] = sz;
    }
  } catch (_) {}
  return out;
}

/// 一次批量取直链 ⇒ 体积/可下性全回来。
Future<Map<String, int>> batchSizes(HttpSession c, List<String> ids) async {
  if (ids.isEmpty) return {};
  final payload =
      '{"ids":"[${ids.join(',')}]", "level":"$_level", "encodeType":"mp3"}'
          .replaceAll(', "level"', ',"level"');
  try {
    final resp = await c.post('$_base/weapi/song/enhance/player/url/v1?csrf_token=',
        weapiBody(payload),
        headers: {
          'User-Agent': kNeteaseUa,
          'Referer': '$_base/',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        timeout: const Duration(seconds: 20));
    if (!resp.ok) return {};
    return _parseBatchSizes(resp.body);
  } catch (_) {
    return {};
  }
}

Song? parseNeteaseSong(Map<String, dynamic> d) {
  final sid = '${asInt(d['id'])}';
  if (sid == '0' || sid.isEmpty) return null;
  // 歌手：artists[]（老 schema）或 ar[]（新 schema）都认
  var ars = d['artists'];
  ars ??= d['ar'];
  final artist = <String>[];
  if (ars is List) {
    for (final a in ars) {
      if (a is Map) artist.add(asStr(a['name']));
    }
  }
  var al = d['album'];
  al ??= d['al'];
  final album = al is Map ? asStr(al['name']) : '';
  // 时长：老 duration / 新 dt，都是毫秒
  var ms = asInt(d['duration']);
  if (ms == 0) ms = asInt(d['dt']);
  return Song(
    id: sid,
    name: asStr(d['name']),
    artist: artist.join('/'),
    album: album,
    duration: '${ms ~/ 1000}',
    src: 'netease',
  );
}

class NeteaseSource implements MusicSource {
  @override
  String get id => 'netease';
  @override
  String get name => '网易云';
  @override
  String get desc => 'weapi（AES×2 + RSA）；未登录只有 320k mp3，付费曲无直链';
  @override
  bool get canProbe => true;
  @override
  bool get probeAlways => true; // 官方未登录只给 320k ⇒ 有体积也探一次第三方升无损
  @override
  int get searchTimeoutMs => 20000;
  @override
  int get probeTimeoutMs => 6000;

  Map<String, String> get _headers => {
        'User-Agent': kNeteaseUa,
        'Referer': '$_base/',
        'Content-Type': 'application/x-www-form-urlencoded',
      };

  @override
  Future<List<Song>> search(HttpSession c, String keyword, int limit) async {
    final rows = <Song>[];
    // jsons.encode 口径：keyword 必须全转义（jsonEncode 就是）
    final payload =
        '{"s":${jsonEncode(keyword)},"type":"1","limit":"$limit","offset":"0"}';
    try {
      final resp = await c.post('$_base/weapi/search/get?csrf_token=',
          weapiBody(payload),
          headers: _headers,
          timeout: Duration(milliseconds: searchTimeoutMs));
      if (!resp.ok) return rows;
      final root = jsonDecode(resp.body);
      if (root is! Map || asInt(root['code'], -1) != 200) return rows;
      final songs = ((root['result'] as Map?)?['songs']);
      if (songs is! List) return rows;
      final ids = <String>[];
      for (final it in songs) {
        if (it is! Map<String, dynamic>) continue;
        final s = parseNeteaseSong(it);
        if (s != null) {
          rows.add(s);
          ids.add(s.id);
        }
      }
      if (rows.isEmpty) return rows;
      // 封面：老搜索只给 picId ⇒ 批量查公开详情（顺序不保证，按 id 归位）
      final covers = await batchCovers(c, ids);
      // 一次批量取直链 ⇒ 体积/可下性全回来
      final sizes = await batchSizes(c, ids);
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i];
        final sz = sizes[row.id] ?? 0;
        final cov = covers[row.id] ?? '';
        if (sz <= 0 && cov.isEmpty) continue;
        rows[i] = Song(
          id: row.id, name: row.name, artist: row.artist, album: row.album,
          duration: row.duration,
          ext: sz > 0 ? 'mp3' : '', // 未登录只给 mp3
          sizeText: sz > 0 ? fmtSize(sz) : row.sizeText,
          bytes: sz > 0 ? sz : row.bytes,
          src: row.src, url: row.url, cover: cov,
        );
      }
    } catch (_) {}
    return rows;
  }

  @override
  Future<Song> probe(HttpSession c, Song row) async {
    final tp = await resolve(c, 'netease', row.id);
    if (tp == null) return row;
    final tb = tp.bytes;
    // 已有官方 mp3 体积时：只有"升到 flac"或"体积更大"才覆盖（避免第三方回
    // exhigh mp3 时把官方 320k 的体积写小/写错）
    final cur = row.bytes;
    final curext = row.ext;
    if (cur > 0 && curext.isNotEmpty) {
      final upgrade = tp.ext == 'flac' && curext != 'flac';
      if (!upgrade && tb <= cur) return row;
    }
    return Song(
      id: row.id, name: row.name, artist: row.artist, album: row.album,
      duration: row.duration,
      ext: tp.ext,
      sizeText: tb > 0 ? fmtSize(tb) : row.sizeText,
      bytes: tb > 0 ? tb : row.bytes,
      src: row.src,
      url: tp.url, // 直链写进行里：第三方对游客每日限 3 首 ⇒ 下载时再取必失败
      cover: row.cover,
    );
  }

  @override
  Future<String> direct(HttpSession c, String songId) async {
    final payload =
        '{"ids":"[$songId]","level":"$_level","encodeType":"mp3"}';
    try {
      final resp = await c.post('$_base/weapi/song/enhance/player/url/v1?csrf_token=',
          weapiBody(payload),
          headers: _headers,
          timeout: const Duration(seconds: 15));
      if (!resp.ok) return '';
      final root = jsonDecode(resp.body);
      if (root is! Map || root['data'] is! List) return '';
      for (final it in root['data'] as List) {
        if (it is! Map) continue;
        // 只认 id 匹配的那条（顺序不保证）
        if ('${asInt(it['id'])}' != songId) continue;
        return asStr(it['url']);
      }
    } catch (_) {}
    return '';
  }

  @override
  Future<String> cover(HttpSession c, Song job) async {
    if (job.cover.isNotEmpty) return job.cover;
    final covers = await batchCovers(c, [job.id]);
    return covers[job.id] ?? '';
  }

  @override
  Future<String> lyric(HttpSession c, Song job, String mode) async {
    return fetchNeteaseLyric(c, job.id, mode);
  }
}
