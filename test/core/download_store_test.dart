import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/download_manager.dart';
import 'package:musichub/core/download_store.dart';
import 'package:musichub/core/song.dart';
import 'package:musichub/core/sources/http_session.dart';

void main() {
  const a = Song(
      id: '1', name: '晴天', artist: '周杰伦', src: 'kuwo', ext: 'flac', bytes: 1 << 20);
  const b = Song(
      id: '2', name: '稻香', artist: '周杰伦', src: 'qq', ext: 'mp3', bytes: 1 << 20);

  group('DownloadedRecord 序列化', () {
    test('round trip 保留歌与路径', () {
      const r = DownloadedRecord(song: a, filePath: '/tmp/a.flac', bytes: 10);
      final back =
          DownloadedRecord.fromJson(jsonDecode(jsonEncode(r.toJson())));
      expect(back, isNotNull);
      expect(back!.song.id, '1');
      expect(back.filePath, '/tmp/a.flac');
      expect(back.bytes, 10);
    });

    test('脏记录丢弃', () {
      expect(DownloadedRecord.fromJson(null), isNull);
      expect(DownloadedRecord.fromJson({'song': a.toJson()}), isNull); // 缺路径
      expect(
          DownloadedRecord.fromJson(
              {'song': {'id': ''}, 'filePath': '/tmp/x'}),
          isNull);
    });
  });

  group('DownloadStore 落盘', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('musichub_dl_');
    });
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('无文件返回空；保存后读回一致', () async {
      final store = DownloadStore(dir: () async => tmp);
      expect(await store.load(), isEmpty);
      await store.save(const [
        DownloadedRecord(song: a, filePath: '/tmp/a.flac', bytes: 10),
      ]);
      final back = await store.load();
      expect(back.length, 1);
      expect(back.first.song.name, '晴天');
    });

    test('损坏 JSON 按空继续（不抛异常）', () async {
      await File('${tmp.path}${Platform.pathSeparator}musichub_downloads.json')
          .writeAsString('not json');
      final store = DownloadStore(dir: () async => tmp);
      expect(await store.load(), isEmpty);
    });
  });

  group('DownloadManager 重启恢复', () {
    late Directory tmp;
    late HttpSession session;
    late DownloadStore store;
    late DownloadManager dm;
    late String filePath;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('musichub_dl2_');
      session = HttpSession();
      store = DownloadStore(dir: () async => tmp);
      dm = DownloadManager(session: session, store: store);
      filePath = '${tmp.path}${Platform.pathSeparator}晴天.flac';
    });
    tearDown(() async {
      dm.dispose();
      session.close();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('文件存在且体积吻合（容忍源声明误差）才恢复为已完成任务', () async {
      // 实测源声明 55396270、实际 55397039（差 769 字节）仍应视为同一完整文件
      await File(filePath).writeAsBytes(List.filled((1 << 20) + 769, 1));
      await store.save([
        DownloadedRecord(song: a, filePath: filePath, bytes: 1 << 20),
      ]);
      await dm.load();
      final job = dm.jobOf(a);
      expect(job, isNotNull);
      expect(job!.state, JobState.done);
      expect(job.filePath, filePath);
      expect(job.received, (1 << 20) + 769);
    });

    test('文件缺失或大小不符不恢复', () async {
      await store.save([
        const DownloadedRecord(
            song: a, filePath: '/no/such/file.flac', bytes: 1 << 20),
      ]);
      await dm.load();
      expect(dm.jobOf(a), isNull);

      // 半成品（差了几百 KB，超出容忍范围）不恢复
      await File(filePath).writeAsBytes(List.filled(200000, 1));
      await store.save([
        DownloadedRecord(song: b, filePath: filePath, bytes: 200000),
      ]);
      await dm.load();
      expect(dm.jobOf(b), isNull);
    });

    test('remove 删除任务与落盘文件并同步持久化', () async {
      await File(filePath).writeAsBytes(List.filled(1 << 20, 1));
      await store.save([
        DownloadedRecord(song: a, filePath: filePath, bytes: 1 << 20),
      ]);
      await dm.load();
      expect(dm.jobOf(a)?.state, JobState.done);
      await dm.remove(a);
      expect(dm.jobOf(a), isNull);
      expect(await File(filePath).exists(), isFalse);
      for (var i = 0; i < 20; i++) {
        if ((await store.load()).isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(await store.load(), isEmpty);
    });
  });
}
