/// 第三方聚合接口取直链。
///
/// 为什么需要它（真接口实测口径）：官方接口未登录/未开会员拿不到无损 ——
/// 网易只有 320k mp3、QQ F000 purl 为空、酷狗付费曲 status=2；
/// "上游能拿到 flac" 靠的全是第三方聚合接口。
///
/// 对外唯一出口 `resolve(c, src, songid)` → [直链, ext, 字节数]；拿不到 ⇒ null。
/// ext 一律按直链后缀如实回填（服务端给什么报什么，不吹不瞒）。
library;

import 'dart:async';
import 'dart:convert';

import 'http_session.dart';

const String _ua =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36';

// 网易档位（字符串，不是 999 —— 实测 level=999 会被回 40012）
const List<String> kNeteaseLevels = ['jymaster', 'hires', 'lossless', 'exhigh', 'standard'];
// QQ vkeys 档位，从高到低（14 = 臻品母带2.0）
const List<int> kQqQualities = [14, 13, 12, 11, 10, 9];
// 酷狗 baka 的 br 档（同一个 hash 一个档可能 502 ⇒ 多试）
const List<String> kKugouBrs = ['2000', '999000'];

// 接口配方（导出便于测试锁串）
String jfjtApi() => 'https://dm.jfjt.cc/Song_V1';
String qinglvaiUrl(String songid, String level) =>
    'https://music.qinglvai.top/api/index.php?route=/music/url&id=$songid&level=$level&use=play&source=netease';
String haitangwWyUrl(String songid, String level) =>
    'https://musicapi.haitangw.net/music/wy.php?id=$songid&level=$level&type=json';
String haitangwKwUrl(String songid) =>
    'https://musicapi.haitangw.net/music/kw.php?id=$songid&level=lossless&type=json';
String nxinxzUrl(String songid) =>
    'http://music.nxinxz.com/kw.php?id=$songid&level=lossless&type=json';
String vkeysUrl(String mid, int quality) =>
    'https://api.vkeys.cn/music/tencent/song/link?mid=$mid&quality=$quality';
String vkeysChooseUrl(String word, int quality) =>
    'https://api.vkeys.cn/v2/music/tencent?word=${Uri.encodeComponent(word)}&choose=1&quality=$quality';
String bakaMetingUrl(String server, String id, String br) =>
    'https://api.baka.plus/meting/?server=$server&type=url&id=$id&br=$br';
String qqDirectUrl(String mid) =>
    'http://music.xn--q35am7h.site/?api=get_song_with_source&id=${Uri.encodeComponent(mid)}&source=${Uri.encodeComponent('QQ音乐')}';
String hywUrl(String usrc, String id, String quality) =>
    'http://103.79.184.97/api/music/url?source=$usrc&songId=${Uri.encodeComponent(id)}&quality=$quality&key=6C1F-53W0-GRKI-EVFG';

class ThirdpartyResult {
  final String url;
  final String ext;
  final int bytes;
  const ThirdpartyResult(this.url, this.ext, this.bytes);
}

// ==================== 体积探测 ====================

/// 直链真实体积：先 HEAD 读 Content-Length；没有 ⇒ 带 Range: bytes=0-0 再 HEAD，
/// 读 Content-Range 总长。⚠ 必须是 HEAD：GET 一旦被忽略 Range 会把整个 flac 拉进内存。
Future<int> remoteLen(HttpSession c, String url) async {
  try {
    final r = await c.head(url, headers: {'User-Agent': _ua, 'Accept': '*/*'},
        timeout: const Duration(seconds: 10));
    if (r.ok) {
      final n = int.tryParse(r.header('content-length')) ?? 0;
      if (n > 0) return n;
    }
    final r2 = await c.head(url,
        headers: {'User-Agent': _ua, 'Accept': '*/*', 'Range': 'bytes=0-0'},
        timeout: const Duration(seconds: 10));
    if (r2.statusCode == 206) {
      final cr = r2.header('content-range');
      final slash = cr.lastIndexOf('/');
      if (slash >= 0) {
        final t = int.tryParse(cr.substring(slash + 1).trim());
        if (t != null && t > 0) return t;
      }
    } else if (r2.statusCode == 200) {
      final n = int.tryParse(r2.header('content-length')) ?? 0;
      if (n > 0) return n;
    }
  } catch (_) {}
  return 0;
}

Future<ThirdpartyResult?> payload(HttpSession c, String link, int size) async {
  if (!httpUrlOk(link)) return null;
  final n = size > 0 ? size : await remoteLen(c, link);
  return ThirdpartyResult(link, extFromUrl(link), n);
}

// ==================== 302 目标 ====================

/// 只读 Location，别把整个 flac 拉下来：followRedirects=false → 读头 → 拿到直链。
/// 拿不到 Location 必须认输（限流时 effectiveUrl 是接口地址本身，当直链写进去 ✗）。
/// 少数实例不 302 而是直接回 JSON {"url":…} ⇒ 也认。
Future<String> redirectTarget(HttpSession c, String api) async {
  try {
    final r = await c.get(api,
        headers: {'User-Agent': _ua, 'Accept': '*/*'},
        followRedirects: false,
        timeout: const Duration(seconds: 15));
    var link = r.header('location').trim();
    final b = r.body.trim();
    if (link.isEmpty && b.startsWith('{')) {
      try {
        final j = jsonDecode(b);
        if (j is Map) link = asStr(j['url']).trim();
      } catch (_) {}
    }
    if (!link.startsWith('http')) return '';
    if (link == api) return ''; // 没真的跳转 ⇒ 服务端出错
    return link;
  } catch (_) {
    return '';
  }
}

// ==================== 响应解析（纯函数，可离线测试）====================

/// haitangw → 直链（网易/酷我都是 data.url）。⚠ 有 "url":"None" 字符串占位 ⇒ starts_with 判据。
String parseHaitangw(String body) {
  try {
    final root = jsonDecode(body);
    if (root is! Map) return '';
    final link = asStr(((root['data'] as Map?)?['url'])).trim();
    return link.startsWith('http') ? link : '';
  } catch (_) {
    return '';
  }
}

/// QQ 直链聚合 → [直链, 字节数]；只收 type=flac。
/// 形状：{"data":[{"url":"http://isure6...flac?...","size":"52.83MB","type":"flac"}]}
( String, int )? parseQqDirect(String body) {
  try {
    final root = jsonDecode(body);
    if (root is! Map || root['data'] is! List) return null;
    for (final it in root['data'] as List) {
      if (it is! Map) continue;
      if (asStr(it['type']).toLowerCase() != 'flac') continue;
      final link = asStr(it['url']).trim();
      if (!link.startsWith('http')) continue;
      return (link, sizeTextToBytes(asStr(it['size'])));
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// HYW 聚合 → [直链, 字节数]。
/// 形状：{"code":200,"actualQuality":"320k","data":{"url":"https://fsdg360.hw.kugou.com/...mp3"}}
( String, int )? parseHyw(String body) {
  try {
    final root = jsonDecode(body);
    if (root is! Map || asInt(root['code'], -1) != 200) return null;
    final d = root['data'];
    if (d is! Map) return null;
    final link = asStr(d['url']).trim();
    if (!link.startsWith('http')) return null;
    return (link, sizeTextToBytes(asStr(d['size'])));
  } catch (_) {
    return null;
  }
}

/// jfjt → [直链, 字节数, 实际档位]。
/// 形状：{"status":200,"data":{"level":"jyeffect","size":"75.62MB","url":"http://m801...flac?..."}}
( String, int, String )? parseJfjt(String body) {
  try {
    final root = jsonDecode(body);
    if (root is! Map || asInt(root['status'], -1) != 200) return null;
    final d = root['data'];
    if (d is! Map) return null;
    final link = asStr(d['url']).trim();
    if (!link.startsWith('http')) return null;
    return (link, sizeTextToBytes(asStr(d['size'])), asStr(d['level']));
  } catch (_) {
    return null;
  }
}

/// "52.83MB"/"0.92MB"/"75.62MB" → 字节数（十进制单位）。
int sizeTextToBytes(String s) {
  final t = s.trim().toLowerCase();
  final num = double.tryParse(t.replaceAll(RegExp('(mb|kb|gb)'), '').trim());
  if (num == null || num <= 0) return 0;
  if (t.contains('gb')) return (num * 1073741824).round();
  if (t.contains('mb')) return (num * 1048576).round();
  if (t.contains('kb')) return (num * 1024).round();
  return num.round();
}

/// qinglvai → [直链, 字节数, 业务码]；code!=0 时直链位空串。42903 = 游客配额用尽。
( String, int, int )? parseQinglvai(String body) {
  try {
    final root = jsonDecode(body);
    if (root is! Map) return null;
    final code = asInt(root['code'], -1);
    if (code != 0) return ('', 0, code);
    final song = ((root['data'] as Map?)?['song'] as Map?);
    final link = asStr(song?['url']);
    if (!link.startsWith('http')) return null;
    return (link, asInt(song?['size']), 0);
  } catch (_) {
    return null;
  }
}

// ==================== 各音源 ====================

bool _wynoflac = false; // qinglvai 游客配额用尽 ⇒ 本进程内不再逐档撞

/// 网易：jfjt（真 flac，主通路）→ qinglvai（若恢复）→ haitangw（320k mp3 兜底，会降档）。
Future<ThirdpartyResult?> neteaseUrl(HttpSession c, String songid) async {
  try {
    final resp = await c.post(jfjtApi(), 'url=$songid&level=jymaster&type=json',
        headers: {'Referer': 'https://dm.jfjt.cc/', 'Content-Type': 'application/x-www-form-urlencoded'},
        timeout: const Duration(seconds: 15));
    if (resp.ok) {
      final p = parseJfjt(resp.body);
      if (p != null) return await payload(c, p.$1, p.$2);
    }
  } catch (_) {}
  if (!_wynoflac) {
    for (final lv in kNeteaseLevels) {
      try {
        final resp = await c.get(qinglvaiUrl(songid, lv), timeout: const Duration(seconds: 12));
        if (!resp.ok) continue;
        final p = parseQinglvai(resp.body);
        if (p == null) continue;
        if (p.$3 == 42903) {
          _wynoflac = true; // 当天不可能恢复 ⇒ 记住，省掉后面每首的撞墙
          break;
        }
        if (p.$3 != 0) continue;
        return await payload(c, p.$1, p.$2);
      } catch (_) {}
    }
  }
  try {
    final h = await c.get(haitangwWyUrl(songid, 'jymaster'), timeout: const Duration(seconds: 12));
    if (h.ok) {
      final link = parseHaitangw(h.body);
      if (link != '') return await payload(c, link, 0);
    }
  } catch (_) {}
  return null;
}

/// QQ：直链聚合（无 cookie 完整 FLAC）→ vkeys（臻品母带 → HQ 逐级降）→ baka meting。
/// mid 必须是 songmid（专辑 mid / media_mid 都不行）。
Future<ThirdpartyResult?> qqUrl(HttpSession c, String mid) async {
  try {
    final r0 = await c.get(qqDirectUrl(mid), timeout: const Duration(seconds: 12));
    if (r0.ok) {
      final p0 = parseQqDirect(r0.body);
      if (p0 != null) return await payload(c, p0.$1, p0.$2);
    }
  } catch (_) {}
  for (final q in kQqQualities) {
    try {
      final resp = await c.get(vkeysUrl(mid, q), timeout: const Duration(seconds: 12));
      if (!resp.ok) continue;
      final root = jsonDecode(resp.body);
      if (root is! Map) continue;
      final link = asStr(((root['data'] as Map?)?['url']));
      if (link.startsWith('http')) return await payload(c, link, 0);
    } catch (_) {}
  }
  final link2 = await redirectTarget(c, bakaMetingUrl('tencent', mid, '999000'));
  if (link2 != '') return await payload(c, link2, 0);
  return null;
}

/// 酷狗：baka meting（br 逐档试）→ HYW 聚合兜底。hash 大小写敏感，原样传。
Future<ThirdpartyResult?> kugouUrl(HttpSession c, String hash) async {
  for (final br in kKugouBrs) {
    final link = await redirectTarget(c, bakaMetingUrl('kugou', hash, br));
    if (link != '') return await payload(c, link, 0);
  }
  try {
    final r = await c.get(hywUrl('kg', hash, 'flac'), timeout: const Duration(seconds: 12));
    if (r.ok) {
      final p = parseHyw(r.body);
      if (p != null) return await payload(c, p.$1, p.$2);
    }
  } catch (_) {}
  return null;
}

/// 对外唯一出口：拿不到 ⇒ null。
Future<ThirdpartyResult?> resolve(HttpSession c, String src, String songid) async {
  if (songid.isEmpty) return null;
  switch (src) {
    case 'netease':
      return neteaseUrl(c, songid);
    case 'qq':
      return qqUrl(c, songid);
    case 'kugou':
      return kugouUrl(c, songid);
    default:
      return null;
  }
}
