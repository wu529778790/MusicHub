/// 应用壳子 —— 底部导航（搜索/收藏/下载/设置）+ 迷你播放条 + IndexedStack 保页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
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
                    SearchPage(services: s, autoSearch: widget.autoSearch),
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
              _tabItem(0, Icons.search_rounded, '搜索'),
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
        onTap: () => setState(() => _tab = index),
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
