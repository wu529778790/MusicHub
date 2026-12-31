import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/updater.dart';

void main() {
  group('isNewerVersion', () {
    test('远端更新 → true', () {
      expect(isNewerVersion('v1.0.1', '1.0.0'), isTrue);
      expect(isNewerVersion('1.2.0', '1.1.9'), isTrue);
      expect(isNewerVersion('v2.0', '1.9.9'), isTrue);
    });
    test('相同版本（含 build 后缀差异）→ false', () {
      expect(isNewerVersion('v1.0.1', '1.0.1'), isFalse);
      expect(isNewerVersion('1.0.1+2', '1.0.1+1'), isFalse);
    });
    test('远端更旧 → false', () {
      expect(isNewerVersion('v1.0.0', '1.0.1'), isFalse);
      expect(isNewerVersion('0.9.0', '1.0.0'), isFalse);
    });
    test('段数不齐补 0 比较', () {
      expect(isNewerVersion('v1.1', '1.0.0'), isTrue);
      expect(isNewerVersion('v1.0', '1.0.0'), isFalse);
      expect(isNewerVersion('v1.0.1', '1.0'), isTrue);
    });
    test('非数字段按 0 处理不崩溃（带后缀的 tag 不误报更新）', () {
      expect(isNewerVersion('v1.0.x', '1.0.0'), isFalse);
      expect(isNewerVersion('v1.0.1-beta', '1.0.0'), isFalse);
    });
  });
}
