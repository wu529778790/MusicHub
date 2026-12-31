import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/home_cache.dart';
import 'package:musichub/core/home_feed.dart';
import 'package:musichub/core/song.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('musichub_homecache_');
  });
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('home cache 存取往返；无缓存/坏文件返回 null', () async {
    final store = HomeCacheStore(dir: () async => dir);
    expect(await store.load(), isNull);

    await store.save(
      const [
        PlaylistCard(
            id: '1',
            title: '粤语女声',
            cover: 'https://x/c.jpg',
            trackCount: 98,
            playCount: 101871016),
      ],
      const [
        Song(id: 'n1', name: '晴天', artist: '周杰伦', src: 'netease', bytes: 100),
      ],
      charts: const [
        PlaylistCard(
            id: '3778678',
            title: '热歌榜',
            cover: 'https://x/hot.jpg',
            trackCount: 200,
            note: '每天更新'),
      ],
    );
    final got = await store.load();
    expect(got, isNotNull);
    expect(got!.playlists.single.title, '粤语女声');
    expect(got.isFresh(), isTrue);
    expect(got.isFresh(now: DateTime.now().add(const Duration(hours: 25))),
        isFalse);
    expect(got.playlists.single.metaText, '98 首 · 1 亿 播放');
    expect(got.hotSongs.single.name, '晴天');
    expect(got.hotSongs.single.src, 'netease');
    expect(got.charts.single.title, '热歌榜');
    expect(got.charts.single.note, '每天更新');

    await File('${dir.path}/musichub_home_cache.json').writeAsString('oops');
    expect(await store.load(), isNull);

    // 旧版本缓存文件没有 savedAt：视为过期，触发一次刷新
    await File('${dir.path}/musichub_home_cache.json').writeAsString(
        '{"version":1,"playlists":[],"hotSongs":[{"id":"a","name":"歌","src":"x"}]}');
    final oldFormat = await store.load();
    expect(oldFormat!.savedAt, isNull);
    expect(oldFormat.isFresh(), isFalse);
  });
}
