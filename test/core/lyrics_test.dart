import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/lyrics.dart';

void main() {
  group('stripWordTags', () {
    test('剥逐字标签，保留行级时间戳与文本', () {
      const lrcx = '[00:12.34]<00:12.34>你<00:12.80>好\n[01:00.00]world';
      expect(stripWordTags(lrcx), '[00:12.34]你好\n[01:00.00]world');
    });
    test('无逐字标签的 lrc 原样返回', () {
      expect(stripWordTags('[00:01.00]abc'), '[00:01.00]abc');
    });
  });

  group('filterLrcxByMode', () {
    const lrcx = '[00:01.00]原文一\n/[00:01.00]译文一\n[00:02.00]原文二';
    test('both 全留', () {
      expect(filterLrcxByMode(lrcx, 'both'), lrcx);
    });
    test('orig 只留原文', () {
      expect(filterLrcxByMode(lrcx, 'orig'), '[00:01.00]原文一\n[00:02.00]原文二');
    });
    test('trans 只留译文', () {
      expect(filterLrcxByMode(lrcx, 'trans'), '/[00:01.00]译文一');
    });
    test('空 mode 当 both', () {
      expect(filterLrcxByMode(lrcx, ''), lrcx);
    });
  });
}
