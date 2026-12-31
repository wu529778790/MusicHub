import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'core/app_services.dart';
import 'core/updater.dart';
import 'ui/app_shell.dart';
import 'ui/theme.dart';
import 'ui/update_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 后台播放保活：通知栏媒体控制 + 前台服务（Android）。
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.example.musichub.playback',
    androidNotificationChannelName: 'MusicHub 播放',
    androidNotificationOngoing: true,
    androidStopForegroundOnPause: true,
  );
  runApp(const MusicHubApp());
}

/// 服务容器挂在 App 生命周期上：搜索/下载/播放/收藏跨页共享，
/// 切 Tab 不丢状态（旧版挂在 SearchPage State 里，页面一换播放就断）。
class MusicHubApp extends StatefulWidget {
  const MusicHubApp({super.key});

  @override
  State<MusicHubApp> createState() => _MusicHubAppState();
}

class _MusicHubAppState extends State<MusicHubApp> {
  final _services = AppServices();

  /// 本次会话是否已弹过更新弹窗（每次启动最多弹一次）。
  bool _updateDialogShown = false;

  @override
  void initState() {
    super.initState();
    _services.favorites.load();
    _services.downloads.load();
    _services.hub.restore();
    _services.homeFeed.load();
    _services.settings.load();
    // 启动自动检查更新：有新版本时弹窗「立即升级」，无新版/失败静默。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _services.updater.check();
    });
    _services.updater.addListener(_onUpdatePhaseChanged);
  }

  void _onUpdatePhaseChanged() {
    final u = _services.updater;
    if (u.phase == UpdatePhase.available &&
        !_updateDialogShown &&
        mounted) {
      _updateDialogShown = true;
      showUpdateDialog(context, u);
    }
  }

  @override
  void dispose() {
    _services.updater.removeListener(_onUpdatePhaseChanged);
    _services.disposeAll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MusicHub',
      debugShowCheckedModeBanner: false,
      theme: buildHubTheme(),
      home: AppShell(
          services: _services,
          // 冒烟入口：flutter run --dart-define=AUTO_SEARCH=周杰伦 启动即自动搜索。
          autoSearch: const String.fromEnvironment('AUTO_SEARCH')),
    );
  }
}
