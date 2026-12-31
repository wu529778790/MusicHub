/// 设置页 —— 输出目录 / 命名 / 音源 / 内置行为的只读展示。
///
/// 输出目录与命名顺序由 DownloadManager/naming 层决定，此处先如实展示；
/// 后续接配置项（P5）时把行尾换成可点控件。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/updater.dart';
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final sources =
        [for (final s in services.engine.sources) s.name].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text('设置',
              style: TextStyle(
                  fontSize: HubFont.page,
                  fontWeight: FontWeight.w800,
                  color: HubColors.txt)),
        ),
        Expanded(
          child: ListView(
            children: [
              _section('下载'),
              _row('输出目录', '系统下载目录（Android 回落 MusicHub/）'),
              _row('文件命名', '歌名 - 歌手'),
              _section('音源'),
              _row('已启用', sources),
              _row('试听片段过滤', '内置：按码率判据过滤，不入结果表'),
              _section('播放'),
              _row('边下边播', '文件前缀 ≥512KB 即开播，下载播放共用同一份落盘'),
              _row('队列', '来自触发播放的那批搜索结果/收藏列表'),
              _UpdateSection(services: services),
            ],
          ),
        ),
      ],
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(title,
          style: TextStyle(
              fontSize: HubFont.body,
              fontWeight: FontWeight.w700,
              color: HubColors.txtHeader)),
    );
  }

  Widget _row(String title, String desc) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: HubColors.sep)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: HubFont.song, color: HubColors.txt)),
          const SizedBox(height: 3),
          Text(desc,
              style: TextStyle(
                  fontSize: HubFont.cap, color: HubColors.txtDim)),
        ],
      ),
    );
  }
}

/// 版本与在线更新：检查 GitHub 最新 Release → 下载 → 唤起安装。
class _UpdateSection extends StatelessWidget {
  const _UpdateSection({required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: services.updater,
      builder: (context, _) {
        final u = services.updater;
        final (title, desc, onTap, color) = switch (u.phase) {
          UpdatePhase.idle => (
              '检查更新',
              u.currentVersion.isEmpty ? '连网后检查是否有新版本' : '当前版本 v${u.currentVersion}',
              () => u.check(),
              HubColors.txt,
            ),
          UpdatePhase.checking => ('检查更新', '检查中…', null, HubColors.txt),
          UpdatePhase.upToDate => (
              '检查更新',
              '已是最新 v${u.currentVersion}，再点可复查',
              () => u.check(),
              HubColors.txt,
            ),
          UpdatePhase.available => (
              '发现新版本 v${u.latestVersion}',
              '当前 v${u.currentVersion}，点此下载更新（约几十 MB）',
              () => u.download(),
              HubColors.barDone,
            ),
          UpdatePhase.downloading => (
              '下载更新 v${u.latestVersion}',
              u.progress == null ? '准备中…' : '下载中 ${(u.progress! * 100).toStringAsFixed(0)}%',
              null,
              HubColors.txt,
            ),
          UpdatePhase.ready => (
              '安装 v${u.latestVersion}',
              '下载完成，点此安装（系统会询问「未知来源」授权）',
              () => u.install(),
              HubColors.barDone,
            ),
          UpdatePhase.error => (
              '检查/下载失败',
              '${u.error}（点此重试检查）',
              () => u.check(),
              HubColors.danger,
            ),
        };
        return Column(
          children: [
            _sectionGap(),
            InkWell(
              onTap: onTap,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: HubColors.sep)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: TextStyle(
                                  fontSize: HubFont.song, color: color)),
                          const SizedBox(height: 3),
                          Text(desc,
                              style: TextStyle(
                                  fontSize: HubFont.cap,
                                  color: HubColors.txtDim)),
                          if (u.phase == UpdatePhase.downloading &&
                              u.progress != null) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: u.progress,
                                minHeight: 2,
                                backgroundColor: HubColors.barTrack,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded,
                        color: HubColors.txtDim),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _sectionGap() => const SizedBox(height: 16);
}

