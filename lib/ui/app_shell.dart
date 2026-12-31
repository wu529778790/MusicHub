/// 应用壳子 —— 底部导航（搜索/收藏/下载/设置）+ 迷你播放条 + IndexedStack 保页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/download_manager.dart';
import 'downloads_page.dart';
import 'favorites_page.dart';
import 'mini_player.dart';
import 'search_page.dart';
import 'settings_page.dart';
import 'theme.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.services, this.autoSearch = ''});

  final AppServices services;
  final String autoSearch;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;
  final _searchKey = GlobalKey<SearchPageState>();

  /// 上一次看到的下载状态（检测「下载中 → 完成/失败」的跳变用于轻提示）。
  final Map<String, JobState> _lastJobStates = {};

  @override
  void initState() {
    super.initState();
    widget.services.downloads.addListener(_onDownloadsChanged);
  }

  @override
  void dispose() {
    widget.services.downloads.removeListener(_onDownloadsChanged);
    super.dispose();
  }

  void _onDownloadsChanged() {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    for (final j in widget.services.downloads.allJobs) {
      final key = DownloadManager.keyOf(j.song);
      final prev = _lastJobStates[key];
      _lastJobStates[key] = j.state;
      if (prev != JobState.downloading) continue;
      if (j.state == JobState.done) {
        final name = j.song.artist.isEmpty
            ? j.song.name
            : '${j.song.name} - ${j.song.artist}';
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: HubColors.bgRaised,
            duration: const Duration(seconds: 2),
            content: Text('已下载：$name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: HubFont.body, color: HubColors.txt)),
          ));
      } else if (j.state == JobState.error && j.error != '已取消') {
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: HubColors.bgRaised,
            duration: const Duration(seconds: 3),
            content: Text('下载失败：${j.song.name}（${j.error}）',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: HubFont.body, color: HubColors.danger)),
          ));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    return ListenableBuilder(
      listenable: s.downloads,
      builder: (context, _) => Scaffold(
        backgroundColor: HubColors.bg,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Expanded(
                child: IndexedStack(
                  index: _tab,
                  children: [
                    SearchPage(
                        key: _searchKey,
                        services: s,
                        autoSearch: widget.autoSearch),
                    FavoritesPage(services: s),
                    DownloadsPage(services: s),
                    SettingsPage(services: s),
                  ],
                ),
              ),
              MiniPlayer(services: s),
            ],
          ),
        ),
        bottomNavigationBar: _tabBar(),
      ),
    );
  }

  Widget _tabBar() {
    return Container(
      decoration: const BoxDecoration(
        color: HubColors.bgAlt,
        border: Border(top: BorderSide(color: HubColors.sep)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 62,
          child: Row(
            children: [
              _tabItem(0, Icons.home_outlined, '首页'),
              _tabItem(1, Icons.favorite_border_rounded, '收藏'),
              _tabItem(2, Icons.download_rounded, '下载',
                  badge: widget.services.downloads.activeCount),
              _tabItem(3, Icons.settings_outlined, '设置'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabItem(int index, IconData icon, String label, {int badge = 0}) {
    final on = _tab == index;
    final color = on ? HubColors.txt : HubColors.txtDim;
    return Expanded(
      child: InkWell(
        onTap: () {
          // 首页 Tab 再点一次 = 回首页（从搜索结果切回歌单/歌手入口）。
          if (index == 0 && _tab == 0) _searchKey.currentState?.backHome();
          setState(() => _tab = index);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, color: color, size: 24),
                if (badge > 0)
                  Positioned(
                    top: -6,
                    right: -12,
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 5),
                      constraints:
                          const BoxConstraints(minWidth: 15, minHeight: 15),
                      decoration: BoxDecoration(
                        color: HubColors.txt,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '$badge',
                        style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: HubColors.onAccent),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(label,
                style: TextStyle(
                    fontSize: 10.5, color: color)),
          ],
        ),
      ),
    );
  }
}
