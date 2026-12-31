/// 下载管理页 —— 进行中（卡片 + 进度）/ 已完成 / 失败 三段；取消、删除入口。
///
/// 任务表是会话内存态（DownloadManager 的 job map），应用重启即清空；
/// 已完成文件的长期管理走系统下载目录。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/download_manager.dart';
import 'song_tile.dart';
import 'theme.dart';

class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final s = services;
    return ListenableBuilder(
      listenable: Listenable.merge([s.downloads, s.hub]),
      builder: (context, _) {
        final jobs = s.downloads.allJobs;
        final active =
            jobs.where((j) => j.state == JobState.downloading).toList();
        final done = jobs.where((j) => j.state == JobState.done).toList();
        final failed = jobs.where((j) => j.state == JobState.error).toList();
        final hub = s.hub;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
              child: Text('下载',
                  style: TextStyle(
                      fontSize: HubFont.page,
                      fontWeight: FontWeight.w800,
                      color: HubColors.txt)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, HubSpace.s2),
              child: Text(
                '进行中 ${active.length} · 已完成 ${done.length}'
                '${failed.isEmpty ? '' : ' · 失败 ${failed.length}'}',
                style:
                    TextStyle(fontSize: HubFont.cap, color: HubColors.txtDim),
              ),
            ),
            Expanded(
              child: jobs.isEmpty
                  ? Center(
                      child: Text('没有下载任务，搜索页里点下载图标试试',
                          style: TextStyle(
                              fontSize: HubFont.body,
                              color: HubColors.txtDim)),
                    )
                  : ListView(
                      children: [
                        for (final j in active) _activeCard(context, j),
                        if (done.isNotEmpty) ...[
                          _section('已完成'),
                          for (final j in done)
                            SongTile(
                              services: s,
                              song: j.song,
                              job: j,
                              isCurrent: hub.current != null &&
                                  hub.current!.src == j.song.src &&
                                  hub.current!.id == j.song.id,
                              onPlay: () => s.hub.play(j.song),
                            ),
                        ],
                        if (failed.isNotEmpty) ...[
                          _section('失败'),
                          for (final j in failed)
                            SongTile(
                              services: s,
                              song: j.song,
                              job: j,
                              onPlay: () => s.hub.play(j.song),
                              onDownload: () => s.downloads.start(j.song),
                            ),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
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

  Widget _activeCard(BuildContext context, DownloadJob j) {
    final f = j.fraction;
    return Container(
      margin:
          const EdgeInsets.symmetric(horizontal: HubSpace.s4, vertical: 5),
      child: InkWell(
        // 点卡片即可边下边播。
        onTap: () => services.hub.play(j.song),
        borderRadius: BorderRadius.circular(HubRadius.m),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: HubColors.bgCard,
            borderRadius: BorderRadius.circular(HubRadius.m),
          ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        [
                          j.song.name,
                          if (j.song.artist.isNotEmpty) j.song.artist,
                        ].join(' - '),
                        style: TextStyle(
                            fontSize: HubFont.song, color: HubColors.txt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 2),
                    Text(
                      f == null
                          ? '下载中…'
                          : '${(f * 100).toStringAsFixed(0)}%'
                              '${j.song.sizeText.isEmpty ? '' : ' · ${j.song.sizeText.trim()}'}',
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => services.downloads.cancel(j.song),
                visualDensity: VisualDensity.compact,
                tooltip: '取消',
                icon: const Icon(Icons.close_rounded,
                    color: HubColors.txtDim),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: f,
              minHeight: 2,
              backgroundColor: HubColors.barTrack,
            ),
          ),
        ],
        ),
        ),
      ),
    );
  }
}
