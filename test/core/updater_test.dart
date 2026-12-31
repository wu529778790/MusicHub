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

  group('parseTagFromLocation', () {
    test('标准 302 Location', () {
      expect(
        parseTagFromLocation('/wu529778790/MusicHub/releases/tag/v1.0.3'),
        'v1.0.3',
      );
      expect(
        parseTagFromLocation(
            'https://github.com/wu529778790/MusicHub/releases/tag/v1.2.0'),
        'v1.2.0',
      );
    });
    test('解析不出返回空串', () {
      expect(parseTagFromLocation(''), '');
      expect(parseTagFromLocation('/wu529778790/MusicHub'), '');
      expect(parseTagFromLocation('/a/b/releases'), '');
    });
  });

  group('updatePackageFileName', () {
    test('按 tag 生成独立文件名', () {
      expect(updatePackageFileName('v1.0.7', isWindows: false),
          'musichub_update_v1.0.7.apk');
      expect(updatePackageFileName('v1.0.7', isWindows: false),
          isNot(updatePackageFileName('v1.0.8', isWindows: false)));
    });
    test('平台决定扩展名', () {
      expect(updatePackageFileName('v1.0.7', isWindows: true),
          'musichub_update_v1.0.7.zip');
      expect(updatePackageFileName('v1.0.7', isWindows: true),
          isNot(updatePackageFileName('v1.0.7', isWindows: false)));
    });
    test('非法字符替换、空 tag 兜底', () {
      expect(updatePackageFileName('../v1/0', isWindows: false),
          'musichub_update_.._v1_0.apk');
      expect(updatePackageFileName('  ', isWindows: true),
          'musichub_update_unknown.zip');
    });
  });

  group('releaseAssetName', () {
    test('Android=arm64 APK，Windows=x64 zip，tag 一致', () {
      expect(releaseAssetName('v1.0.1', isWindows: false),
          'MusicHub-v1.0.1-arm64.apk');
      expect(releaseAssetName('v1.0.1', isWindows: true),
          'MusicHub-v1.0.1-windows-x64.zip');
    });
  });

  group('canReuseExistingUpdate', () {
    test('远端总长已知且与本地一致 → 允许续传', () {
      expect(canReuseExistingUpdate(100, 100), isTrue);
      expect(canReuseExistingUpdate(0, 0), isFalse);
    });
    test('长度不一致或远端长度未知 → 必须删掉重下', () {
      expect(canReuseExistingUpdate(20368444, 20623517), isFalse);
      expect(canReuseExistingUpdate(100, 200), isFalse);
      expect(canReuseExistingUpdate(100, null), isFalse);
      expect(canReuseExistingUpdate(100, 0), isFalse);
    });
  });
}
