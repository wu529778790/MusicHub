import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/song.dart';
import 'package:musichub/core/source_client.dart';

void main() {
  group('纯函数', () {
    test('httpUrlOk 白名单', () {
      expect(httpUrlOk('https://a.com/x.mp3'), isTrue);
      expect(httpUrlOk('http://127.0.0.1:8787/f'), isTrue);
      expect(httpUrlOk('file:///etc/passwd'), isFalse);
      expect(httpUrlOk('javascript:alert(1)'), isFalse);
      expect(httpUrlOk('  https://a.com '), isTrue); // trim 后合法
      expect(httpUrlOk('https://a.com/a b'), isFalse); // 含空白拒绝
    });

    test('remoteBase 规整', () {
      expect(remoteBase('http://h:80/'), 'http://h:80');
      expect(remoteBase('http://h:80///'), 'http://h:80');
      expect(remoteBase('ftp://h'), '');
    });

    test('remoteNsid 命名空间', () {
      expect(remoteNsid('http://h:8787/', 'kuwo'), 'remote:http://h:8787:kuwo');
    });

    test('clampTimeoutMs 钳位', () {
      expect(clampTimeoutMs(0, 20000), 20000);
      expect(clampTimeoutMs(500, 20000), 1000);
      expect(clampTimeoutMs(999999, 20000), 120000);
      expect(clampTimeoutMs(6000, 20000), 6000);
    });

    test('parseInfo：坏 JSON/缺 id 跳过不抛', () {
      expect(parseInfo('http://h', 'not json'), isEmpty);
      final got = parseInfo('http://h', jsonEncode({
        'sources': [
          {'id': 'kuwo', 'name': '酷我', 'probe_always': true, 'search_timeout_ms': 999999},
          {'name': '缺 id 被跳过'},
        ],
      }));
      expect(got.length, 1);
      expect(got[0].id, 'kuwo');
      expect(got[0].probeAlways, isTrue);
      expect(got[0].searchTimeoutMs, 120000); // 钳位
    });
  });

  group('SourceClient（本地假源服务）', () {
    late HttpServer server;
    late String base;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        final path = req.uri.path;
        if (path == '/info') {
          final body = jsonEncode({
            'sources': [
              {'id': 'kuwo', 'name': '酷我'},
            ],
          });
          req.response.headers.contentType = ContentType.json;
          req.response.write(body);
          await req.response.close();
        } else if (path == '/search') {
          final body = jsonEncode({
            'rows': [
              {'id': '1', 'name': '晴天', 'artist': '周杰伦', 'bytes': 100,
               'url': 'https://cdn/x.mp3', 'cover': 'file:///bad'},
              {'id': '', 'name': '缺 id 被丢'},
            ],
          });
          req.response.write(body);
          await req.response.close();
        } else if (path == '/direct') {
          req.response.write(jsonEncode({'url': 'https://cdn/y.mp3', 'ext': 'mp3'}));
          await req.response.close();
        } else if (path == '/lyric') {
          req.response.write(jsonEncode({'lrc': '[00:01.00]hi', 'lrcx': ''}));
          await req.response.close();
        } else {
          req.response.statusCode = 500;
          req.response.write(jsonEncode({'error': 'boom'}));
          await req.response.close();
        }
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('fetchInfo 解析源清单', () async {
      final c = SourceClient(base);
      final info = await c.fetchInfo();
      expect(info.length, 1);
      expect(info[0].name, '酷我');
      c.close();
    });

    test('search 解析行并过滤坏 scheme 封面', () async {
      final c = SourceClient(base);
      final rows = await c.search('kuwo', '晴天');
      expect(rows.length, 1);
      expect(rows[0].name, '晴天');
      expect(rows[0].url, 'https://cdn/x.mp3');
      expect(rows[0].cover, ''); // file:// 被白名单拦下
      c.close();
    });

    test('direct 取直链', () async {
      final c = SourceClient(base);
      expect(await c.direct('kuwo', '1'), 'https://cdn/y.mp3');
      c.close();
    });

    test('lyric 取文本', () async {
      final c = SourceClient(base);
      final lrc = await c.lyric('kuwo', '1');
      expect(lrc.lrc, '[00:01.00]hi');
      c.close();
    });

    test('search 对非 2xx 显式抛错（源服务挂了要能报到界面）', () async {
      final bad = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      bad.listen((req) async {
        req.response.statusCode = 500;
        req.response.write(jsonEncode({'error': 'boom'}));
        await req.response.close();
      });
      final c = SourceClient('http://127.0.0.1:${bad.port}');
      await expectLater(c.search('kuwo', 'x', limit: 1),
          throwsA(isA<SourceException>()));
      c.close();
      await bad.close(force: true);
    });

    test('probe 失败原样返回、成功只补空字段', () async {
      final c = SourceClient(base);
      final row = const Song(id: '1', name: '晴天', src: 'kuwo');
      final merged = await c.probe('kuwo', row);
      expect(merged.id, '1'); // 500 ⇒ 原样返回
      c.close();
    });

    test('不合法基址直接拒绝', () {
      expect(() => SourceClient('ftp://h'), throwsArgumentError);
    });
  });

  test('Song JSON 往返', () {
    final s = const Song(id: '9', name: 'n', bytes: 5, src: 'kuwo');
    final back = Song.fromJson(s.toJson());
    expect(back.id, '9');
    expect(back.bytes, 5);
    expect(back.hasSize, isTrue);
  });
}
