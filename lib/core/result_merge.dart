/// 搜索结果合并 —— 同名同歌手（name|artist）视为同一首，跨源只留一条，
/// 但不再"先到先得"：后到的版本音质更好时原地替换（无损优先，其次体积更大）。
library;

import 'song.dart';

String searchRowKey(Song s) => '${s.name}|${s.artist}';

bool _isLossless(Song s) {
  final e = s.ext.toLowerCase();
  return e == 'flac' || e == 'ape' || e == 'wav';
}

/// candidate 是否比 current 更值得留下：无损 > 有损；同档比体积（有字节数据才算）。
bool isBetterSearchRow(Song candidate, Song current) {
  final cLossless = _isLossless(candidate);
  final curLossless = _isLossless(current);
  if (cLossless != curLossless) return cLossless;
  final cb = candidate.bytes;
  final curB = current.bytes;
  if (cb > 0 && curB > 0 && cb > curB) return true;
  return false;
}

/// 按出现顺序合并：同 key 只留最优的一行，位置保持在首次出现处（不跳动）。
List<Song> mergeSearchRows(Iterable<Song> rows) {
  final out = <Song>[];
  final indexByKey = <String, int>{};
  for (final r in rows) {
    final k = searchRowKey(r);
    final i = indexByKey[k];
    if (i == null) {
      indexByKey[k] = out.length;
      out.add(r);
    } else if (isBetterSearchRow(r, out[i])) {
      out[i] = r;
    }
  }
  return out;
}
