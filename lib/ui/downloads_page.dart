/// 下载管理页 —— 进行中（卡片 + 进度）/ 已完成 / 失败 三段；取消、删除文件。
///
/// 进行中/失败是会话内存态；已完成任务持久化（musichub_downloads.json），
/// 重启后仍在列表里、可直接离线点播，也可删除落盘文件。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import '../core/download_manager.dart';
import '../core/song.dart';
import 'player_page.dart';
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
            if (done.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    HubSpace.s4, 0, HubSpace.s4, HubSpace.s3),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          final songs = [for (final j in done) j.song];
                          s.hub.playInQueue(songs, 0);
                          showPlayer(context, s);
                        },
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('播放全部已下载'),
                      ),
                    ),
                    const SizedBox(width: HubSpace.s2),
                    OutlinedButton.icon(
                      onPressed: () {
                        final songs = [for (final j in done) j.song];
                        s.hub.playShuffled(songs);
                        showPlayer(context, s);
                      },
                      icon: const Icon(Icons.shuffle_rounded, size: 16),
                      label: const Text('随机'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: jobs.isEmpty
                  ? Center(
                      child: Text('还没有下载的歌，搜索页点下载图标试试',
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
                              onPlay: () {
                                s.hub.play(j.song);
                                showPlayer(context, s);
                              },
                              trailing: IconButton(
                                onPressed: () =>
                                    _confirmRemove(context, j.song),
                                visualDensity: VisualDensity.compact,
                                tooltip: '删除已下载文件',
                                icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: HubColors.txtDim, size: 22),
                              ),
                            ),
                        ],
                        if (failed.isNotEmpty) ...[
                          _section('失败'),
                          for (final j in failed)
                            SongTile(
                              services: s,
                              song: j.song,
                              job: j,
                              onPlay: () {
                                s.hub.play(j.song);
                                showPlayer(context, s);
                              },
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

  /// 删除已下载文件前二次确认，避免误点丢歌。
  Future<void> _confirmRemove(BuildContext context, Song song) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: HubColors.bgAlt,
        title: const Text('删除已下载的文件？'),
        content: Text(
          [
            song.name,
            if (song.artist.isNotEmpty) song.artist,
          ].join(' - '),
          style:
              TextStyle(fontSize: HubFont.body, color: HubColors.txtDim),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('删除', style: TextStyle(color: HubColors.danger)),
          ),
        ],
      ),
    );
    if (ok == true) await services.downloads.remove(song);
  }

  Widget _activeCard(BuildContext context, DownloadJob j) {
    final f = j.fraction;
    return Container(
      margin:
          const EdgeInsets.symmetric(horizontal: HubSpace.s4, vertical: 5),
      child: InkWell(
        // 点卡片即可边下边播并进播放页。
        onTap: () {
          services.hub.play(j.song);
          showPlayer(context, services);
        },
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
