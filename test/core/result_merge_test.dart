import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/result_merge.dart';
import 'package:musichub/core/song.dart';

Song s(String id, {String name = '晴天', String artist = '周杰伦',
    String ext = 'mp3', int bytes = 0}) =>
    Song(id: id, name: name, artist: artist, ext: ext, bytes: bytes);

void main() {
  test('同链路同名同歌手去重；无损优先于有损；同档大体积优先；位置不跳', () {
    final merged = mergeSearchRows([
      s('k1', ext: 'mp3', bytes: 9 * 1024 * 1024),
      s('k2', name: '七里香', ext: 'flac', bytes: 30 * 1024 * 1024),
      s('q1', ext: 'mp3', bytes: 5 * 1024 * 1024), // 音质更差，丢弃
      s('q2', ext: 'flac', bytes: 28 * 1024 * 1024), // 无损替换原位置
      s('n1', name: '七里香', ext: 'flac', bytes: 35 * 1024 * 1024), // 更大替换
      s('n2', name: '稻香', ext: 'mp3', bytes: 0),
    ]);
    expect(merged.map((e) => e.id), ['q2', 'n1', 'n2']);
  });

  test('isBetterSearchRow：无损 > 有损，未知字节不比较', () {
    expect(isBetterSearchRow(s('a', ext: 'flac'), s('b', ext: 'mp3')), isTrue);
    expect(isBetterSearchRow(s('a', ext: 'mp3'), s('b', ext: 'flac')), isFalse);
    expect(isBetterSearchRow(s('a', bytes: 0), s('b', bytes: 100)), isFalse);
    expect(isBetterSearchRow(s('a', bytes: 100), s('b', bytes: 100)), isFalse);
  });
}
