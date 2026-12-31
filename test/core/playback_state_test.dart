import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/atomic_write.dart';
import 'package:musichub/core/playback_state.dart';
import 'package:musichub/core/song.dart';

void main() {
  const a = Song(
      id: '1', name: '晴天', artist: '周杰伦', src: 'kugou', ext: 'flac');
  const b = Song(id: '2', name: '稻香', artist: '周杰伦', src: 'qq', ext: 'mp3');

  group('PlaybackState 序列化', () {
    test('round trip 保留当前歌/队列/指针/进度', () {
      const st = PlaybackState(
        current: b,
        queue: [a, b],
        queueIndex: 1,
        position: Duration(milliseconds: 65000),
      );
      final back =
          PlaybackState.fromJson(jsonDecode(jsonEncode(st.toJson())));
      expect(back, isNotNull);
      expect(back!.current!.id, '2');
      expect(back.queue.map((e) => e.id), ['1', '2']);
      expect(back.queueIndex, 1);
      expect(back.position, const Duration(milliseconds: 65000));
    });

    test('缺当前歌或脏数据返回 null', () {
      expect(PlaybackState.fromJson(null), isNull);
      expect(PlaybackState.fromJson('oops'), isNull);
      expect(PlaybackState.fromJson({'current': null}), isNull);
      expect(PlaybackState.fromJson({'current': {'id': ''}}), isNull);
    });

    test('队列脏元素剔除；指针越界回退到匹配 current 的行；负进度归零', () {
      final raw = {
        'current': b.toJson(),
        'queue': [b.toJson(), 'junk', 42, a.toJson()],
        'queueIndex': 99,
        'positionMs': -5,
      };
      final st = PlaybackState.fromJson(raw)!;
      expect(st.queue.length, 2);
      expect(st.queueIndex, 0);
      expect(st.position, Duration.zero);
    });

    test('current 不在队列里时指针归 -1', () {
      final st = PlaybackState.fromJson({
        'current': b.toJson(),
        'queue': [a.toJson()],
        'queueIndex': 0,
      })!;
      expect(st.queueIndex, -1);
    });

    test('positionMs 非法字符串回落 0；数字字符串可解析', () {
      expect(
          PlaybackState.fromJson(
                  {'current': a.toJson(), 'positionMs': 'abc'})!
              .position,
          Duration.zero);
      expect(
          PlaybackState.fromJson(
                  {'current': a.toJson(), 'positionMs': '3000'})!
              .position,
          const Duration(seconds: 3));
    });
  });

  group('atomicWriteString', () {
    test('覆盖旧内容且不残留 .tmp，旧文件损坏也能替换', () async {
      final tmp = await Directory.systemTemp.createTemp('musichub_atomic_');
      final f = File('${tmp.path}${Platform.pathSeparator}a.json');
      await atomicWriteString(f, 'old');
      await atomicWriteString(f, 'new');
      expect(await f.readAsString(), 'new');
      expect(await File('${f.path}.tmp').exists(), isFalse);
      await tmp.delete(recursive: true);
    });
  });

  group('PlaybackStore 落盘', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('musichub_pb_');
    });
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('保存后读回一致；无文件返回 null', () async {
      final store = PlaybackStore(dir: () async => tmp);
      expect(await store.load(), isNull);
      const st = PlaybackState(
        current: a,
        queue: [a, b],
        queueIndex: 0,
        position: Duration(seconds: 12),
      );
      await store.save(st);
      final back = await store.load();
      expect(back!.current!.id, '1');
      expect(back.queue.length, 2);
      expect(back.position, const Duration(seconds: 12));
    });

    test('损坏 JSON 按无状态继续（不抛异常）', () async {
      await File('${tmp.path}${Platform.pathSeparator}musichub_playback.json')
          .writeAsString('{bad json');
      final store = PlaybackStore(dir: () async => tmp);
      expect(await store.load(), isNull);
    });

    test('并发连续保存串行完成，最终为最后一次', () async {
      final store = PlaybackStore(dir: () async => tmp);
      await Future.wait([
        for (var i = 1; i <= 10; i++)
          store.save(PlaybackState(
            current: Song(id: '$i', name: '歌$i', src: 'kugou'),
            position: Duration(seconds: i),
          )),
      ]);
      final back = await store.load();
      expect(back!.current!.id, '10');
      expect(back.position, const Duration(seconds: 10));
    });
  });
}
