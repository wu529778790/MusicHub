/// 网易云歌词 —— 旧版 netease_lyric.leno 的移植。
///
/// 接口：POST /weapi/song/lyric。lrc.lyric = 原文、tlyric.lyric = 译文（单独一份）⇒
/// 要自己按时间戳并行（同一时间戳两行，落盘形态与酷我一致）。
/// 返回不带 BOM ⇒ 落盘统一补 BOM + CRLF（Windows 播放器靠 BOM 判 UTF-8）。
library;

import 'dart:convert';

import '../crypto/netease_weapi.dart';
import 'http_session.dart';

const String _base = 'https://music.163.com';
const String kNeteaseUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
const String _bom = '\uFEFF';

/// 取行首的时间戳标签 "[00:12.345]"；没有/非时间戳（[ti:] 等）返回 ''。
String tagOf(String line) {
  final s = line;
  var i = 0;
  while (i < s.length && (s[i] == ' ' || s[i] == '\t')) {
    i++;
  }
  if (i >= s.length || s[i] != '[') return '';
  var j = i;
  while (j < s.length && s[j] != ']') {
    j++;
  }
  if (j >= s.length) return '';
  final tag = s.substring(i, j + 1);
  // 只认时间戳（排除 [ti:]/[ar:]/[al:]/[by:]/[offset:]）
  if (tag.contains(':') && tag.length >= 6) {
    for (var k = 1; k < tag.length - 1; k++) {
      final c = tag[k];
      if (c != ':' && c != '.' && (c.codeUnitAt(0) < 0x30 || c.codeUnitAt(0) > 0x39)) {
        return '';
      }
    }
    return tag;
  }
  return '';
}

/// 把译文按时间戳并进原文（同一时间戳 ⇒ 译文紧跟原文行后）。
String mergeTranslation(String lrc, String tlyric) {
  if (tlyric.isEmpty) return lrc;
  final trans = <String, String>{};
  for (final t in tlyric.split(RegExp(r'\r\n|\r|\n'))) {
    final tag = tagOf(t);
    if (tag.isEmpty) continue;
    final text = t.substring(t.indexOf(tag) + tag.length);
    if (text.isEmpty) continue;
    trans[tag] = text;
  }
  if (trans.isEmpty) return lrc;
  final out = StringBuffer();
  for (final ln in lrc.split(RegExp(r'\r\n|\r|\n'))) {
    if (ln.isEmpty) continue;
    out.write('$ln\r\n');
    final tag = tagOf(ln);
    if (tag.isEmpty) continue;
    final tv = trans[tag];
    if (tv != null) out.write('$tag$tv\r\n');
  }
  return out.toString();
}

String toCrlf(String s) {
  final out = StringBuffer();
  for (final ln in s.split(RegExp(r'\r\n|\r|\n'))) {
    if (ln.isEmpty) continue;
    out.write('$ln\r\n');
  }
  return out.toString();
}

/// mode: both（译文紧跟原文行）/ orig（只要原文）/ trans（只要译文；没有译文退回原文）。
String composeLrc(String lrc, String tlyric, String mode) {
  if (lrc.isEmpty) return '';
  if (mode == 'orig') return toCrlf(lrc);
  if (tlyric.isEmpty) return toCrlf(lrc);
  if (mode == 'trans') return toCrlf(tlyric);
  return mergeTranslation(lrc, tlyric);
}

/// 取歌词文本（按模式；已补 BOM；失败/无歌词 ⇒ ''）。
Future<String> fetchNeteaseLyric(HttpSession c, String songid, String mode) async {
  try {
    final payload =
        '{"id":"$songid","lv":"-1","kv":"-1","tv":"-1","csrf_token":""}';
    final resp = await c.post('$_base/weapi/song/lyric?csrf_token=',
        weapiBody(payload),
        headers: {
          'User-Agent': kNeteaseUa,
          'Referer': '$_base/',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        timeout: const Duration(seconds: 20));
    if (!resp.ok) return '';
    final root = jsonDecode(resp.body);
    if (root is! Map || asInt(root['code'], -1) != 200) return '';
    final lrc = asStr(((root['lrc'] as Map?)?['lyric']));
    final tly = asStr(((root['tlyric'] as Map?)?['lyric']));
    if (lrc.isEmpty) return '';
    final composed = composeLrc(
        lrc.replaceAll('\r\n', '\n'), tly.replaceAll('\r\n', '\n'), mode);
    return composed.isEmpty ? '' : _bom + composed;
  } catch (_) {
    return '';
  }
}
