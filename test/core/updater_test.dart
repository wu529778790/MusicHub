import 'dart:io';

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
      expect(updatePackageFileName('v1.0.7', UpdateTarget.android),
          'musichub_update_v1.0.7.apk');
      expect(updatePackageFileName('v1.0.7', UpdateTarget.android),
          isNot(updatePackageFileName('v1.0.8', UpdateTarget.android)));
    });
    test('平台决定扩展名', () {
      expect(updatePackageFileName('v1.0.7', UpdateTarget.windows),
          'musichub_update_v1.0.7.zip');
      expect(updatePackageFileName('v1.0.7', UpdateTarget.macos),
          'musichub_update_v1.0.7.zip');
      expect(updatePackageFileName('v1.0.7', UpdateTarget.windows),
          isNot(updatePackageFileName('v1.0.7', UpdateTarget.android)));
    });
    test('非法字符替换、空 tag 兜底', () {
      expect(updatePackageFileName('../v1/0', UpdateTarget.android),
          'musichub_update_.._v1_0.apk');
      expect(updatePackageFileName('  ', UpdateTarget.windows),
          'musichub_update_unknown.zip');
    });
  });

  group('releaseAssetName', () {
    test('Android=arm64 APK，Windows=x64 zip，macOS=universal zip，tag 一致', () {
      expect(releaseAssetName('v1.0.1', UpdateTarget.android),
          'MusicHub-v1.0.1-arm64.apk');
      expect(releaseAssetName('v1.0.1', UpdateTarget.windows),
          'MusicHub-v1.0.1-windows-x64.zip');
      expect(releaseAssetName('v1.0.1', UpdateTarget.macos),
          'MusicHub-v1.0.1-macos-universal.zip');
    });
  });

  group('isReleaseAssetFor', () {
    const apk = 'MusicHub-v1.1.0-arm64.apk';
    const win = 'MusicHub-v1.1.0-windows-x64.zip';
    const mac = 'MusicHub-v1.1.0-macos-universal.zip';
    test('各平台只认自己的包（zip 之间靠平台关键字区分）', () {
      expect(isReleaseAssetFor(apk, UpdateTarget.android), isTrue);
      expect(isReleaseAssetFor(apk, UpdateTarget.windows), isFalse);
      expect(isReleaseAssetFor(win, UpdateTarget.windows), isTrue);
      expect(isReleaseAssetFor(win, UpdateTarget.macos), isFalse);
      expect(isReleaseAssetFor(mac, UpdateTarget.macos), isTrue);
      expect(isReleaseAssetFor(mac, UpdateTarget.windows), isFalse);
    });
    test('大小写不敏感；无平台关键字的 zip 不认', () {
      expect(isReleaseAssetFor('MUSICHUB-V1.1.0-MACOS-UNIVERSAL.ZIP',
              UpdateTarget.macos),
          isTrue);
      expect(isReleaseAssetFor('Source code (zip)', UpdateTarget.macos), isFalse);
    });
  });

  group('macAppBundlePath', () {
    test('从 .app 内可执行文件取包路径', () {
      expect(macAppBundlePath('/Applications/MusicHub.app/Contents/MacOS/MusicHub'),
          '/Applications/MusicHub.app');
      // Gatekeeper 转置路径同样能取到（只是后续替换会因只读失败而走访达兜底）。
      expect(
          macAppBundlePath(
              '/private/var/folders/ab/T/AppTranslocation/123/d/MusicHub.app/Contents/MacOS/MusicHub'),
          '/private/var/folders/ab/T/AppTranslocation/123/d/MusicHub.app');
      // 包名带空格/中文不受影响。
      expect(macAppBundlePath('/Apps/我的 Music.app/Contents/MacOS/我的 Music'),
          '/Apps/我的 Music.app');
    });
    test('不从 .app 启动（裸二进制/相对路径/路径不完整）→ 空串', () {
      expect(macAppBundlePath('/usr/local/bin/musichub'), '');
      expect(macAppBundlePath('MusicHub.app/Contents/MacOS/MusicHub'), '');
      expect(macAppBundlePath('/Applications/MusicHub.app/Contents/MacOS/'), '');
      expect(macAppBundlePath(''), '');
    });
  });

  group('findMacAppBundle', () {
    late Directory tmp;
    // listSync() 返回的 path 用平台分隔符，期望值不能硬拼 '/'（Windows 会红）。
    final sep = Platform.pathSeparator;
    setUp(() => tmp = Directory.systemTemp.createTempSync('mh_app_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('第一层直接命中（ditto --keepParent 的包结构）', () {
      Directory('${tmp.path}${sep}MusicHub.app').createSync();
      expect(findMacAppBundle(tmp)?.path, '${tmp.path}${sep}MusicHub.app');
    });
    test('外面套一层目录也能找到；文件类型的 .app 不算', () {
      final inner = Directory('${tmp.path}${sep}wrapper')..createSync();
      Directory('${inner.path}${sep}MusicHub.app').createSync();
      File('${tmp.path}$sep._MusicHub.app').writeAsStringSync('AppleDouble');
      expect(findMacAppBundle(tmp)?.path, '${inner.path}${sep}MusicHub.app');
    });
    test('没有 .app → null', () {
      File('${tmp.path}/readme.txt').writeAsStringSync('x');
      expect(findMacAppBundle(tmp), isNull);
    });
  });

  group('macReplaceScript', () {
    // 真跑 /bin/sh：用假 .app 目录验证替换/回滚/兜底三条路径；
    // open 用 PATH 前置的假脚本顶掉（记录参数），不真启动任何东西。
    late Directory tmp;
    late Directory fakeBin;
    late String origPath;
    final isPosix = !Platform.isWindows;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('mh_upd_');
      fakeBin = Directory('${tmp.path}/bin')..createSync();
      File('${fakeBin.path}/open').writeAsStringSync(
          '#!/bin/sh\necho "open \$*" >> "\$FAKE_LOG"\n');
      Process.runSync('chmod', ['+x', '${fakeBin.path}/open']);
      origPath = Platform.environment['PATH'] ?? '';
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    /// 跑一遍脚本：`deadPid` 让等待循环立刻结束（macOS PID 上限 99998，必不存在）。
    Future<ProcessResult> run(String app, String newApp, {int pid = 999999}) {
      return Process.run('/bin/sh',
          ['-c', macReplaceScript, 'sh', '$pid', app, newApp], environment: {
        'PATH': '${fakeBin.path}:$origPath',
        'FAKE_LOG': '${tmp.path}/open.log',
      });
    }

    Directory mkApp(String path, String marker) {
      final d = Directory(path)..createSync(recursive: true);
      File('$path/$marker').writeAsStringSync(marker);
      return d;
    }

    String openLog() =>
        File('${tmp.path}/open.log').existsSync()
            ? File('${tmp.path}/open.log').readAsStringSync().trim()
            : '';

    test('正常路径：旧包换新包、备份清掉、重新打开', () async {
      final app = mkApp('${tmp.path}/MusicHub.app', 'old');
      final neu = mkApp('${tmp.path}/new/MusicHub.app', 'new');
      final r = await run(app.path, neu.path);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(File('${app.path}/new').existsSync(), isTrue);
      expect(File('${app.path}/old').existsSync(), isFalse);
      expect(neu.existsSync(), isFalse, reason: '新包已挪走');
      final leftover = tmp
          .listSync()
          .whereType<Directory>()
          .map((d) => d.path)
          .where((p) => p.contains('.old.'));
      expect(leftover, isEmpty, reason: '备份已清掉');
      expect(openLog(), 'open ${app.path}');
    }, skip: !isPosix);

    test('旧进程还在就等它退出再换', () async {
      final app = mkApp('${tmp.path}/MusicHub.app', 'old');
      final neu = mkApp('${tmp.path}/new/MusicHub.app', 'new');
      final live = await Process.start('sleep', ['1']);
      final sw = Stopwatch()..start();
      await run(app.path, neu.path, pid: live.pid);
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(900));
      expect(File('${app.path}/new').existsSync(), isTrue);
    }, skip: !isPosix);

    test('旧包动不了（只读位置）→ 不折腾，访达定位新版，旧版原样', () async {
      final ro = Directory('${tmp.path}/ro')..createSync();
      final app = mkApp('${ro.path}/MusicHub.app', 'old');
      final neu = mkApp('${tmp.path}/new/MusicHub.app', 'new');
      Process.runSync('chmod', ['555', ro.path]);
      try {
        await run(app.path, neu.path);
        expect(File('${app.path}/old').existsSync(), isTrue);
        expect(File('${app.path}/new').existsSync(), isFalse);
        expect(neu.existsSync(), isTrue);
        expect(openLog(), 'open -R ${neu.path}');
      } finally {
        Process.runSync('chmod', ['755', ro.path]);
      }
    }, skip: !isPosix);

    test('新包挪不进去 → 回滚旧版再定位新版', () async {
      final app = mkApp('${tmp.path}/MusicHub.app', 'old');
      // 新包不存在：备份成功后第二步 mv 失败，必须把旧版挪回去。
      final ghost = '${tmp.path}/new/Ghost.app';
      await run(app.path, ghost);
      expect(File('${app.path}/old').existsSync(), isTrue, reason: '旧版已回滚');
      expect(openLog(), 'open -R $ghost');
    }, skip: !isPosix);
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
