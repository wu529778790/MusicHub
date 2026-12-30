/// 真接口下载冒烟：搜索 → 取直链 → 下载引擎落盘 → 校验音频魔数。
/// 用法：dart run tools/smoke_download.dart [源id] [关键词]
library;

import 'dart:io';

import 'package:musichub/core/downloader.dart';
import 'package:musichub/core/sources/http_session.dart';
import 'package:musichub/core/sources/registry.dart';

void main(List<String> args) async {
  final srcId = args.isNotEmpty ? args[0] : 'kuwo';
  final kw = args.length > 1 ? args[1] : '晴天';
  final src = sourceById(srcId);
  if (src == null) {
    stderr.writeln('未知源：$srcId（可选 kuwo/kugou/netease/qq）');
    exit(2);
  }
  final session = HttpSession();
  final rows = await src.search(session, kw, 5);
  stdout.writeln('[$srcId] 搜索「$kw」→ ${rows.length} 条');

  for (final r in rows) {
    final url = r.url.isNotEmpty ? r.url : await src.direct(session, r.id);
    if (url.isEmpty) {
      stdout.writeln('跳过（无直链）：${r.name} - ${r.artist}');
      continue;
    }
    final ext = r.ext.isEmpty ? 'mp3' : r.ext;
    final path =
        'build/smoke/${r.name}_${r.artist}.$ext'.replaceAll(RegExp(r'\s'), '_');
    final dl = Downloader();
    final sw = Stopwatch()..start();
    final file = await dl.download(url, path);
    sw.stop();
    final bytes = await file.length();
    final head = await file
        .openRead(0, 4)
        .fold<List<int>>([], (a, b) => a..addAll(b));
    final magic = String.fromCharCodes(head);
    final secs = sw.elapsedMilliseconds / 1000;
    stdout.writeln(
        '下载成功：${file.path}\n  $bytes 字节，$secs 秒（${(bytes / secs / 1048576).toStringAsFixed(2)} MB/s），头部 4 字节：$magic');
    dl.close();
    session.close();
    return;
  }
  stdout.writeln('全部无直链');
  session.close();
}
