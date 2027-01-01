// 桌面端播放内核冒烟（开发期手动跑真接口，不进回归）：
//   flutter test integration_test/playback_smoke_test.dart -d macos
//   flutter test integration_test/playback_smoke_test.dart -d windows
//
// 在真实 App 进程里直接驱动 HubPlayer，覆盖「点播 → 取直链 → 下载前缀 → 本地 HTTP
// 渐进流 → 原生解码出声」整条链路（macOS 是 AVFoundation，半成品走 http://127.0.0.1，
// 受 ATS 约束；Windows 经 media_kit(mpv) 桥接——这正是单测覆盖不到、只能在真机验的那段）。
// 判定：playing=true 且 duration 已知，并且播放位置在 1.5s 内确实推进。
// 会把一首歌落到真实下载目录（macOS ~/Documents/MusicHub，Windows ~/Downloads；真实下载
// 行为），跑完请自行清理。
// ignore_for_file: avoid_print

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:musichub/core/app_services.dart';
import 'package:musichub/core/heuristics.dart';

Future<void> main() async {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('桌面端边下边播：播放真正出声且进度推进', (tester) async {
    // 与 main.dart 同口径：AudioPlayer 创建前先初始化播放内核。
    if (Platform.isWindows || Platform.isLinux) {
      // Windows/Linux 经 media_kit(mpv) 桥接，必须在首次创建 AudioPlayer 前调用；
      // 桌面端不初始化 JustAudioBackground（audio service 在桌面无意义，且会顶掉
      // media_kit 平台实现——不分支直接跑会 MissingPluginException）。
      JustAudioMediaKit.ensureInitialized();
    } else {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.example.musichub.playback',
        androidNotificationChannelName: 'MusicHub 播放',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      );
    }
    final s = AppServices();
    await s.downloads.load();

    // 搜一首能播的（与 tools/smoke_sources.dart 同一关键词）。
    await s.engine.query('晴天 周杰伦', limit: 10);
    final playable = s.engine.allReady.where(isPlayableRow).toList();
    expect(playable, isNotEmpty, reason: '搜索没拿到可播结果（接口挂了？）');
    final song = playable.first;
    print('[smoke] 点播 ${song.name} - ${song.artist}（${song.src}）');

    final sw = Stopwatch()..start();
    await s.hub.play(song);

    // 等真正开播（出声）：playing=true 且 duration 已知；error 非空立即失败。
    Duration? p1;
    while (sw.elapsed < const Duration(seconds: 30)) {
      expect(s.hub.error, isEmpty, reason: '播放失败：${s.hub.error}');
      if (s.hub.playing && s.hub.duration != null) {
        p1 = s.hub.snapshot().position;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    expect(s.hub.error, isEmpty);
    expect(s.hub.playing, isTrue, reason: '30s 内没有进入播放态');
    expect(s.hub.duration, isNotNull, reason: '时长未知 = 原生解码器没读到流');
    print('[smoke] 开播耗时 ${sw.elapsedMilliseconds}ms，时长 ${s.hub.duration}');

    // 位置必须推进：证明解码器在真正消费数据（不是空转的 playing 标志）。
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final p2 = s.hub.snapshot().position;
    expect(p2 > p1!, isTrue, reason: '播放位置没推进：$p1 → $p2');
    // 顺带验证这首歌当时走的哪条路（半成品走本地流 / 已下完直接播文件）。
    final job = s.downloads.jobOf(song);
    print('[smoke] 进度推进 $p1 → $p2 ✓  下载状态=${job?.state} 文件=${job?.filePath}');

    s.disposeAll();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
