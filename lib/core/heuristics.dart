/// 内容启发式 —— 旧版 dl_engine.leno 踩坑沉淀的纯函数。
///
/// 试听片段判据：付费曲的第三方直链有时是 30 秒试听片段，但它**有直链、也有体积**，
/// 只按"有没有体积"过滤会把它当正常歌留下。判据 = 声明时长 vs 实际字节数的比值
/// 明显偏低：lossy < 5.5 KB/s（≈44kbps，正常音乐最低 48~64kbps）、
/// 无损 < 20 KB/s（≈160kbps）。时长 < 60s 不判（真短歌/间奏）、体积未知不判
/// （宁可不杀，也不误伤）。
library;

import 'song.dart';

const int _minBpsLossy = 5500;
const int _minBpsLossless = 20000;

bool _isLosslessExt(String ext) {
  switch (ext.toLowerCase()) {
    case 'flac':
    case 'wav':
    case 'ape':
      return true;
    default:
      return false;
  }
}

bool isTrialClip({
  required int durationSeconds,
  required int bytes,
  required String ext,
}) {
  if (durationSeconds < 60 || bytes <= 0) return false;
  final minBps = _isLosslessExt(ext) ? _minBpsLossless : _minBpsLossy;
  return bytes < durationSeconds * minBps;
}

/// 时长字段可能是 "03:45" 或秒数；解析失败返回 0（不判）。
int parseDurationSeconds(String duration) {
  final t = duration.trim();
  if (t.isEmpty) return 0;
  final onlyDigits = int.tryParse(t);
  if (onlyDigits != null) return onlyDigits;
  final parts = t.split(':');
  if (parts.isEmpty || parts.length > 3) return 0;
  var seconds = 0;
  for (final p in parts) {
    final v = int.tryParse(p.trim());
    if (v == null) return 0;
    seconds = seconds * 60 + v;
  }
  return seconds;
}

/// 时长展示文本：纯秒数 "228" → "3:48"；已是 mm:ss 或无法解析原样返回。
String formatDurationText(String duration) {
  final t = duration.trim();
  if (t.isEmpty) return '';
  final secs = int.tryParse(t);
  if (secs == null || secs < 0) return t;
  final m = secs ~/ 60;
  final s = secs % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// 落盘文件长度是否与声明体积相符（已完成下载判据）。
/// 源给的 size 是两位小数四舍五入（如 52.83 MB），实际文件常差几百字节到几 KB
/// （实测 晴天 声明 55396270 / 实际 55397039）；误差在 16KB 内视为完整落盘，
/// 超出视为半成品/文件不符。
bool isCompleteFileSize(int actual, int expected) {
  if (actual <= 0) return false;
  if (expected <= 0) return true;
  return (actual - expected).abs() <= 16 * 1024;
}

/// 单行是否可播：有体积（拿得到直链）且不是试听片段。
bool isPlayableRow(Song r) {
  if (!r.hasSize) return false;
  return !isTrialClip(
    durationSeconds: parseDurationSeconds(r.duration),
    bytes: r.bytes,
    ext: r.ext,
  );
}

/// 收尾：没有体积（= 拿不到直链）与试听片段的行不入表。
List<Song> keepDownloadable(Iterable<Song> rows) {
  return rows.where(isPlayableRow).toList();
}
