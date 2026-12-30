// 真接口冒烟（开发期手动跑，不进回归）：dart run tools/smoke_sources.dart [源id] [关键词]
// ignore_for_file: avoid_print
import 'package:musichub/core/sources/http_session.dart';
import 'package:musichub/core/sources/registry.dart';

Future<void> main(List<String> args) async {
  final srcId = args.isNotEmpty ? args[0] : 'kugou';
  final kw = args.length > 1 ? args[1] : '晴天 周杰伦';
  final src = sourceById(srcId);
  if (src == null) {
    print('未知源：$srcId（可选：kugou / kuwo / netease / qq）');
    return;
  }
  final c = HttpSession();
  try {
    final sw = Stopwatch()..start();
    final rows = await src.search(c, kw, 5);
    print('[${src.id}] 搜索「$kw」→ ${rows.length} 条，耗时 ${sw.elapsedMilliseconds}ms');
    for (final r in rows) {
      print('  ${r.name} - ${r.artist} | ${r.ext} ${r.sizeText} | id=${r.id} | url=${r.url.isEmpty ? '-(待取)' : '有'}');
    }
    final cand = rows.firstWhere(
      (r) => r.bytes > 0,
      orElse: () => rows.isNotEmpty ? rows.first : throw StateError('无结果'),
    );
    sw.reset();
    final url = await src.direct(c, cand.id);
    print('取直链 [${cand.name}] → ${url.isEmpty ? '(空 = 拿不到)' : url.substring(0, url.length > 80 ? 80 : url.length)}，耗时 ${sw.elapsedMilliseconds}ms');
    final cov = await src.cover(c, cand);
    print('封面 → ${cov.isEmpty ? '(空)' : cov.substring(0, cov.length > 60 ? 60 : cov.length)}');
    final lyric = await src.lyric(c, cand, 'both');
    print('歌词 → ${lyric.isEmpty ? '(无)' : '${lyric.length} 字符，首行 ${lyric.split('\n').first}'}');
  } finally {
    c.close();
  }
}
