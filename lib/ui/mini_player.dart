/// 底部迷你播放条 —— 封面 + 歌名 + 播放/下一首 + 细进度线；点卡片进播放页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/song.dart';
import 'player_page.dart';
import 'theme.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final hub = services.hub;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final song = hub.current;
        if (song == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(HubSpace.s3, 0, HubSpace.s3, 6),
          child: GestureDetector(
            onTap: () => showPlayer(context, services),
            child: Container(
              padding: const EdgeInsets.fromLTRB(
                  HubSpace.s2, HubSpace.s3, HubSpace.s2, HubSpace.s3),
              decoration: BoxDecoration(
                color: HubColors.bgRaised,
                border: Border.all(color: HubColors.border),
                borderRadius: BorderRadius.circular(HubRadius.m),
                boxShadow: const [
                  BoxShadow(
                      color: Colors.black45,
                      blurRadius: 20,
                      offset: Offset(0, 8)),
                ],
              ),
              child: Row(
                children: [
                  _MiniCover(services: services, song: song),
                  const SizedBox(width: HubSpace.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text([
                          song.name,
                          if (song.artist.isNotEmpty) song.artist,
                        ].where((e) => e.isNotEmpty).join(' - '),
                            style: TextStyle(
                                fontSize: HubFont.body + 0.5,
                                color: HubColors.txt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(
                          hub.error.isEmpty
                              ? hub.buffering
                                  ? '缓冲中…'
                                  : [
                                      if (song.ext.isNotEmpty)
                                        song.ext.toUpperCase(),
                                      '边下边播',
                                    ].join(' · ')
                              : '播放失败：${hub.error}',
                          style: TextStyle(
                              fontSize: HubFont.cap,
                              color: hub.error.isEmpty
                                  ? HubColors.txtDim
                                  : HubColors.danger),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  ListenableBuilder(
                    listenable: hub,
                    builder: (context, _) => IconButton(
                      onPressed: hub.toggle,
                      visualDensity: VisualDensity.compact,
                      tooltip: hub.buffering
                          ? '缓冲中'
                          : hub.playing
                              ? '暂停'
                              : '播放',
                      icon: hub.buffering
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: HubColors.txt),
                            )
                          : Icon(
                              hub.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: HubColors.txt,
                            ),
                    ),
                  ),
                  IconButton(
                    onPressed: hub.hasNext ? hub.next : null,
                    visualDensity: VisualDensity.compact,
                    tooltip: '下一首',
                    icon: Icon(
                      Icons.skip_next_rounded,
                      color:
                          hub.hasNext ? HubColors.txt : HubColors.txtDim,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MiniCover extends StatelessWidget {
  const _MiniCover({required this.services, required this.song});

  final AppServices services;
  final Song song;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(HubRadius.s),
      child: SizedBox(
        width: 40,
        height: 40,
        child: FutureBuilder<String>(
          future: services.covers.urlOf(song),
          builder: (context, snap) {
            final url = snap.data ?? '';
            if (url.isEmpty) {
              return Container(
                color: HubColors.bgAlt,
                alignment: Alignment.center,
                child: const Icon(Icons.music_note_rounded,
                    size: 20, color: HubColors.txtDim),
              );
            }
            return Image.network(url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Container(
                      color: HubColors.bgAlt,
                      alignment: Alignment.center,
                      child: const Icon(Icons.music_note_rounded,
                          size: 20, color: HubColors.txtDim),
                    ));
          },
        ),
      ),
    );
  }
}
