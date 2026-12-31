import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/cover_cache.dart';
import 'package:musichub/core/sources/http_session.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  var hits = 0;
  final bytes = Uint8List.fromList(List<int>.generate(1024, (i) => i % 251));

  setUp(() async {
    hits = 0;
    dir = await Directory.systemTemp.createTemp('musichub_covers_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits++;
      req.response.statusCode = 200;
      req.response.add(bytes);
      await req.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('封面字节：首次走网络并写盘，冷启动新实例直接命中磁盘不再请求', () async {
    final url = 'http://127.0.0.1:${server.port}/cover.jpg';
    final c1 = CoverCache(HttpSession(), dir: () async => dir);
    final b1 = await c1.bytesOf(url);
    expect(b1, bytes);
    expect(hits, 1);

    // 等后台写盘落定
    var found = false;
    for (var i = 0; i < 40 && !found; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
      final cacheDir = Directory('${dir.path}/musichub_cover_cache');
      if (await cacheDir.exists()) {
        found = (await cacheDir.list().toList())
            .any((e) => e.path.endsWith('.img'));
      }
    }
    expect(found, isTrue, reason: '封面应写入磁盘缓存');

    // 新实例 = 冷启动：内存空，但磁盘有 → 不再打网络
    final c2 = CoverCache(HttpSession(), dir: () async => dir);
    final b2 = await c2.bytesOf(url);
    expect(b2, bytes);
    expect(hits, 1);
  });
}
