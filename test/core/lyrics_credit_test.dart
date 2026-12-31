import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/lyrics.dart';

void main() {
  test('歌词制作信息行识别：作词/作曲/编曲等不以冒号歌词误伤', () {
    expect(isLyricCreditLine('作词：方文山'), isTrue);
    expect(isLyricCreditLine('作曲 : 周杰伦'), isTrue);
    expect(isLyricCreditLine('编曲：林迈可'), isTrue);
    expect(isLyricCreditLine('制作人：周杰伦'), isTrue);
    expect(isLyricCreditLine('我焚香感动了谁'), isFalse);
    expect(isLyricCreditLine('曲终人散'), isFalse);
    expect(isLyricCreditLine('词不达意的时候'), isFalse);
  });
}
