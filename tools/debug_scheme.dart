// 临时诊断：晴天直链的协议形态 + http/https 双通测试（用后即删）。
// ignore_for_file: avoid_print
import 'dart:io';
import 'package:musichub/core/sources/http_session.dart';
import 'package:musichub/core/sources/registry.dart';

Future<int> probe(String url) async {
  final req = await HttpClient()
      .getUrl(Uri.parse(url));
  req.headers.set('Range', 'bytes=0-63');
  req.headers.set('User-Agent', 'MusicHub');
  final res = await req.close().timeout(const Duration(seconds: 10));
  await res.drain();
  return res.statusCode;
}

Future<void> main(List<String> args) async {
  final srcId = args[0];
  final kw = args.length > 1 ? args[1] : '晴天 周杰伦';
  final src = sourceById(srcId)!;
  final c = HttpSession();
  final rows = await src.search(c, kw, 5);
  final cand = rows.firstWhere((r) => r.bytes > 0, orElse: () => rows.first);
  final url = await src.direct(c, cand.id);
  print('[$srcId] ${cand.name} url=$url');
  if (url.isEmpty) return;
  final httpsUrl = url.replaceFirst('http://', 'https://');
  if (url.startsWith('https://')) {
    print('已是 https');
    return;
  }
  try {
    print('http  → ${await probe(url)}');
  } catch (e) {
    print('http  → 异常 $e');
  }
  try {
    print('https → ${await probe(httpsUrl)}');
  } catch (e) {
    print('https → 异常 $e');
  }
  c.close();
}
