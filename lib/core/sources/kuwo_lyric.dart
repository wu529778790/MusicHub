/// 酷我歌词 —— 旧版 kuwo_lyric.leno 的移植。
///
/// 流程：拼参数 → base64(逐字节异或 "yeelion") → GET newlyric.lrc → 解码。
/// 响应："tp=content\r\n...\r\n\r\n" + zlib(gb18030 的 LRC 文本)。
///
/// 实测口径（别丢）：
///   · 必须带 Referer（http://www.kuwo.cn/），否则回 15 字节 TP=DENY REQUEST（HTTP 仍 200）；
///   · 先试逐字版（&lrcx=1 必须加进**加密前**的明文），解不出/不像歌词 ⇒ 退回标准 LRC；
///   · 落盘 .lrc 一律剥掉逐字标签（别的播放器看着就是垃圾标签），逐字时间另存 .lrcx；
///   · 译文行判据：时间戳 ] 之后紧跟 <0,0>。
library;

import 'dart:convert';
import 'dart:io';

import 'package:fast_gbk/fast_gbk.dart';

import 'http_session.dart';

const String _lyricKey = 'yeelion';
const String _lyricUrl = 'http://newlyric.kuwo.cn/newlyric.lrc?';
const String _lyricReferer = 'http://www.kuwo.cn/';
const String _lyricUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36';

// ==================== 参数加密 ====================

String _paramBase(String songid) =>
    'user=12345,web,web,web&requester=localhost&req=1&rid=MUSIC_$songid';

/// base64(逐字节异或明文) ；base64 里的 '+' 转义 %2B（服务端按标准 URL 解码）。
String encryptParams(String plain) {
  final key = utf8.encode(_lyricKey);
  final data = utf8.encode(plain);
  final mixed = <int>[];
  for (var i = 0; i < data.length; i++) {
    mixed.add(data[i] ^ key[i % key.length]);
  }
  return base64.encode(mixed).replaceAll('+', '%2B');
}

// ==================== 响应解码 ====================

/// 剥 zlib 外皮：头体分隔 CRLFCRLF（兼容 LFLF）；zlib 前两字节 78 9C ⇒
/// 剥掉 2 字节 zlib 头再按裸 deflate 解（dart:io ZLibCodec(raw: true)）。
/// 返回未解码字节（内层还要解密时用）；失败 ⇒ null。
List<int>? unzipBody(List<int> raw) {
  if (raw.length < 16) return null;
  if (!_startsWith(raw, utf8.encode('tp=content'))) return null;
  var idx = _indexOf(raw, utf8.encode('\r\n\r\n'));
  var skip = 4;
  if (idx < 0) {
    idx = _indexOf(raw, utf8.encode('\n\n'));
    skip = 2;
  }
  if (idx < 0) return null;
  final start = idx + skip;
  if (start + 2 >= raw.length) return null;
  final zbody = raw.sublist(start);
  if ((zbody[0] & 0x0F) != 8) return null; // zlib CMF
  try {
    return ZLibCodec(raw: true).decode(zbody.sublist(2));
  } catch (_) {
    return null;
  }
}

bool _startsWith(List<int> raw, List<int> head) {
  if (raw.length < head.length) return false;
  for (var i = 0; i < head.length; i++) {
    if (raw[i] != head[i]) return false;
  }
  return true;
}

int _indexOf(List<int> raw, List<int> needle) {
  for (var i = 0; i + needle.length <= raw.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (raw[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}

/// 标准版响应 → LRC 文本（gb18030 解码；失败 ⇒ ''）。
String decodeLyricBody(List<int> raw) {
  final inflated = unzipBody(raw);
  if (inflated == null) return '';
  try {
    return gbk.decode(inflated); // fast_gbk 覆盖 gb18030 常用段（歌词场景足够）
  } catch (_) {
    return '';
  }
}

// ==================== 逐字版内层 ====================

/// 内层（zlib 解开之后）⇒ 歌词文本：base64 → 逐字节异或 → gb18030。
/// ⚠ 解出来先验一验：不像歌词就返回 '' ⇒ 调用方退回标准 LRC（绝不把歌词搞没）。
String decodeLrcxInner(String inner) {
  if (inner.isEmpty) return '';
  List<int> bin;
  try {
    bin = base64.decode(inner);
  } catch (_) {
    return '';
  }
  if (bin.isEmpty) return '';
  final key = utf8.encode(_lyricKey);
  final out = <int>[];
  for (var i = 0; i < bin.length; i++) {
    out.add(bin[i] ^ key[i % key.length]);
  }
  final txt = gbk.decode(out);
  return looksLikeLyric(txt) ? txt : '';
}

/// 宽松判据：有 [0 开头的行 + 至少一个逐字标签 <。
bool looksLikeLyric(String t) =>
    t.contains('[0') && t.contains('<');

// ==================== 模式过滤 / 标签剥离（纯函数）====================

/// 译文行：[..] 之后紧跟 <0,0>。
bool isTransLine(String ln) {
  final b = ln.indexOf(']');
  if (b < 0) return false;
  return ln.substring(b + 1).trimLeft().startsWith('<0,0>');
}

String _stripAngle(String s) => s.replaceAll(RegExp(r'<[^>]*>'), '').trim();

/// mode: both（原样）/ orig（去译文行）/ trans（只留译文并剥逐字标签）。
/// trans 但整份没有译文行 ⇒ 原样返回（退回原文，别给空文件）。
String filterLrcx(String text, String mode) {
  if (text.isEmpty) return text;
  if (mode != 'orig' && mode != 'trans') return text;
  final keep = <String>[];
  var hasTrans = false;
  for (final ln in text.split(RegExp(r'\r\n|\r|\n'))) {
    if (ln.isEmpty) continue;
    final tr = isTransLine(ln);
    if (tr) hasTrans = true;
    if (mode == 'orig' && !tr) keep.add(ln);
    if (mode == 'trans' && tr) keep.add(_stripAngle(ln));
  }
  if (mode == 'trans' && (!hasTrans || keep.isEmpty)) return text;
  return keep.map((k) => '$k\r\n').join();
}

/// 整份文本剥掉逐字标签（落盘 .lrc 用；空行跳过）。
String stripTagsText(String text) {
  final out = <String>[];
  for (final ln in text.split(RegExp(r'\r\n|\r|\n'))) {
    if (ln.isEmpty) continue;
    out.add(_stripAngle(ln));
  }
  return out.map((k) => '$k\r\n').join();
}

// ==================== 取歌词 ====================

Future<String> _fetch(HttpSession c, String songid, {required bool lrcx}) async {
  final plain = lrcx ? '${_paramBase(songid)}&lrcx=1' : _paramBase(songid);
  try {
    final resp = await c.get('$_lyricUrl${encryptParams(plain)}',
        headers: {'User-Agent': _lyricUa, 'Referer': _lyricReferer, 'Accept': '*/*'},
        timeout: const Duration(seconds: 15));
    if (!resp.ok) return '';
    final inner = unzipBody(resp.bodyBytes);
    if (inner == null) return '';
    if (lrcx) return decodeLrcxInner(utf8.decode(inner, allowMalformed: true));
    return gbk.decode(inner);
  } catch (_) {
    return '';
  }
}

/// 先试逐字版（有就用）；解不出 ⇒ 退回标准 LRC。返回 [过滤后的文本, 是否逐字版, 过滤前原文]。
Future<(String, bool, String)> fetchKuwoLyricParts(
    HttpSession c, String songid, String mode) async {
  if (songid.isEmpty) return ('', false, '');
  var raw = await _fetch(c, songid, lrcx: true);
  var wordy = raw.isNotEmpty;
  if (raw.isEmpty) raw = await _fetch(c, songid, lrcx: false);
  if (raw.isEmpty) return ('', false, '');
  final filtered = filterLrcx(raw, mode);
  final clean = stripTagsText(filtered);
  if (clean.isEmpty) return ('', false, '');
  return (clean, wordy && mode != 'trans' && filtered.contains('<'), filtered);
}

/// 直接返回可落盘的 .lrc 文本；逐字旁车由调用方用 fetchKuwoLyricParts 取。
Future<String> fetchKuwoLyric(HttpSession c, String songid, String mode) async {
  return (await fetchKuwoLyricParts(c, songid, mode)).$1;
}
