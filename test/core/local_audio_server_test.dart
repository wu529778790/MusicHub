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

  group('格式提示（macOS AVFoundation 不嗅探 HTTP 字节流内容）', () {
    test('按扩展名给 MIME，表外/无扩展名回落 octet-stream', () {
      expect(audioMimeTypeFor('/a/b/晴天 - 周杰伦.flac'), 'audio/flac');
      expect(audioMimeTypeFor('song.MP3'), 'audio/mpeg');
      expect(audioMimeTypeFor(r'C:\x\y.m4a'), 'audio/mp4');
      expect(audioMimeTypeFor('song.unknown'), 'application/octet-stream');
      expect(audioMimeTypeFor('noext'), 'application/octet-stream');
      // 只有扩展名没有主名 / 以点结尾 → 不算扩展名
      expect(audioHintExt('.flac'), '');
      expect(audioHintExt('song.'), '');
    });

    test('流 URL 带扩展名，Content-Type 是具体音频类型（AVPlayer 两处任一都能认）',
        () async {
      await File(path).writeAsString('hello');
      final url = await server.register(
          key: 'kuwo/123', filePath: path, total: () => 5, done: () => true);
      expect(url, endsWith('/stream/kuwo%2F123.flac'));
      final client = HttpClient();
      try {
        final res = await (await client.getUrl(Uri.parse(url))).close();
        expect(res.statusCode, 200);
        expect(res.headers.value(HttpHeaders.contentTypeHeader), 'audio/flac');
        expect(await res.transform(utf8.decoder).join(), 'hello');
      } finally {
        client.close(force: true);
      }
    });

    test('key 本身带点不会被误剥；带提示的未知 key 仍 404', () async {
      await File(path).writeAsString('hello');
      final url = await server.register(
          key: 'net/1.5', filePath: path, total: () => 5, done: () => true);
      // ".5" 不是音频扩展名 → 原样保留，只在末尾追加 .flac
      expect(url, endsWith('/stream/net%2F1.5.flac'));
      final client = HttpClient();
      try {
        final res = await (await client.getUrl(Uri.parse(url))).close();
        expect(res.statusCode, 200);
        expect(await res.transform(utf8.decoder).join(), 'hello');
        final port = Uri.parse(url).port;
        final bad = await client
            .getUrl(Uri.parse('http://127.0.0.1:$port/stream/nope.flac'));
        final badRes = await bad.close();
        await badRes.drain<void>();
        expect(badRes.statusCode, 404);
      } finally {
        client.close(force: true);
      }
    });

    test('非音频扩展名：URL 不加提示，Content-Type 回落 octet-stream', () async {
      final other = '${tmp.path}${Platform.pathSeparator}song.bin';
      await File(other).writeAsString('x');
      final url = await server.register(
          key: 'x/1', filePath: other, total: () => 1, done: () => true);
      expect(url, endsWith('/stream/x%2F1'));
      final client = HttpClient();
      try {
        final res = await (await client.getUrl(Uri.parse(url))).close();
        await res.drain<void>();
        expect(res.headers.value(HttpHeaders.contentTypeHeader),
            'application/octet-stream');
      } finally {
        client.close(force: true);
      }
    });
  });
}
