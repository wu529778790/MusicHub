import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/app_settings.dart';

void main() {
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('musichub_settings_');
  });
  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('默认歌名-歌手；可改并落盘恢复；非法值回落默认', () async {
    final s = AppSettings(dir: () async => dir);
    await s.load();
    expect(s.namingOrder, AppSettings.namingNameArtist);

    await s.setNamingOrder(AppSettings.namingArtistName);
    expect(s.namingOrder, AppSettings.namingArtistName);
    expect(AppSettings.namingOrderLabel(s.namingOrder), '歌手 - 歌名');

    final s2 = AppSettings(dir: () async => dir);
    await s2.load();
    expect(s2.namingOrder, AppSettings.namingArtistName);

    await File('${dir.path}/musichub_settings.json')
        .writeAsString('{"namingOrder":"hack"}');
    final s3 = AppSettings(dir: () async => dir);
    await s3.load();
    expect(s3.namingOrder, AppSettings.namingNameArtist);

    await s.setNamingOrder('bogus');
    expect(s.namingOrder, AppSettings.namingArtistName);
  });
}
