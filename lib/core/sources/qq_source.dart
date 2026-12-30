/// QQ 音乐源 —— 旧版 qq_core.leno 的移植。
///
/// 复合 id：`<songmid>#<前缀>`（F000=flac / A000=ape / M800=320k / O600=192ogg / M500=128k）。
/// 取直链时"歌 + 档"缺一不可，引擎只把 id 原样传回来 ⇒ 复合。
///
/// 实测口径（别丢）：
///   · musicu.fcg 搜索必须带有效 QIMEI36；匿名搜索按出口 IP 限流（内层 code=2001）⇒
///     首次空结果立刻切落月 V2 兜底，V2 也挂才长退避 + 刷 q36；
///   · 付费曲 pay_down != 0 ⇒ 列表就不给大小 = 下不了；
///   · 免登录 F000 基本拿不到（purl 空）、M800 正常 ⇒ 取直链逐级回落 flac→320→128；
///   · vkey 播放地址 = sip[0] + midurlinfo[0].purl；用错 mid ⇒ result=101404。
library;

import 'dart:convert';
import 'dart:math';

import '../song.dart';
import 'http_session.dart';
import 'qq_qimei.dart';
import 'registry.dart';
import 'thirdparty.dart';

const String kQqUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
const String _api = 'https://u.y.qq.com/cgi-bin/musicu.fcg';
const String _modSearch = 'music.search.SearchCgiService';
const String _methSearch = 'DoSearchForQQMusicMobile';
const String _modVkey = 'music.vkey.GetVkey';
const String _methVkey = 'UrlGetVkey';
const String _cv = '13020508';
const String _uid = '3931641530';

String _sessionId() {
  final t = (Random().nextInt(20) + 1) * 18014398509481984;
  final n = Random().nextInt(4194304) * 4294967296;
  final r = DateTime.now().millisecondsSinceEpoch ~/ 1000 % 86400;
  return '${t + n + r}';
}

/// 复合 id → (songmid, 前缀)；没带 "#" ⇒ 按 128k mp3。
( String, String ) parseId(String songId) {
  final h = songId.indexOf('#');
  if (h < 0) return (songId, 'M500');
  var p = songId.substring(h + 1);
  if (p.isEmpty) p = 'M500';
  return (songId.substring(0, h), p);
}

String extFromPrefix(String prefix) {
  if (prefix == 'F000') return 'flac';
  if (prefix == 'A000') return 'ape';
  if (prefix == 'O600') return 'ogg';
  return 'mp3';
}

/// 专辑封面固定 URL（T002R500x500 档实测约 50-160KB）。
String coverFromAlbum(String albumMid) {
  final mid = albumMid.trim();
  if (mid.isEmpty) return '';
  return 'https://y.gtimg.cn/music/photo_new/T002R500x500M000$mid.jpg';
}

class QqSource implements MusicSource {
  String _cachedQ36 = '';
  int _lastCode = 0; // 2001 = IP 限流

  @override
  String get id => 'qq';
  @override
  String get name => 'QQ音乐';
  @override
  String get desc => '官方 musicu.fcg（需设备指纹 QIMEI36）；免费曲能给 flac，付费曲无直链';
  @override
  bool get canProbe => true;
  @override
  bool get probeAlways => false;
  @override
  int get searchTimeoutMs => 20000;
  @override
  int get probeTimeoutMs => 6000;

  Map<String, String> get _headers => {
        'User-Agent': kQqUa,
        'Referer': 'https://y.qq.com/',
        'Origin': 'https://y.qq.com',
        'Content-Type': 'application/json',
      };

  String _comm(String ct) {
    final q36 = _cachedQ36.isNotEmpty ? _cachedQ36 : kQimeiFallback;
    return '{"ct":$ct,"cv":$_cv,"v":$_cv,"QIMEI36":"$q36",'
        '"tmeAppID":"qqmusic","format":"json","inCharset":"-utf-8",'
        '"outCharset":"-utf-8","uid":"$_uid"}';
  }

  Future<void> _ensureQ36(HttpSession c) async {
    if (_cachedQ36.isNotEmpty) return;
    var q = '';
    try {
      q = await registerQimei(c);
    } catch (_) {}
    _cachedQ36 = q.isNotEmpty ? q : kQimeiFallback;
  }

  /// 落月 V2 兜底搜索（与 u.y.qq.com 不同服务器 ⇒ 官方限流时仍能出结果）。
  Future<List<Song>> vkeysRows(String keyword, int limit) async {
    try {
      final c = HttpSession();
      try {
        final resp = await c.get(
            'https://api.vkeys.cn/v2/music/tencent?word=${Uri.encodeComponent(keyword)}&num=$limit',
            headers: {'User-Agent': kQqUa, 'Accept': '*/*'},
            timeout: const Duration(seconds: 15));
        if (!resp.ok) return [];
        return parseVkeysSearch(resp.body);
      } finally {
        c.close();
      }
    } catch (_) {
      return [];
    }
  }

  Future<List<Song>> _searchOnce(HttpSession c, String keyword, int limit) async {
    final rows = <Song>[];
    _lastCode = 0;
    final payload =
        '{"searchid":"${_sessionId()}","query":${jsonEncode(keyword)},'
        '"search_type":0,"num_per_page":$limit,"page_num":1,"highlight":1,"grp":1}';
    final body = '{"comm":${_comm("11")},"$_modSearch.$_methSearch":'
        '{"module":"$_modSearch","method":"$_methSearch","param":$payload}}';
    try {
      final resp = await c.post(_api, body,
          headers: _headers,
          timeout: Duration(milliseconds: searchTimeoutMs));
      if (!resp.ok) return rows;
      final root = jsonDecode(resp.body);
      if (root is! Map) return rows;
      final mod = root['$_modSearch.$_methSearch'];
      if (mod is! Map) return rows;
      final data = mod['data'];
      if (data is! Map) return rows;
      _lastCode = asInt(data['code']);
      if (_lastCode != 0) return rows;
      final items = ((data['body'] as Map?)?['item_song']);
      if (items is! List) return rows;
      for (final it in items) {
        if (it is! Map) continue;
        final mid = asStr(it['mid']);
        if (mid.isEmpty) continue;
        final f = it['file'];
        if (f is! Map) continue;
        var paydown = 0;
        if (it['pay'] is Map) paydown = asInt((it['pay'] as Map)['pay_down']);
        final artist = <String>[];
        if (it['singer'] is List) {
          for (final a in it['singer'] as List) {
            if (a is Map) artist.add(asStr(a['name']));
          }
        }
        var album = '';
        var albumMid = '';
        if (it['album'] is Map) {
          final al = it['album'] as Map;
          album = asStr(al['name']);
          albumMid = asStr(al['mid']);
          if (albumMid.isEmpty) albumMid = asStr(al['albummid']);
        }
        if (albumMid.isEmpty) albumMid = asStr(it['albummid']);
        // 选档：高到低取第一个有体积且非付费的
        const tiers = [
          ['F000', 'flac', 'size_flac'],
          ['A000', 'ape', 'size_ape'],
          ['M800', 'mp3', 'size_320mp3'],
          ['O600', 'ogg', 'size_192ogg'],
          ['M500', 'mp3', 'size_128mp3'],
        ];
        var prefix = '';
        var ext = '';
        var sizeb = 0;
        for (final t in tiers) {
          if (prefix.isNotEmpty) continue;
          final sz = asInt(f[t[2]]);
          if (sz > 0 && paydown == 0) {
            prefix = t[0];
            ext = t[1];
            sizeb = sz;
          }
        }
        rows.add(Song(
          id: '$mid#$prefix',
          name: asStr(it['name']),
          artist: artist.join('/'),
          album: album,
          duration: '${asInt(it['interval'])}',
          ext: ext,
          sizeText: sizeb > 0 ? fmtSize(sizeb) : '',
          bytes: sizeb,
          src: 'qq',
          cover: coverFromAlbum(albumMid),
        ));
      }
    } catch (_) {}
    return rows;
  }

  @override
  Future<List<Song>> search(HttpSession c, String keyword, int limit) async {
    await _ensureQ36(c);
    var wait = const Duration(seconds: 2);
    var triedVkeys = false;
    for (var i = 0; i < 8; i++) {
      final rows = await _searchOnce(c, keyword, limit);
      if (rows.isNotEmpty) return rows;
      // 官方第一次没出结果就问落月 V2（~0.5s；不为限流窗口干等两分钟）
      if (!triedVkeys) {
        triedVkeys = true;
        final fb = await vkeysRows(keyword, limit);
        if (fb.isNotEmpty) return fb;
      }
      // 空结果一律重注册 q36：注册偶发失败会回落多人共用的兜底值 ⇒ 被限流成空壳
      //（旧版只在 2001 时刷新；实测注册仅 ~400ms，每次刷更稳）
      _cachedQ36 = '';
      await _ensureQ36(c);
      await Future<void>.delayed(wait);
      wait = wait * 2 > const Duration(seconds: 30)
          ? const Duration(seconds: 30)
          : wait * 2;
    }
    return vkeysRows(keyword, limit);
  }

  /// 问一次 vkey（指定档位）；拿到 ⇒ "sip+purl"。
  Future<String> _vkey(HttpSession c, String mid, String prefix) async {
    final filename = '$prefix$mid.${extFromPrefix(prefix)}';
    final param = '{"guid":"1000000000","songmid":["$mid"],"songtype":[0],'
        '"uin":"0","loginflag":1,"platform":"20","filename":["$filename"]}';
    final body = '{"comm":${_comm("19")},"$_modVkey.$_methVkey":'
        '{"module":"$_modVkey","method":"$_methVkey","param":$param}}';
    try {
      final resp = await c.post(_api, body,
          headers: _headers,
          timeout: const Duration(seconds: 15));
      if (!resp.ok) return '';
      final root = jsonDecode(resp.body);
      if (root is! Map) return '';
      final mod = root['$_modVkey.$_methVkey'];
      if (mod is! Map) return '';
      final d = mod['data'];
      if (d is! Map) return '';
      String? sip;
      if (d['sip'] is List) {
        for (final x in d['sip'] as List) {
          sip ??= asStr(x);
        }
      }
      String? purl;
      if (d['midurlinfo'] is List) {
        for (final it in d['midurlinfo'] as List) {
          if (it is! Map || purl != null) continue;
          final p = asStr(it['purl']);
          if (p.isNotEmpty) purl = p;
        }
      }
      if (purl == null || sip == null || purl.isEmpty || sip.isEmpty) return '';
      return sip + purl;
    } catch (_) {
      return '';
    }
  }

  @override
  Future<String> direct(HttpSession c, String songId) async {
    final (mid, want) = parseId(songId);
    var link = await _vkey(c, mid, want);
    if (link.isNotEmpty) return link;
    // 逐级回落：免登录无损基本拿不到 ⇒ 宁可下到 mp3 也不"点了失败"
    for (final p in const ['M800', 'M500']) {
      if (p == want) continue;
      link = await _vkey(c, mid, p);
      if (link.isNotEmpty) return link;
    }
    return '';
  }

  @override
  Future<Song> probe(HttpSession c, Song row) async {
    final songId = row.id;
    final (mid, _) = parseId(songId);
    // ① 第三方聚合（能给臻品母带，恢复时优先用）
    final tp = await resolve(c, 'qq', mid);
    if (tp != null) {
      var bytes = tp.bytes;
      if (tp.ext != row.ext && bytes <= 0) bytes = 0; // 档位变了又探不到体积 ⇒ 不冒充
      return Song(
        id: row.id, name: row.name, artist: row.artist, album: row.album,
        duration: row.duration, ext: tp.ext,
        sizeText: bytes > 0 ? fmtSize(bytes) : row.sizeText,
        bytes: bytes > 0 ? bytes : row.bytes,
        src: row.src, url: tp.url, cover: row.cover,
      );
    }
    // ② 官方 vkey + HEAD 探真实体积
    final link = await direct(c, songId);
    if (link.isNotEmpty) {
      final sz = await remoteLen(c, link);
      if (sz > 0) {
        return Song(
          id: row.id, name: row.name, artist: row.artist, album: row.album,
          duration: row.duration,
          ext: extFromUrl(link),
          sizeText: fmtSize(sz),
          bytes: sz,
          src: row.src, url: link, cover: row.cover,
        );
      }
    }
    // ③ 落月 V2 点歌（按歌名+歌手反查，核对 mid 一致、拒收"音乐试听"片段）
    var word = row.name;
    if (row.artist.isNotEmpty) word = '$word ${row.artist}';
    if (word.trim().isEmpty || mid.isEmpty) return row;
    try {
      final c2 = HttpSession();
      try {
        final resp = await c2.get(vkeysChooseUrl(word, 10),
            headers: {'User-Agent': kQqUa, 'Accept': '*/*'},
            timeout: const Duration(seconds: 12));
        if (!resp.ok) return row;
        final root = jsonDecode(resp.body);
        if (root is! Map || asInt(root['code'], -1) != 200) return row;
        final d = root['data'];
        if (d is! Map) return row;
        final link2 = asStr(d['url']).trim();
        final quality = asStr(d['quality']);
        if (!link2.startsWith('http') || quality == '音乐试听') return row;
        if (asStr(d['mid']) != mid) return row; // 点到别的版本 ⇒ 不冒充
        final sz2 = sizeTextToBytes(asStr(d['size']));
        if (sz2 <= 0) return row;
        return Song(
          id: row.id, name: row.name, artist: row.artist, album: row.album,
          duration: row.duration,
          ext: extFromUrl(link2),
          sizeText: fmtSize(sz2),
          bytes: sz2,
          src: row.src, url: link2, cover: row.cover,
        );
      } finally {
        c2.close();
      }
    } catch (_) {
      return row;
    }
  }

  @override
  Future<String> cover(HttpSession c, Song job) async => job.cover;

  @override
  Future<String> lyric(HttpSession c, Song job, String mode) async {
    return fetchQqLyric(c, job.id);
  }
}

/// 落月 V2 列表模式 → 标准歌曲行。id = `<mid>#<档位>`（免费曲给 M800，付费留空档）。
List<Song> parseVkeysSearch(String body) {
  final rows = <Song>[];
  try {
    final root = jsonDecode(body);
    if (root is! Map || asInt(root['code'], -1) != 200) return rows;
    if (root['data'] is! List) return rows;
    for (final it in root['data'] as List) {
      if (it is! Map) continue;
      final mid = asStr(it['mid']);
      if (mid.isEmpty) continue;
      var artist = asStr(it['singer']);
      if (it['singer_list'] is List) {
        final joined = <String>[];
        for (final a in it['singer_list'] as List) {
          if (a is Map && asStr(a['name']).isNotEmpty) joined.add(asStr(a['name']));
        }
        if (joined.isNotEmpty) artist = joined.join('/');
      }
      // 付费曲不给档位/体积（没体积的行会被 keepDownloadable 滤掉）
      var prefix = '';
      var ext = '';
      if (asStr(it['pay']) == '免费') {
        prefix = 'M800';
        ext = 'mp3';
      }
      rows.add(Song(
        id: '$mid#$prefix',
        name: asStr(it['song']),
        artist: artist,
        album: asStr(it['album']),
        duration: '${_vkeysDuration(asStr(it['interval']))}',
        ext: ext,
        src: 'qq',
        cover: asStr(it['cover']),
      ));
    }
  } catch (_) {}
  return rows;
}

/// "4分29秒" / "4:29" → 秒。
int _vkeysDuration(String s) {
  final t = s.trim();
  if (t.isEmpty) return 0;
  final m = t.indexOf('分');
  if (m >= 0) {
    final mins = int.tryParse(t.substring(0, m).trim()) ?? 0;
    final sec = int.tryParse(t.substring(m + 1).replaceAll('秒', '').trim()) ?? 0;
    return mins * 60 + sec;
  }
  final c = t.indexOf(':');
  if (c >= 0) {
    return (int.tryParse(t.substring(0, c)) ?? 0) * 60 +
        (int.tryParse(t.substring(c + 1)) ?? 0);
  }
  return int.tryParse(t) ?? 0;
}

/// QQ 歌词：fcg_query_lyric_new.fcg，免登录免签名；lyric 字段是 base64 的 LRC。
/// 必须带 Referer: https://y.qq.com/portal/player.html；传错 mid ⇒ retcode 1101。
Future<String> fetchQqLyric(HttpSession c, String songId) async {
  final h = songId.indexOf('#');
  final mid = h < 0 ? songId : songId.substring(0, h);
  if (mid.isEmpty) return '';
  try {
    final url = 'https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg'
        '?songmid=$mid&format=json&g_tk=5381&loginUin=0&hostUin=0'
        '&inCharset=utf8&outCharset=utf-8&notice=0&platform=yqq&needNewCode=0';
    final resp = await c.get(url,
        headers: {
          'User-Agent': kQqUa,
          'Referer': 'https://y.qq.com/portal/player.html',
          'Accept': '*/*',
        },
        timeout: const Duration(seconds: 20));
    if (!resp.ok) return '';
    final root = jsonDecode(resp.body);
    if (root is! Map || asInt(root['retcode'], -1) != 0) return '';
    final b64 = asStr(root['lyric']);
    if (b64.isEmpty) return '';
    var lrc = utf8.decode(base64.decode(b64), allowMalformed: true);
    lrc = lrc.replaceAll('\r\n', '\n');
    if (lrc.isEmpty) return '';
    return lrc.startsWith('\uFEFF') ? lrc : '\uFEFF$lrc'; // 统一带 BOM
  } catch (_) {
    return '';
  }
}
