/// 命名层 —— 旧版 dl_naming.leno + kuwo_core.sanitizefilename 的 Dart 移植。
///
/// 歌名/歌手来自不可信远端，落盘前必须消毒（旧版 2026-12-29 加固的六类边界全保留）：
///   ① Windows 非法字符 `\ / : * ? " < > |` → `_`
///   ② 控制字符（0x00–0x1F、0x7F）→ `_`
///   ③ 去首尾空白与尾部点（Windows 会静默吃掉尾点，写名与实名不一致）
///   ④ 字节长度上限 120（留扩展名与路径余量；按字符边界截，不切坏 UTF-8）
///   ⑤ Windows 保留设备名（CON/PRN/AUX/NUL/COM1-9/LPT1-9，带扩展名也非法）→ 前缀 `_`
///   ⑥ 空 / "." / ".." → "untitled"
library;

import 'song.dart';

const int kMaxFilenameBytes = 120;

final RegExp _reservedDevice =
    RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\..*)?$', caseSensitive: false);

/// 文件名消毒（与 legacy test_filename.leno 全量用例同口径）。
String sanitizeFilename(String raw) {
  // ① + ② 非法字符与控制字符 → "_"
  final buf = StringBuffer();
  for (final code in raw.codeUnits) {
    const illegal = r'\/:*?"<>|';
    final isIllegal = illegal.contains(String.fromCharCode(code));
    final isCtrl = code <= 0x1F || code == 0x7F;
    buf.write((isIllegal || isCtrl) ? '_' : String.fromCharCode(code));
  }
  var s = buf.toString();

  // ③ 首尾空白 + 尾部点（尾部的点与空白交替出现也要剥干净，如 "歌名. . ."）
  s = s.trim();
  s = _stripTailJunk(s);

  // ④ 字节上限 120，按 UTF-8 字符边界截断；截断后再次出现的尾点/空白也要剥
  s = _clampBytes(s);
  s = _stripTailJunk(s);

  // ⑤ Windows 保留设备名（带扩展名也非法）
  if (_reservedDevice.hasMatch(s)) {
    s = '_$s';
  }

  // ⑥ 空 / "." / ".."（前几步剥完可能变空）
  if (s.isEmpty || s == '.' || s == '..') {
    return 'untitled';
  }
  return s;
}

/// 尾部连续的空白与点一并剥掉（Windows 会静默吃掉尾点，写名与实名不一致）。
String _stripTailJunk(String s) {
  while (s.isNotEmpty) {
    final last = s.codeUnitAt(s.length - 1);
    final isSpace = last == 0x20 || (last >= 0x09 && last <= 0x0D);
    if (last != 0x2E && !isSpace) break;
    s = s.substring(0, s.length - 1);
  }
  return s;
}

String _clampBytes(String s) {
  var bytes = 0;
  for (var i = 0; i < s.length; i++) {
    final b = s.codeUnitAt(i);
    // UTF-8 长度：ASCII 1 字节；高位代理对计 4、低位代理对计 0（一对共 4 字节）；
    // 其余 BMP 字符 3 字节
    final unitLen = b < 0x80
        ? 1
        : (b >= 0xD800 && b <= 0xDBFF)
            ? 4
            : (b >= 0xDC00 && b <= 0xDFFF) ? 0 : 3;
    if (bytes + unitLen > kMaxFilenameBytes) {
      return s.substring(0, i);
    }
    bytes += unitLen;
  }
  return s;
}

/// 歌曲行 → 消毒基名（音频与歌词共用）：`歌名 - 歌手`，歌手为空也保留 " - "
/// （与旧版 player 拆文件名的口径一致）。`order` = 'name_artist'（默认）或
/// 'artist_name'，脏值一律回落默认。
String songBaseName(Song song, {String order = 'name_artist'}) {
  final name = song.name;
  final artist = song.artist;
  final label = order == 'artist_name' ? '$artist - $name' : '$name - $artist';
  return sanitizeFilename(label);
}

/// 落盘文件名：`歌名 - 歌手.ext`；ext 缺省回退 'flac'（legacy kuwo_core.extension 口径）。
String songFilename(Song song, {String order = 'name_artist'}) {
  final ext = song.ext.isEmpty ? 'flac' : song.ext;
  return '${songBaseName(song, order: order)}.$ext';
}
