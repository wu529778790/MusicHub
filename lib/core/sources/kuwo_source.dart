/// 酷我音乐源（signed 4 通道 + DES 兜底 + 直链魔数校验）。
///
/// 取直链三级：官方 nmobi signed（4 条 client source 依次试）→ 旧 DES 接口兜底 →
/// 第三方聚合（nxinxz → haitangw）。
/// 直链必须**实测**（Range 0-63 看魔数 + Content-Range 总长）：酷我对受限曲会回
/// code=200 的提示音（~15KB）或降档 mp3/aac，只信 JSON 元数据会下到垃圾。
library;

import 'dart:convert';

import '../crypto/kuwo_des.dart';
import '../song.dart';
import 'http_session.dart';
import 'kuwo_lyric.dart';
import 'registry.dart';
import 'thirdparty.dart';

const String kKuwoUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36';
// mobi.s 按 UA 风控：桌面 Chrome UA 拿到 200+空 body，okhttp/短 UA 才有正文
const String _officialUa = 'okhttp/3.10.0';
const String _signedUrl = 'http://nmobi.kuwo.cn/mobi.s?f=web&type=convert_url_with_sign';
const List<String> _signedSources = [
  'kwplayerhd_ar_4.3.0.8_tianbao_T1A_qirui.apk',
  'kwplayercar_ar_6.0.0.9_B_jiakong_vh.apk',
  'kwplayercar_ar_6.0.1.0_apk_keluze.apk',
  'kwplayer_ar_4.4.2.7_B_nuoweida_vh.apk',
];
const int _minAudioBytes = 131072;
// 已知 6 秒试听提示音的精确大小
bool isTrialPreviewSize(int sz) => sz == 252992 || sz == 208879;

/// 只有这些明文格式能直接落盘播放（mflac/mgg 等是加密容器，播放器解不开）。
bool playableFormat(String fmt) {
  switch (fmt.toLowerCase()) {
    case 'mp3':
    case 'flac':
    case 'm4a':
    case 'ogg':
    case 'wav':
    case 'ape':
      return true;
    default:
      return false;
  }
}

/// 开头字节是否像对应格式的音频（纯函数 ⇒ 离线可测）。
bool audioHeadOk(List<int> raw, bool wantFlac) {
  if (raw.length < 4) return false;
  final s = latin1.decode(raw.sublist(0, raw.length > 8 ? 8 : raw.length));
  if (s.startsWith('fLaC')) return true;
  if (wantFlac) return false;
  if (s.startsWith('ID3')) return true;
  if (s.startsWith('OggS')) return true;
  if (s.startsWith('RIFF')) return true;
  if (raw.length >= 8 && s.substring(4, 8) == 'ftyp') return true;
  if ((raw[0] & 0xFF) == 0xFF && ((raw[1] & 0xE0) == 0xE0)) return true;
  return false;
}

/// "bytes 0-63/55397039" → 55397039（拿不到 ⇒ -1；纯函数）。
int rangeTotal(String cr) {
  final slash = cr.indexOf('/');
  if (slash < 0) return -1;
  final tail = cr.substring(slash + 1).trim();
  if (tail.isEmpty) return -1;
  return int.tryParse(tail) ?? -1;
}

/// 候选直链可用吗：小 Range 探头 + 总长（不拉整首；网络失败/提示音 ⇒ false）。
Future<bool> linkOk(HttpSession c, String link, bool wantFlac) async {
  if (link.isEmpty || extFromUrl(link).isEmpty) return false;
  if (wantFlac && extFromUrl(link) != 'flac') return false;
  try {
    final r = await c.get(link,
        headers: {'User-Agent': kKuwoUa, 'Accept': '*/*', 'Range': 'bytes=0-63'},
        followRedirects: false,
        timeout: const Duration(seconds: 10));
    if (!r.ok) return false;
    var total = -1;
    if (r.statusCode == 206) {
      total = rangeTotal(r.header('content-range'));
    } else {
      total = r.bodyBytes.length; // 服务端忽略 Range ⇒ 拿到的就是整首
    }
    if (total > 0) {
      if (total < _minAudioBytes) return false;
      if (isTrialPreviewSize(total)) return false;
    }
    return audioHeadOk(r.bodyBytes, wantFlac);
  } catch (_) {
    return false;
  }
}

String _signedBr(String fmt) {
  if (fmt == 'flac' || fmt == '2000kflac') return '2000kflac';
  if (fmt == 'mp3128' || fmt == '128kmp3') return '128kmp3';
  return '320kmp3';
}

/// 官方 signed 通道：4 条 client source 依次试；要求 flac 时只认 flac，
/// 加密档（format=mflac 等）一律跳过，bitrate<=1 = 试听态。
Future<String> _signedUrlFor(HttpSession c, String songId, String fmt) async {
  final br = _signedBr(fmt);
  final wantFlac = fmt == 'flac' || fmt == '2000kflac';
  for (final ch in _signedSources) {
    try {
      final resp = await c.get(
          '$_signedUrl&br=$br&rid=$songId&source=$ch&user=0',
          headers: {'User-Agent': kKuwoUa, 'Accept': '*/*'},
          timeout: const Duration(seconds: 15));
      if (!resp.ok) continue;
      final root = jsonDecode(resp.body);
      if (root is! Map || asInt(root['code']) != 200) continue;
      final d = root['data'];
      if (d is! Map) continue;
      final link = asStr(d['url']);
      if (!link.startsWith('http')) continue;
      final rfmt = asStr(d['format']).toLowerCase();
      if (wantFlac && rfmt != 'flac') continue;
      if (!playableFormat(rfmt)) continue;
      if (extFromUrl(link).isEmpty) continue;
      if (asInt(d['bitrate']) <= 1) continue;
      if (!await linkOk(c, link, wantFlac)) continue;
      return link;
    } catch (_) {}
  }
  return '';
}

/// 旧接口（DES 加密的 mobi.s?f=kuwo&q=…）：最后兜底。
Future<String> _legacyUrl(HttpSession c, String songId, String fmt) async {
  final query = 'user=0&corp=kuwo&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk'
      '&p2p=1&type=convert_url2&sig=0&format=$fmt&rid=$songId';
  final wantFlac = fmt == 'flac' || fmt == '2000kflac';
  try {
    final resp = await c.get(
        'http://mobi.kuwo.cn/mobi.s?f=kuwo&q=${encryptQuery(query)}',
        headers: {'User-Agent': _officialUa, 'Accept': '*/*'},
        timeout: const Duration(seconds: 20));
    var link = extractUrlFromMobi(resp.body);
    if (link.isNotEmpty && extFromUrl(link).isEmpty) link = '';
    if (link.isNotEmpty && wantFlac && extFromUrl(link) != 'flac') link = '';
    if (link.isNotEmpty && !await linkOk(c, link, wantFlac)) link = '';
    return link;
  } catch (_) {
    return '';
  }
}

/// mobi.s 响应纯文本：format=flac\n bitrate=2000\n url=http://…&bitrate$2000&…
/// 参数之间用 '$' 分隔 ⇒ 取到第一个 '$' 为止。
String extractUrlFromMobi(String body) {
  for (var rawline in const LineSplitterExt().convert(body)) {
    final line = rawline.trim();
    if (!line.startsWith('url=')) continue;
    final link = line.substring(4).trim();
    var cut = link.length;
    final dollar = link.indexOf(r'$');
    if (dollar >= 0 && dollar < cut) cut = dollar;
    final space = link.indexOf(' ');
    if (space >= 0 && space < cut) cut = space;
    final candidate = link.substring(0, cut).trim();
    if (candidate.startsWith('http')) return candidate;
  }
  return '';
}

/// 第三方兜底：nxinxz → haitangw（同样要过后缀 + 实测不是提示音）。
Future<String> _thirdpartyUrl(HttpSession c, String songId) async {
  for (final api in [nxinxzUrl(songId), haitangwKwUrl(songId)]) {
    try {
      final resp = await c.get(api,
          headers: {'User-Agent': kKuwoUa, 'Accept': '*/*'},
          timeout: const Duration(seconds: 12));
      if (!resp.ok) continue;
      final payload = jsonDecode(resp.body);
      if (payload is! Map) continue;
      final link = asStr(((payload['data'] as Map?)?['url']));
      if (link.startsWith('http') &&
          extFromUrl(link).isNotEmpty &&
          await linkOk(c, link, false)) {
        return link;
      }
    } catch (_) {}
  }
  return '';
}

class LineSplitterExt {
  const LineSplitterExt();
  List<String> convert(String text) => text.split(RegExp(r'\r\n|\r|\n'));
}

// ==================== 搜索 ====================

/// 从 "level:h,bitrate:128,format:mp3,size:7.73Mb" 里取 key 的值（止于 ',' 或 ';'）。
String fieldOf(String text, String key) {
  final needle = '$key:';
  final pos = text.indexOf(needle);
  if (pos < 0) return '';
  final start = pos + needle.length;
  var end = text.length;
  final comma = text.indexOf(',', start);
  final semicolon = text.indexOf(';', start);
  if (comma >= 0 && comma < end) end = comma;
  if (semicolon >= 0 && semicolon < end) end = semicolon;
  return text.substring(start, end).trim();
}

/// 取 MINFO 里体积最大那一档的 key 值。
/// ⚠ 不能"取最后一段"：酷我 MINFO 档位顺序不固定（实测两种顺序都出现过）。
String bestField(String minfo, String key) {
  var best = -1;
  var bestValue = '';
  for (final level in minfo.split(';')) {
    final size = parseCellSize(fieldOf(level, 'size'));
    if (size > best) {
      best = size;
      bestValue = fieldOf(level, key);
    }
  }
  return bestValue;
}

int bestSizeBytes(String minfo) {
  var best = -1;
  for (final level in minfo.split(';')) {
    final size = parseCellSize(fieldOf(level, 'size'));
    if (size > best) best = size;
  }
  return best < 0 ? 0 : best;
}

/// "7.73Mb" → "7.73 MB"（原样保留单位，别一律贴 MB）。
String normalizeSize(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  final low = s.toLowerCase();
  if (low.endsWith('kb') || low.endsWith('mb') || low.endsWith('gb')) {
    return '${s.substring(0, s.length - 2)} ${s.substring(s.length - 2).toUpperCase()}';
  }
  return s;
}

/// 搜索响应 web_albumpic_short（120px 相对路径）→ 500px 完整 URL。
String coverFromShort(String shot) {
  var s = shot.trim();
  if (s.isEmpty) return '';
  if (s.startsWith('120/')) s = '500/${s.substring(4)}';
  final low = s.toLowerCase();
  if (low.startsWith('http://') || low.startsWith('https://')) return s;
  return 'https://img2.kuwo.cn/star/albumcover/$s';
}

/// 单条 JSON → Song。只用 MINFO：N_MINFO 里混着 mflac/mgg/zp/mp4 这些下不了的档，
/// 按体积比大小会把它们选成"最高档"⇒ 列表显示与实际下载不符。
Song? parseSong(Map<dynamic, dynamic> d) {
  final minfo = asStr(d['MINFO']);
  final id = asStr(d['MUSICRID']).replaceFirst('MUSIC_', '');
  if (id.isEmpty) return null;
  return Song(
    id: id,
    name: asStr(d['SONGNAME']),
    artist: asStr(d['ARTIST']),
    album: asStr(d['ALBUM']),
    duration: '${asInt(d['DURATION'])}',
    ext: bestField(minfo, 'format').toLowerCase(),
    sizeText: normalizeSize(bestField(minfo, 'size')),
    bytes: bestSizeBytes(minfo),
    src: 'kuwo',
    cover: coverFromShort(asStr(d['web_albumpic_short'])),
  );
}

class KuwoSource implements MusicSource {
  @override
  String get id => 'kuwo';
  @override
  String get name => '酷我';
  @override
  String get desc => '官方 mobi.s 取链（DES 加密）+ 第三方兜底';
  @override
  bool get canProbe => false; // 无第三方通路口径照旧：probe 空过
  @override
  bool get probeAlways => false;
  @override
  int get searchTimeoutMs => 20000;
  @override
  int get probeTimeoutMs => 6000;

  @override
  Future<List<Song>> search(HttpSession c, String keyword, int limit) async {
    final rows = <Song>[];
    final url = 'http://www.kuwo.cn/search/searchMusicBykeyWord'
        '?vipver=1&client=kt&ft=music&cluster=0&strategy=2012&encoding=utf8'
        '&rformat=json&mobi=1&issubtitle=1&show_copyright_off=1&pn=0'
        '&rn=$limit&all=${Uri.encodeComponent(keyword)}';
    try {
      final resp = await c.get(url,
          headers: {'User-Agent': kKuwoUa, 'Accept': '*/*'},
          timeout: Duration(milliseconds: searchTimeoutMs));
      if (!resp.ok) return rows;
      final root = jsonDecode(resp.body);
      if (root is! Map || root['abslist'] is! List) return rows;
      for (final item in root['abslist'] as List) {
        if (item is! Map) continue;
        // 单条脏数据只丢这一条：不能让一条畸形 MINFO 把整次搜索打崩
        final song = parseSong(item);
        if (song != null) rows.add(song);
      }
    } catch (_) {}
    return rows;
  }

  @override
  Future<Song> probe(HttpSession c, Song row) async => row; // canProbe=false

  @override
  Future<String> direct(HttpSession c, String songId) async {
    if (songId.isEmpty) return '';
    var link = await _signedUrlFor(c, songId, 'flac');
    if (link.isNotEmpty) return link;
    link = await _signedUrlFor(c, songId, 'mp3');
    if (link.isNotEmpty) return link;
    link = await _legacyUrl(c, songId, 'flac');
    if (link.isNotEmpty) return link;
    link = await _legacyUrl(c, songId, 'mp3');
    if (link.isNotEmpty) return link;
    return _thirdpartyUrl(c, songId);
  }

  @override
  Future<String> cover(HttpSession c, Song job) async {
    if (job.cover.isNotEmpty) return job.cover;
    // 兜底：wapi musicInfo → data.pic（500px，按 size 段换尺寸）
    try {
      final r = await c.get(
          'http://wapi.kuwo.cn/api/www/music/musicInfo?mid=${Uri.encodeComponent(job.id)}&httpsStatus=1',
          headers: {
            'User-Agent': kKuwoUa,
            'Cookie': 'kw_token=hideme',
            'csrf': 'hideme',
            'Referer': 'https://www.kuwo.cn/',
          },
          timeout: const Duration(seconds: 10));
      if (!r.ok) return '';
      final root = jsonDecode(r.body);
      if (root is! Map || root['data'] is! Map) return '';
      final d = root['data'] as Map;
      var u = asStr(d['pic']);
      if (u.isEmpty) u = asStr(d['albumpic']);
      return u;
    } catch (_) {
      return '';
    }
  }

  @override
  Future<String> lyric(HttpSession c, Song job, String mode) async {
    return fetchKuwoLyric(c, job.id, mode);
  }
}
