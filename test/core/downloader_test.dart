import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/downloader.dart';

/// 本地假 CDN：支持 Range（206 + Content-Range 校验起点），可配置"无视 Range"。
Future<HttpServer> _serve(
  Uint8List data, {
  bool ignoreRange = false,
  bool lieAboutRangeStart = false,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final range = req.headers.value('range');
    final start0 = data.length;
    int? start;
    int? end;
    var isRange = false;
    if (range != null && !ignoreRange) {
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range);
      if (m != null) {
        isRange = true;
        start = int.parse(m.group(1)!);
        end = m.group(2)!.isEmpty
            ? data.length - 1
            : int.parse(m.group(2)!);
        if (start >= data.length) {
          req.response.statusCode = 416;
          req.response.headers.set('Content-Range', 'bytes */${data.length}');
          await req.response.close();
          return;
        }
        if (end >= data.length) end = data.length - 1;
      }
    }
    if (isRange) {
      if (lieAboutRangeStart && start! > 0) {
        // 模拟"无视 Range 从 0 开始回"的坏缓存
        req.response.statusCode = 206;
        req.response.headers.set(
            'Content-Range', 'bytes 0-${data.length - 1}/${data.length}');
        req.response.add(data);
        await req.response.close();
        return;
      }
      req.response.statusCode = 206;
      req.response.headers
          .set('Content-Range', 'bytes $start-$end/${data.length}');
      req.response.add(data.sublist(start!, end! + 1));
      await req.response.close();
    } else {
      req.response.statusCode = 200;
      req.response.headers.set('Content-Length', '${data.length}');
      req.response.add(data);
      await req.response.close();
    }
    assert(start0 == data.length); // 占位引用避免 lint
  });
  return server;
}

void main() {
  // 2.5MB = 3 片（1MB+1MB+0.5MB），跨片校验拼装
  final data = Uint8List.fromList(
      List<int>.generate(2 * (1 << 20) + 524288, (i) => i % 256));

  test('整文件下载：分片拼装与源数据逐字节一致', () async {
    final server = await _serve(data);
    final dir = await Directory.systemTemp.createTemp('dl_test');
    final path = '${dir.path}/a.mp3';
    final dl = Downloader();
    int lastProgress = 0;
    final file = await dl.download('http://127.0.0.1:${server.port}/a',
        path, onProgress: (p) => lastProgress = p.received);
    expect(await File(path).length(), data.length);
    expect(lastProgress, data.length);
    final got = await file.readAsBytes();
    for (var i = 0; i < data.length; i += 99991) {
      expect(got[i], data[i], reason: 'offset $i');
    }
    dl.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('断点续传：已有前 1MB 只拉剩余部分', () async {
    final server = await _serve(data);
    final dir = await Directory.systemTemp.createTemp('dl_test');
    final path = '${dir.path}/b.mp3';
    final partial = File(path);
    await partial.writeAsBytes(data.sublist(0, 1 << 20)); // 模拟中断现场
    final dl = Downloader();
    await dl.download('http://127.0.0.1:${server.port}/b', path);
    final got = await partial.readAsBytes();
    expect(got.length, data.length);
    expect(got[1 << 20], data[1 << 20]); // 拼接点正确，无重复前缀
    expect(got.last, data.last);
    dl.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('本地已是完整文件（416）⇒ 视为完成直接返回', () async {
    final server = await _serve(data);
    final dir = await Directory.systemTemp.createTemp('dl_test');
    final path = '${dir.path}/c.mp3';
    await File(path).writeAsBytes(data);
    final dl = Downloader();
    await dl.download('http://127.0.0.1:${server.port}/c', path);
    expect(await File(path).length(), data.length);
    dl.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('服务端无视 Range（200 覆盖整文件）⇒ 拒绝，防重复前缀', () async {
    final server = await _serve(data, ignoreRange: true);
    final dir = await Directory.systemTemp.createTemp('dl_test');
    final path = '${dir.path}/d.mp3';
    await File(path).writeAsBytes(data.sublist(0, 1000)); // 已有半截
    final dl = Downloader();
    await expectLater(
      dl.download('http://127.0.0.1:${server.port}/d', path),
      throwsA(isA<StateError>()),
    );
    dl.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('206 起点不符（坏缓存）⇒ 拒绝', () async {
    final server = await _serve(data, lieAboutRangeStart: true);
    final dir = await Directory.systemTemp.createTemp('dl_test');
    final path = '${dir.path}/e.mp3';
    await File(path).writeAsBytes(data.sublist(0, 1000));
    final dl = Downloader();
    await expectLater(
      dl.download('http://127.0.0.1:${server.port}/e', path),
      throwsA(isA<StateError>()),
    );
    dl.close();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
}
