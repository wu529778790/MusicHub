import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/naming.dart';
import 'package:musichub/core/song.dart';

void main() {
  group('sanitizeFilename（legacy test_filename.leno 全量用例）', () {
    test('① Windows 非法字符 → "_"', () {
      expect(sanitizeFilename(r'a/b\c:d*e?f"g<h>i|j'),
          'a_b_c_d_e_f_g_h_i_j');
      expect(sanitizeFilename('晴天 - 周杰伦'), '晴天 - 周杰伦');
      expect(sanitizeFilename('a.b'), 'a.b');
    });

    test('② 控制字符（换行 / NUL / DEL）', () {
      expect(sanitizeFilename('a\x0ab\x00c\x7fd'), 'a_b_c_d');
    });

    test('③ 首尾空白 + 尾部点', () {
      expect(sanitizeFilename('  hello...  '), 'hello');
      expect(sanitizeFilename('歌名. . .'), '歌名');
    });

    test('④ 长度上限 120 字节、按字符边界截', () {
      final longAscii = 'a' * 130;
      final cut = sanitizeFilename(longAscii);
      expect(cut.length, 120);
      expect(cut.codeUnits.every((c) => c == 0x61), isTrue);

      final longCn = '歌' * 130;
      final cutCn = sanitizeFilename(longCn);
      expect(cutCn.length, 40); // 每字 3 字节 ⇒ 40 字 = 120 字节
      expect(cutCn.codeUnits.every((c) => c == 0x6B4C), isTrue);
    });

    test('④b 截断后再出现的尾点也要去掉', () {
      final dots = '${'a' * 118}...'; // 121 字节 → 截到 120 → 剥尾点
      final dcut = sanitizeFilename(dots);
      expect(dcut.length, 118);
      expect(dcut.endsWith('.'), isFalse);
    });

    test('⑤ Windows 保留设备名（带扩展名也非法）', () {
      expect(sanitizeFilename('CON'), '_CON');
      expect(sanitizeFilename('nul.txt'), '_nul.txt');
      expect(sanitizeFilename('Com7'), '_Com7');
      expect(sanitizeFilename('LPT1.mp3'), '_LPT1.mp3');
      expect(sanitizeFilename('console'), 'console'); // 只是前缀相同
    });

    test('⑥ 空 / "." / ".." → untitled', () {
      expect(sanitizeFilename(''), 'untitled');
      expect(sanitizeFilename('   '), 'untitled');
      expect(sanitizeFilename('..'), 'untitled');
      expect(sanitizeFilename('.'), 'untitled');
    });
  });

  group('songBaseName / songFilename', () {
    test('默认顺序：歌名 - 歌手', () {
      final s = const Song(id: '1', name: '晴天', artist: '周杰伦', ext: 'mp3');
      expect(songBaseName(s), '晴天 - 周杰伦');
      expect(songFilename(s), '晴天 - 周杰伦.mp3');
    });

    test('artist_name 顺序', () {
      final s = const Song(id: '1', name: '晴天', artist: '周杰伦', ext: 'flac');
      expect(songBaseName(s, order: 'artist_name'), '周杰伦 - 晴天');
      expect(songFilename(s, order: 'artist_name'), '周杰伦 - 晴天.flac');
    });

    test('歌手为空也保留 " - "（消毒剥掉尾部空格，legacy 同口径）', () {
      final s = const Song(id: '1', name: '夜曲', artist: '', ext: 'mp3');
      expect(songBaseName(s), '夜曲 -');
      expect(songFilename(s), '夜曲 -.mp3');
    });

    test('ext 缺省回退 flac（legacy kuwo_core.extension 口径）', () {
      final s = const Song(id: '1', name: '晴天', artist: '周杰伦');
      expect(songFilename(s), '晴天 - 周杰伦.flac');
    });

    test('脏歌名走消毒', () {
      final s = const Song(id: '1', name: 'a/b:c', artist: 'x', ext: 'mp3');
      expect(songFilename(s), 'a_b_c - x.mp3');
    });
  });
}
