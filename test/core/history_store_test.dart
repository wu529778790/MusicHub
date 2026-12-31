import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/history_store.dart';
import 'package:musichub/core/song.dart';

Song song(String id, {String name = ''}) => Song(
      id: id,
      name: name.isEmpty ? '歌$id' : name,
      artist: '手$id',
      src: 'kugou',
    );

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('musichub_history_');
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('搜索历史：去重置顶、上限截断、落盘可恢复、删除与清空', () async {
    final s = SearchHistoryStore(dir: () async => dir, maxItems: 3);
    await s.load();
    expect(s.terms, isEmpty);

    await s.add('周杰伦');
    await s.add(' 晴天 '); // 首尾空白被裁掉
    await s.add('周杰伦'); // 已有词挪到最前
    await s.add('林俊杰');
    await s.add('邓紫棋'); // 超过 3 条丢最旧（晴空？不，是 周杰伦 最旧）
    expect(s.terms, ['邓紫棋', '林俊杰', '周杰伦']);

    // 重新加载能读回
    final s2 = SearchHistoryStore(dir: () async => dir, maxItems: 3);
    await s2.load();
    expect(s2.terms, ['邓紫棋', '林俊杰', '周杰伦']);

    await s2.remove('林俊杰');
    expect(s2.terms, ['邓紫棋', '周杰伦']);
    await s2.clear();
    expect(s2.terms, isEmpty);

    final s3 = SearchHistoryStore(dir: () async => dir, maxItems: 3);
    await s3.load();
    expect(s3.terms, isEmpty);
  });

  test('最近播放：最新在前、同首不重复、上限截断、损坏文件按空继续', () async {
    final r = RecentPlayedStore(dir: () async => dir, maxItems: 2);
    await r.load();
    await r.add(song('a'));
    await r.add(song('b'));
    await r.add(song('a')); // 挪到最前
    expect(r.songs.map((e) => e.id), ['a', 'b']);
    await r.add(song('c')); // 截断最旧的 b
    expect(r.songs.map((e) => e.id), ['c', 'a']);

    final r2 = RecentPlayedStore(dir: () async => dir, maxItems: 2);
    await r2.load();
    expect(r2.songs.map((e) => e.id), ['c', 'a']);
    expect(r2.songs.first.name, '歌c');

    // 坏文件：不抛异常，按空继续
    await File('${dir.path}/musichub_recent_played.json')
        .writeAsString('{not json');
    final r3 = RecentPlayedStore(dir: () async => dir);
    await r3.load();
    expect(r3.songs, isEmpty);
    expect(r3.loaded, isTrue);
  });
}
