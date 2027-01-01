/// 歌曲行 —— 搜索/收藏/下载页共用：封面 + 标题 + 徽章 + 状态图标 + 行内进度。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import '../core/download_manager.dart';
import '../core/heuristics.dart';
import '../core/song.dart';
import 'cover_image.dart';
import 'theme.dart';

class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.services,
    required this.song,
    this.job,
    this.isCurrent = false,
    this.trailing,
    this.onPlay,
    this.onDownload,
  });

  final AppServices services;
  final Song song;
  final DownloadJob? job;

  /// 正在播放的行标题加粗（与迷你播放条/队列呼应）。
  final bool isCurrent;

  /// 自定义行尾按钮（如收藏页的「取消收藏」）；不传 = 默认下载状态按钮。
  final Widget? trailing;
  final VoidCallback? onPlay;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final downloading = job?.state == JobState.downloading;
    final failed = job?.state == JobState.error;
    return Column(
      children: [
        InkWell(
          onTap: onPlay,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: HubSpace.s4, vertical: HubSpace.s3),
            child: Row(
              children: [
                _CoverThumb(services: services, song: song),
                const SizedBox(width: HubSpace.s3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(
                        TextSpan(
                          text: song.name,
                          style: TextStyle(
                              fontSize: HubFont.song,
                              fontWeight:
                                  isCurrent ? FontWeight.w700 : FontWeight.w400,
                              color: HubColors.txt),
                          children: [
                            if (song.artist.isNotEmpty)
                              TextSpan(
                                text: ' - ${song.artist}',
                                style: TextStyle(
                                    fontSize: HubFont.body,
                                    fontWeight: FontWeight.w400,
                                    color: HubColors.txtDim),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          if (song.ext.isNotEmpty)
                            _Badge(text: song.ext.toUpperCase(),
                                lossless: _isLossless(song.ext)),
                          if (song.sizeText.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(song.sizeText.trim(),
                                style: const TextStyle(
                                    fontSize: HubFont.cap,
                                    color: HubColors.txtDim)),
                          ],
                          if (song.duration.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(formatDurationText(song.duration),
                                style: const TextStyle(
                                    fontSize: HubFont.cap,
                                    color: HubColors.txtDim)),
                          ],
                          if (failed && job!.error.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                failed && job!.error == '已取消'
                                    ? ''
                                    : job!.error,
                                style: const TextStyle(
                                    fontSize: HubFont.cap,
                                    color: HubColors.danger),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                          if (downloading) ...[
                            const SizedBox(width: 6),
                            Text(_dlProgress(),
                                style: const TextStyle(
                                    fontSize: HubFont.cap,
                                    color: HubColors.txtDim)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                trailing ??
                    IconButton(
                      onPressed: onDownload,
                      visualDensity: VisualDensity.compact,
                      tooltip: downloading
                          ? '取消下载'
                          : job?.state == JobState.done
                              ? '已下载'
                              : job?.state == JobState.error
                                  ? '下载失败，点此重试'
                                  : '下载',
                      icon: Icon(
                        switch (job?.state) {
                          JobState.downloading => Icons.stop_rounded,
                          JobState.done => Icons.check_circle_rounded,
                          JobState.error => Icons.refresh_rounded,
                          _ => Icons.download_rounded,
                        },
                        color: switch (job?.state) {
                          JobState.downloading => HubColors.txt,
                          JobState.done => HubColors.txt,
                          JobState.error => HubColors.danger,
                          _ => HubColors.txtDim,
                        },
                      ),
                    ),
                IconButton(
                  onPressed: onPlay,
                  visualDensity: VisualDensity.compact,
                  tooltip: '播放',
                  icon: const Icon(Icons.play_circle_outline_rounded,
                      color: HubColors.txt, size: 28),
                ),
              ],
            ),
          ),
        ),
        if (downloading)
          Padding(
            padding: const EdgeInsets.only(left: 74, right: HubSpace.s4),
            child: LinearProgressIndicator(
              value: job!.fraction,
              minHeight: 2,
              backgroundColor: HubColors.barTrack,
            ),
          ),
        if (downloading) const SizedBox(height: 6),
      ],
    );
  }

  String _dlProgress() {
    final f = job?.fraction;
    return f == null ? '下载中…' : '下载中 ${(f * 100).toStringAsFixed(0)}%';
  }

  static bool _isLossless(String ext) {
    final e = ext.toLowerCase();
    return e == 'flac' || e == 'ape' || e == 'wav';
  }
}

/// 封面缩略图：有 URL 网络图，取不到画渐变占位底 + 音符。
class _CoverThumb extends StatelessWidget {
  const _CoverThumb({required this.services, required this.song});

  final AppServices services;
  final Song song;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(HubRadius.s),
      child: SizedBox(
        width: 46,
        height: 46,
        child: FutureBuilder<String>(
          future: services.covers.urlOf(song),
          builder: (context, snap) {
            final url = snap.data ?? '';
            return CoverImage(
              services: services,
              url: url,
              placeholder: _placeholder,
            );
          },
        ),
      ),
    );
  }

  Widget get _placeholder => Container(
        color: HubColors.bgAlt,
        alignment: Alignment.center,
        child: const Icon(Icons.music_note_rounded,
            size: 22, color: HubColors.txtDim),
      );
}

/// 格式徽章（FLAC 加亮描边 = 无损标识）。
class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.lossless});

  final String text;
  final bool lossless;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
            color: lossless ? HubColors.txtDim : HubColors.border),
      ),
      child: Text(text,
          style: TextStyle(
              fontSize: 9,
              letterSpacing: 0.5,
              color: lossless ? HubColors.txt : HubColors.txtDim)),
    );
  }
}
