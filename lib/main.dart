import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'core/app_services.dart';
import 'core/updater.dart';
import 'ui/app_shell.dart';
import 'ui/startup_error_dialog.dart';
import 'ui/theme.dart';
import 'ui/update_dialog.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 启动期初始化失败不能让 App 起不来：这里若把异常抛出去，首帧不会渲染，
  // Windows 窗口永远不显示（用户看到的是「双击没反应」），macOS/Android 则直接
  // 崩溃。记下错误照常 runApp，界面弹一次说明，搜索/下载仍可用。
  String? startupError;
  if (Platform.isWindows || Platform.isLinux) {
    // 桌面端播放内核：just_audio 官方不支持 Windows/Linux，经 media_kit(mpv)
    // 桥接。必须在 just_audio 首次创建 AudioPlayer 前调用。
    try {
      JustAudioMediaKit.ensureInitialized();
    } catch (e) {
      startupError = '播放内核加载失败：$e';
    }
  } else {
    // 后台播放保活：通知栏媒体控制 + 前台服务（Android）。桌面端不初始化
    // （其 audio service 在桌面无意义，且会顶掉 media_kit 平台实现）。
    try {
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.example.musichub.playback',
        androidNotificationChannelName: 'MusicHub 播放',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      );
    } catch (e) {
      startupError = '后台播放服务初始化失败：$e';
    }
  }
  runApp(MusicHubApp(startupError: startupError));
}

/// 服务容器挂在 App 生命周期上：搜索/下载/播放/收藏跨页共享，
/// 切 Tab 不丢状态。
class MusicHubApp extends StatefulWidget {
  const MusicHubApp({super.key, this.startupError});

  /// 启动期初始化失败说明（见 main）；null 表示一切正常。
  final String? startupError;

  @override
  State<MusicHubApp> createState() => _MusicHubAppState();
}

class _MusicHubAppState extends State<MusicHubApp> {
  final _services = AppServices();

  /// 根 State 自己的 context 在 MaterialApp 之上：拿它 showDialog 会因找不到
  /// Navigator / MaterialLocalizations 抛错，release 下被框架静默吞掉，弹窗永远
  /// 不出现。从根 State 发起的弹窗统一经 Navigator 自己的 context 弹。
  final _navigatorKey = GlobalKey<NavigatorState>();

  /// 本次会话是否已弹过更新弹窗（每次启动最多弹一次）。
  bool _updateDialogShown = false;

  BuildContext get _dialogContext => _navigatorKey.currentContext!;

  @override
  void initState() {
    super.initState();
    _services.favorites.load();
    _services.downloads.load();
    _services.hub.restore();
    _services.homeFeed.load();
    _services.settings.load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final err = widget.startupError;
      if (err != null) showStartupErrorDialog(_dialogContext, err);
      // 启动自动检查更新：有新版本时弹窗「立即升级」，无新版/失败静默。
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
      showUpdateDialog(_dialogContext, u);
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
      navigatorKey: _navigatorKey,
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
