/// 酷狗音乐源（免签名三档 + Res 母带 + CDN key）。
///
/// 实测要点（别丢）：
///   · `id` 就是音频 hash（取链与歌词都只认它），**大小写敏感**（CDN 用它算 key）；
///   · 移动端搜索一次给三档（hash/filesize、320hash/320filesize、sqhash/sqfilesize），
///     列表体积与可下性不用额外请求；免费翻唱能直接给 flac；
///   · Res 母带档只在 Web 搜索接口里 ⇒ 搜完再发一次 Web 请求按 hash 对齐升级；
///   · CDN 直链字段叫 mp3Url（数组），status=2 = 付费无权限；
///   · CDN key = md5(hash + "kgcloudv2")。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart' as ch;

import '../song.dart';
import 'http_session.dart';
import 'registry.dart';
import 'thirdparty.dart';

const String kKugouUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
const String _searchApi = 'https://mobilecdn.kugou.com/api/v3/search/song?';
const String _webSearchApi = 'https://songsearch.kugou.com/song_search_v2?';
const String _cdnApi = 'https://trackercdn.kugou.com/i/v2/';

const String _kgcloudSalt = 'kgcloudv2';

String kugouCdnKey(String hash) =>
    ch.md5.convert(utf8.encode('$hash$_kgcloudSalt')).toString();
String kugouCdnUrl(String hash) =>
    '$_cdnApi?cdnBackup=1&behavior=download&pid=1&cmd=21&appid=1001&hash=$hash&key=${kugouCdnKey(hash)}';

/// 某档是否"可下"：有 hash、有体积、且 pay/price/privilege 全为零。
bool tierOk(Map<dynamic, dynamic> s, String hashKey, String sizeKey,
    String payKey, String priceKey, String privKey) {
  return asStr(s[hashKey]).isNotEmpty &&
      asInt(s[sizeKey]) > 0 &&
      asInt(s[payKey]) == 0 &&
      asInt(s[priceKey]) == 0 &&
      asInt(s[privKey]) == 0;
}

/// Web 搜索响应 → { hash(大写): [ResFileHash(大写), ResFileSize] }。
/// 三档 hash 全建索引（行里的 id 可能是 SQ/320/128 任一档的 hash —— 实测坑）。
Map<String, (String, int)> parseWebRes(String body) {
  final out = <String, (String, int)>{};
  final lists = _webLists(body);
  if (lists == null) return out;
  for (final it in lists) {
    if (it is! Map) continue;
    final rh = asStr(it['ResFileHash']).toUpperCase();
    final rs = asInt(it['ResFileSize']);
    if (rh.isEmpty || rs <= 0) continue;
    final one = (rh, rs);
    for (final k in [
      asStr(it['FileHash']),
      asStr(it['HQFileHash']),
      asStr(it['SQFileHash']),
    ]) {
      final kk = k.toUpperCase();
      if (kk.isNotEmpty) out[kk] = one;
    }
  }
  return out;
}

/// Web 搜索响应 → { hash(大写): 480 档封面 URL }（只要 stdmusic 专辑图，歌手头像不收）。
Map<String, String> parseWebImages(String body) {
  final out = <String, String>{};
  final lists = _webLists(body);
  if (lists == null) return out;
  for (final it in lists) {
    if (it is! Map) continue;
    var img = asStr(it['Image']);
    if (img.isEmpty) img = asStr(it['AlbumImage']);
    if (img.isEmpty) continue;
    if (!img.contains('imge.kugou.com/stdmusic')) continue;
    img = img.replaceFirst('{size}', '480');
    for (final k in [
      asStr(it['FileHash']),
      asStr(it['HQFileHash']),
      asStr(it['SQFileHash']),
      asStr(it['ResFileHash']),
    ]) {
      final kk = k.toUpperCase();
      if (kk.isNotEmpty) out[kk] = img;
    }
  }
  return out;
}

List<dynamic>? _webLists(String body) {
  try {
    final root = jsonDecode(body);
    if (root is! Map || root['data'] is! Map) return null;
    final lists = (root['data'] as Map)['lists'];
    return lists is List ? lists : null;
  } catch (_) {
    return null;
  }
}

class KugouSource implements MusicSource {
  @override
  String get id => 'kugou';
  @override
  String get name => '酷狗';
  @override
  String get desc => '移动端搜索 + CDN 取链（免签名）；免费曲能给 flac，付费曲无直链';
  @override
  bool get canProbe => true;
  @override
  bool get probeAlways => false;
  @override
  int get searchTimeoutMs => 20000;
  @override
  int get probeTimeoutMs => 6000;

  @override
  Future<List<Song>> search(HttpSession c, String keyword, int limit) async {
    final rows = <Song>[];
    final resp = await c.get(
      '${_searchApi}format=json&keyword=${Uri.encodeComponent(keyword)}'
      '&page=1&pagesize=$limit&showtype=1',
      headers: {'User-Agent': kKugouUa, 'Accept': '*/*'},
      timeout: Duration(milliseconds: searchTimeoutMs),
    );
    if (!resp.ok) return rows;
    final root = jsonDecode(resp.body);
    if (root is! Map || root['data'] is! Map) return rows;
    final info = (root['data'] as Map)['info'];
    if (info is! List) return rows;

    for (final it in info) {
      if (it is! Map) continue;
      final s = it;
      final h128 = asStr(s['hash']);
      if (h128.isEmpty) continue;

      // 档位从高到低挑第一档"可下"的：flac(sq) → 320 → 128
      var id = '';
      var ext = '';
      var sizeb = 0;
      if (tierOk(s, 'sqhash', 'sqfilesize', 'pay_type_sq', 'price_sq', 'sqprivilege')) {
        id = asStr(s['sqhash']);
        ext = 'flac';
        sizeb = asInt(s['sqfilesize']);
      } else if (tierOk(s, '320hash', '320filesize', 'pay_type_320', 'price_320', '320privilege')) {
        id = asStr(s['320hash']);
        ext = 'mp3';
        sizeb = asInt(s['320filesize']);
      } else if (tierOk(s, 'hash', 'filesize', 'pay_type', 'price', 'privilege')) {
        id = h128;
        ext = 'mp3';
        sizeb = asInt(s['filesize']);
      } else {
        // 三档都不可下（付费曲）⇒ ext/体积留空 = 下不了；id 仍给 128 hash（点了如实报失败）
        id = h128;
      }
      rows.add(Song(
        id: id,
        name: asStr(s['songname']),
        artist: asStr(s['singername']),
        album: asStr(s['album_name']),
        duration: '${asInt(s['duration'])}',
        ext: ext,
        sizeText: fmtSize(sizeb),
        bytes: sizeb,
        src: 'kugou',
        cover: '',
      ));
    }

    // Res 母带档 + 封面：再发一次 Web 搜索（同关键词），按 hash 大写对齐。
    // 失败一律只是"保持三档"，绝不影响主结果。
    if (rows.isNotEmpty) {
      try {
        final wresp = await c.get(
          '${_webSearchApi}format=json&keyword=${Uri.encodeComponent(keyword)}'
          '&platform=WebFilter&page=1&pagesize=$limit',
          headers: {'User-Agent': kKugouUa, 'Accept': '*/*'},
          timeout: const Duration(seconds: 15),
        );
        if (wresp.ok) {
          _mergeRes(rows, parseWebRes(wresp.body));
          _mergeImages(rows, parseWebImages(wresp.body));
        }
      } catch (_) {}
    }
    return rows;
  }

  @override
  Future<Song> probe(HttpSession c, Song row) async {
    if (row.ext.isNotEmpty) return row; // 官方已给直链 ⇒ 免费曲不动
    final tp = await resolve(c, 'kugou', row.id);
    if (tp == null) return row;
    return Song(
      id: row.id,
      name: row.name,
      artist: row.artist,
      album: row.album,
      duration: row.duration,
      ext: tp.ext,
      sizeText: tp.bytes > 0 ? fmtSize(tp.bytes) : row.sizeText,
      bytes: tp.bytes > 0 ? tp.bytes : row.bytes,
      src: row.src,
      url: tp.url,
      cover: row.cover,
    );
  }

  @override
  Future<String> direct(HttpSession c, String songId) async {
    if (songId.isEmpty) return '';
    try {
      final resp = await c.get(kugouCdnUrl(songId),
          headers: {'User-Agent': kKugouUa, 'Accept': '*/*'},
          timeout: const Duration(seconds: 10));
      if (!resp.ok) return '';
      final d = jsonDecode(resp.body);
      if (d is! Map) return '';
      // status: 1 = 可以；2 = 付费/无权限
      if (asInt(d['status'], -1) != 1) return '';
      final urls = d['mp3Url']; // 直链在 mp3Url（数组：主链 + 备用 CDN）
      if (urls is! List) return '';
      for (final u in urls) {
        final s = asStr(u);
        if (s.isNotEmpty) return s;
      }
    } catch (_) {}
    return '';
  }

  @override
  Future<String> cover(HttpSession c, Song job) async {
    if (job.cover.isNotEmpty) return job.cover;
    // 下载时兜底：按 hash 查歌曲信息的 album_img
    try {
      final resp = await c.get(
          'http://m.kugou.com/app/i/getSongInfo.php?cmd=playInfo&hash=${Uri.encodeComponent(job.id)}',
          headers: {'User-Agent': kKugouUa, 'Accept': '*/*'},
          timeout: const Duration(seconds: 10));
      if (!resp.ok) return '';
      final d = jsonDecode(resp.body);
      if (d is! Map) return '';
      final img = asStr(d['album_img']);
      if (img.isEmpty || !img.contains('imge.kugou.com/stdmusic')) return '';
      return img.replaceFirst('{size}', '480');
    } catch (_) {
      return '';
    }
  }

  @override
  Future<String> lyric(HttpSession c, Song job, String mode) async {
    // 引入歌词模块避免循环依赖放这里实现（kugou_lyric 两步：krcs 搜索 → download base64）
    final text = await fetchKugouLyric(c, job.id, job.name, job.artist, job.duration);
    return text;
  }
}

/// Res 母带合并：只升"已判可下"的行，且只在母带更大时替换（防档位倒挂）。
void _mergeRes(List<Song> rows, Map<String, (String, int)> webmap) {
  if (webmap.isEmpty) return;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (row.ext.isEmpty || row.bytes <= 0) continue;
    final one = webmap[row.id.toUpperCase()];
    if (one == null || one.$2 <= row.bytes) continue;
    rows[i] = Song(
      id: one.$1, // ResFileHash（大写，大小写敏感原样存）
      name: row.name,
      artist: row.artist,
      album: row.album,
      duration: row.duration,
      ext: 'flac',
      sizeText: fmtSize(one.$2),
      bytes: one.$2,
      src: row.src,
      url: '', // 直链要重取（旧的是 SQ 的链）
      cover: row.cover,
    );
  }
}

void _mergeImages(List<Song> rows, Map<String, String> imgmap) {
  if (imgmap.isEmpty) return;
  for (var i = 0; i < rows.length; i++) {
    final u = imgmap[rows[i].id.toUpperCase()];
    if (u != null && u.isNotEmpty) {
      final row = rows[i];
      rows[i] = Song(
        id: row.id, name: row.name, artist: row.artist, album: row.album,
        duration: row.duration, ext: row.ext, sizeText: row.sizeText,
        bytes: row.bytes, src: row.src, url: row.url, cover: u,
      );
    }
  }
}

/// 酷狗歌词两步：krcs 搜索（keyword+duration 命中更准）→ download（content 是 base64）。
Future<String> fetchKugouLyric(HttpSession c, String hash, String name,
    String artist, String durationSec) async {
  if (hash.isEmpty) return '';
  try {
    final q1 = 'ver=1&man=yes&client=mobi'
        '&keyword=${Uri.encodeComponent('$name - $artist')}'
        '&duration=${Uri.encodeComponent(durationSec)}&hash=${Uri.encodeComponent(hash)}';
    final r1 = await c.get('https://krcs.kugou.com/search?$q1',
        headers: {'User-Agent': kKugouUa, 'Accept': '*/*'},
        timeout: const Duration(seconds: 15));
    if (!r1.ok) return '';
    final j1 = jsonDecode(r1.body);
    if (j1 is! Map || j1['candidates'] is! List) return '';
    String lid = '';
    String akey = '';
    for (final cd in j1['candidates'] as List) {
      if (cd is! Map) continue;
      lid = '${asInt(cd['id'])}'; // 取第一个候选（实测即目标曲）
      akey = asStr(cd['accesskey']);
      break;
    }
    if (lid.isEmpty || akey.isEmpty) return '';
    final r2 = await c.get(
        'https://lyrics.kugou.com/download?ver=1&client=pc&id=$lid&accesskey=$akey&fmt=lrc&charset=utf8',
        headers: {'User-Agent': kKugouUa, 'Accept': '*/*'},
        timeout: const Duration(seconds: 15));
    if (!r2.ok) return '';
    final j2 = jsonDecode(r2.body);
    if (j2 is! Map || asInt(j2['status'], -1) != 200) return '';
    final b64 = asStr(j2['content']);
    if (b64.isEmpty) return '';
    final lrc = utf8.decode(base64.decode(b64), allowMalformed: true);
    return lrc.length > 16 ? lrc : ''; // 空内容/占位词（"无歌词"）都当没有
  } catch (_) {
    return '';
  }
}
