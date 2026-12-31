/// 直链失效自愈测试 —— 行内 URL（搜索时抓的）挂久了过期，
/// 下载失败须自动换新鲜直链重试一次，而不是把错误甩给用户。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/download_manager.dart';
import 'package:musichub/core/download_store.dart';
import 'package:musichub/core/song.dart';
import 'package:musichub/core/sources/http_session.dart';

void main() {
  final data = Uint8List.fromList(
      List<int>.generate(300 * 1024, (i) => i % 256)); // 单分片

  /// 坏 CDN：一律 403（模拟过期的行内直链）。
  Future<HttpServer> serve403() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.statusCode = 403;
      await req.response.close();
    });
    return server;
  }

  /// 好 CDN：200 全量回（数据 < 1MB 单分片，无需 Range 支持）。
  Future<HttpServer> serveOk() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.statusCode = 200;
      req.response.headers.set('Content-Length', '${data.length}');
      req.response.add(data);
      await req.response.close();
    });
    return server;
  }

  test('行内直链失效（403）⇒ 自动换新鲜直链重试一次并完成下载', () async {
    final bad = await serve403();
    final good = await serveOk();
    final dir = await Directory.systemTemp.createTemp('dl_retry_test');
    var directCalls = 0;

    final mgr = DownloadManager(
        session: HttpSession(), store: DownloadStore(dir: () async => dir))
      ..outDir = dir.path
      ..directResolver = (song) async {
        directCalls += 1;
        return 'http://127.0.0.1:${good.port}/fresh';
      };

    final song = Song(
      id: 's1',
      name: '歌',
      artist: '手',
      ext: 'mp3',
      // 搜索时抓到的直链指向已失效的坏 CDN
      url: 'http://127.0.0.1:${bad.port}/stale',
    );
    await mgr.start(song);

    final job = mgr.jobOf(song);
    expect(job!.state, JobState.done, reason: '失效直链应换新链重试成功');
    expect(directCalls, 1, reason: '只应现取一次直链');
    expect(await File(job.filePath).length(), data.length);

    await bad.close(force: true);
    await good.close(force: true);
    await dir.delete(recursive: true);
  });

  test('行内直链可用时不现取直链，直接下载成功', () async {
    final good = await serveOk();
    final dir = await Directory.systemTemp.createTemp('dl_retry_test');

    final mgr = DownloadManager(
        session: HttpSession(), store: DownloadStore(dir: () async => dir))
      ..outDir = dir.path
      ..directResolver = (song) async {
        fail('行内直链可用时不应现取直链');
      };

    final song = Song(
      id: 's2',
      name: '歌',
      artist: '手',
      ext: 'mp3',
      url: 'http://127.0.0.1:${good.port}/ok',
    );
    await mgr.start(song);

    expect(mgr.jobOf(song)!.state, JobState.done);
    expect(await File(mgr.jobOf(song)!.filePath).length(), data.length);

    await good.close(force: true);
    await dir.delete(recursive: true);
  });
}
