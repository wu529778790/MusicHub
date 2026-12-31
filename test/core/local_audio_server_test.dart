import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/local_audio_server.dart';

void main() {
  late Directory tmp;
  late String path;
  late LocalAudioServer server;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('musichub_stream_');
    path = '${tmp.path}${Platform.pathSeparator}song.flac';
    server = LocalAudioServer();
  });
  tearDown(() async {
    server.close();
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('下载中半成品：先发已有字节，追加后继续发完（不提前截断）', () async {
    await File(path).writeAsString('hello');
    var done = false;
    final url = await server.register(
      key: 'net/1',
      filePath: path,
      total: () => 11,
      done: () => done,
    );
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      expect(res.statusCode, 200);
      expect(res.headers.value(HttpHeaders.contentLengthHeader), '11');
      // 模拟下载器稍后追加剩余字节并完成。
      Future<void>.delayed(const Duration(milliseconds: 200), () async {
        await File(path).writeAsString(' world', mode: FileMode.append);
        done = true;
      });
      final body = await res.transform(utf8.decoder).join();
      expect(body, 'hello world');
    } finally {
      client.close(force: true);
    }
  });

  test('Range 请求返回 206 与正确 Content-Range（seek 用）', () async {
    await File(path).writeAsString('hello world');
    final url = await server.register(
      key: 'net/2',
      filePath: path,
      total: () => 11,
      done: () => true,
    );
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=6-10');
      final res = await req.close();
      expect(res.statusCode, 206);
      expect(res.headers.value(HttpHeaders.contentRangeHeader),
          'bytes 6-10/11');
      final body = await res.transform(utf8.decoder).join();
      expect(body, 'world');
    } finally {
      client.close(force: true);
    }
  });

  test('不存在的 key 返回 404', () async {
    await File(path).writeAsString('x');
    final okUrl = await server.register(
      key: 'b',
      filePath: path,
      total: () => 1,
      done: () => true,
    );
    final port = Uri.parse(okUrl).port;
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse('http://127.0.0.1:$port/stream/nope'));
      final res = await req.close();
      await res.drain<void>();
      expect(res.statusCode, 404);
    } finally {
      client.close(force: true);
    }
  });
}
