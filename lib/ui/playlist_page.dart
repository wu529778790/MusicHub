/// 歌单页 —— 从首页推荐歌单点进来的曲目列表。
///
/// 曲目已按可播放性过滤（免费 320k + 排除试听片段），点行整单进队列播放。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import '../core/home_feed.dart';
import '../core/song.dart';
import 'cover_image.dart';
import 'player_page.dart';
import 'skeleton_row.dart';
import 'song_tile.dart';
import 'theme.dart';

class PlaylistPage extends StatefulWidget {
  const PlaylistPage({super.key, required this.services, required this.card});

  final AppServices services;
  final PlaylistCard card;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  List<Song>? _songs;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() => _songs = null);
    final songs = await widget.services.homeFeed
        .playlistSongs(widget.card, refresh: refresh);
    if (!mounted) return;
    setState(() => _songs = songs);
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    return Scaffold(
      backgroundColor: HubColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  HubSpace.s2, HubSpace.s2, HubSpace.s4, HubSpace.s3),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: '返回',
                    icon: const Icon(Icons.arrow_back_rounded,
                        color: HubColors.txt),
                  ),
                  _Cover(
                      services: widget.services, url: card.cover, size: 64),
                  const SizedBox(width: HubSpace.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          card.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: HubFont.title,
                              fontWeight: FontWeight.w700,
                              color: HubColors.txt),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            card.metaText,
                            if (card.note.isNotEmpty) card.note,
                          ].where((e) => e.isNotEmpty).join(' · '),
                          style: TextStyle(
                              fontSize: HubFont.cap, color: HubColors.txtDim),
                        ),
                        if (_songs != null && _songs!.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            '这里显示可播放的 ${_songs!.length} 首'
                            '${card.trackCount > _songs!.length ? '，VIP/试听片段已过滤' : ''}',
                            style: TextStyle(
                                fontSize: HubFont.cap,
                                color: HubColors.txtDim),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (_songs != null && _songs!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    HubSpace.s4, 0, HubSpace.s4, HubSpace.s3),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          final songs = _songs!;
                          widget.services.hub.playInQueue(songs, 0);
                          showPlayer(context, widget.services);
                        },
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('播放全部'),
                      ),
                    ),
                    const SizedBox(width: HubSpace.s2),
                    OutlinedButton.icon(
                      onPressed: () {
                        widget.services.hub.playShuffled(_songs!);
                        showPlayer(context, widget.services);
                      },
                      icon: const Icon(Icons.shuffle_rounded, size: 16),
                      label: const Text('随机'),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1, color: HubColors.sep),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final s = widget.services;
    final songs = _songs;
    if (songs == null) {
      return ListView.builder(
        itemCount: 6,
        itemBuilder: (_, _) => const SkeletonRow(),
      );
    }
    if (songs.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('这个歌单暂时没有可播放的曲目',
                style:
                    TextStyle(fontSize: HubFont.body, color: HubColors.txtDim)),
            const SizedBox(height: HubSpace.s3),
            TextButton(
              onPressed: () => _load(refresh: true),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    return ListenableBuilder(
      listenable: Listenable.merge([s.downloads, s.hub]),
      builder: (context, _) {
        final hub = s.hub;
        return ListView.builder(
          itemCount: songs.length,
          itemBuilder: (context, i) {
            final row = songs[i];
            final isCur = hub.current != null &&
                hub.current!.src == row.src &&
                hub.current!.id == row.id;
            return SongTile(
              services: s,
              song: row,
              job: s.downloads.jobOf(row),
              isCurrent: isCur,
              onPlay: () {
                s.hub.playInQueue(songs, i);
                showPlayer(context, s);
              },
              onDownload: () {
                if (s.downloads.isDownloading(row)) {
                  s.downloads.cancel(row);
                } else {
                  s.downloads.start(row);
                }
              },
            );
          },
        );
      },
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.services, required this.url, required this.size});

  final AppServices services;
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(HubRadius.s),
      child: SizedBox(
        width: size,
        height: size,
        child: CoverImage(
          services: services,
          url: url,
          placeholder: _placeholder(),
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
        color: HubColors.bgCard,
        alignment: Alignment.center,
        child: const Icon(Icons.music_note_rounded,
            size: 28, color: HubColors.txtDim),
      );
}
