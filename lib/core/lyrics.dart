/// 歌词文本处理（旧版 lyric_parse.leno / kuwo_lyric.leno 的最小移植）。
///
/// 约定沿旧版：落盘的 `.lrc` 不带逐字标签（跟唱用的逐字时间另存 `.lrcx` 旁车）。
library;

/// 逐字时间标签，如 [00:12.34]<00:12.34>你<00:12.80>好。
final RegExp _wordTag = RegExp(r'<\d{1,3}:\d{1,2}(?:\.\d{1,3})?>');

/// 剥掉逐字标签，保留行级时间戳与文本 —— .lrcx → .lrc。
String stripWordTags(String text) => text.replaceAll(_wordTag, '');

/// 按 mode 过滤 lrcx 行。约定（与旧版 LYRIC_MODE 口径一致）：
///   both = 原文 + 译文都留；orig = 只留原文；trans = 只留译文。
/// 行标记：译文行以 `/` 开头（旧版各源 lyric 模块拼行时的统一格式）。
String filterLrcxByMode(String lrcx, String mode) {
  if (mode == 'both' || mode.isEmpty) return lrcx;
  final keepTrans = mode == 'trans';
  final out = <String>[];
  for (final line in lrcx.split(RegExp(r'\r\n|\r|\n'))) {
    final isTrans = line.trimLeft().startsWith('/');
    if (isTrans == keepTrans) out.add(line);
  }
  return out.join('\n');
}
