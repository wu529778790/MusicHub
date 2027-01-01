/// 首页「查看全部」承载页：全部歌单 / 全部新歌 / 全部排行榜。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import '../core/home_feed.dart';
import '../core/song.dart';
import 'cover_image.dart';
import 'player_page.dart';
import 'playlist_page.dart';
import 'skeleton_row.dart';
import 'song_tile.dart';
import 'theme.dart';

/// 页面顶栏：返回箭头 + 标题（三页共用）。
class _PageHead extends StatelessWidget {
  const _PageHead({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(HubSpace.s2, HubSpace.s2, HubSpace.s4, HubSpace.s3),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back_rounded, color: HubColors.txt),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: HubFont.title + 3,
                        fontWeight: FontWeight.w800,
                        color: HubColors.txt)),
                if (subtitle != null)
                  Text(subtitle!,
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded,
                size: 40, color: HubColors.txtDim),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: HubFont.body, color: HubColors.txt)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _skeletonBox() => Container(
      decoration: BoxDecoration(
        color: HubColors.bgHover,
        borderRadius: BorderRadius.circular(HubRadius.m),
      ),
    );

/// 骨架脉冲容器：统一一套呼吸动画。
class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});

  final Widget child;

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 0.9).animate(
        CurvedAnimation(parent: _c, curve: Curves.easeInOut),
      ),
      child: widget.child,
    );
  }
}

// ============================================================
// 全部歌单
// ============================================================

class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({super.key, required this.services});

  final AppServices services;

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
  List<PlaylistCard>? _list;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (mounted) setState(() => _failed = false);
    final r =
        await widget.services.homeFeed.morePlaylists(refresh: refresh);
    if (!mounted) return;
    setState(() {
      if (r == null) {
        _failed = true;
      } else {
        _list = r;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HubColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            const _PageHead(title: '全部歌单', subtitle: '为你推荐的可播歌单'),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_failed) {
      return _ErrorRetry(
        message: '歌单没加载出来，检查网络后再试一次',
        onRetry: () => _load(refresh: true),
      );
    }
    final list = _list;
    if (list == null) {
      return LayoutBuilder(
        builder: (context, c) {
          const pad = HubSpace.s4;
          const gap = HubSpace.s3;
          final w = (c.maxWidth - pad * 2 - gap) / 2;
          return _Pulse(
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(pad),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: gap,
                mainAxisSpacing: HubSpace.s4,
                childAspectRatio: w / (w + 80),
              ),
              itemCount: 6,
              itemBuilder: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(aspectRatio: 1, child: _skeletonBox()),
                  const SizedBox(height: 8),
                  _skeletonBoxLine(w * 0.86, 11),
                  const SizedBox(height: 6),
                  _skeletonBoxLine(w * 0.5, 9),
                ],
              ),
            ),
          );
        },
      );
    }
    return RefreshIndicator(
      color: HubColors.txt,
      backgroundColor: HubColors.bgAlt,
      onRefresh: () => _load(refresh: true),
      child: LayoutBuilder(
        builder: (context, c) {
          const pad = HubSpace.s4;
          const gap = HubSpace.s3;
          final w = (c.maxWidth - pad * 2 - gap) / 2;
          return GridView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(pad),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: gap,
              mainAxisSpacing: HubSpace.s4,
              childAspectRatio: w / (w + 80),
            ),
            itemCount: list.length,
            itemBuilder: (context, i) => _PlaylistGridCard(
              services: widget.services,
              card: list[i],
            ),
          );
        },
      ),
    );
  }
}

Widget _skeletonBoxLine(double w, double h) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: HubColors.bgHover,
        borderRadius: BorderRadius.circular(5),
      ),
    );

class _PlaylistGridCard extends StatelessWidget {
  const _PlaylistGridCard({required this.services, required this.card});

  final AppServices services;
  final PlaylistCard card;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PlaylistPage(services: services, card: card),
        ));
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(HubRadius.m),
              child: CoverImage(
                services: services,
                url: card.cover,
                placeholder: Container(
                  color: HubColors.bgCard,
                  alignment: Alignment.center,
                  child: const Icon(Icons.music_note_rounded,
                      size: 34, color: HubColors.txtDim),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(card.title,
              style: TextStyle(
                  fontSize: HubFont.song,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                  color: HubColors.txt),
              maxLines: 2,
              overflow: TextOverflow.ellipsis),
          const SizedBox(height: 3),
          Text(card.metaText,
              style: TextStyle(fontSize: HubFont.cap, color: HubColors.txtDim),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
        ],
      ),
    );
  }
}

// ============================================================
// 全部新歌
// ============================================================

class NewSongsPage extends StatefulWidget {
  const NewSongsPage({super.key, required this.services});

  final AppServices services;

  @override
  State<NewSongsPage> createState() => _NewSongsPageState();
}

class _NewSongsPageState extends State<NewSongsPage> {
  List<Song>? _songs;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (mounted) setState(() => _failed = false);
    final r =
        await widget.services.homeFeed.moreHotSongs(refresh: refresh);
    if (!mounted) return;
    setState(() {
      if (r == null) {
        _failed = true;
      } else {
        _songs = r;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    final songs = _songs;
    return Scaffold(
      backgroundColor: HubColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            const _PageHead(title: '全部新歌', subtitle: '只显示可播放的版本'),
            if (songs != null && songs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    HubSpace.s4, 0, HubSpace.s4, HubSpace.s3),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          s.hub.playInQueue(songs, 0);
                          showPlayer(context, s);
                        },
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('播放全部'),
                      ),
                    ),
                    const SizedBox(width: HubSpace.s2),
                    OutlinedButton.icon(
                      onPressed: () {
                        s.hub.playShuffled(songs);
                        showPlayer(context, s);
                      },
                      icon: const Icon(Icons.shuffle_rounded, size: 16),
                      label: const Text('随机'),
                    ),
                  ],
                ),
              ),
            Expanded(child: _body(songs)),
          ],
        ),
      ),
    );
  }

  Widget _body(List<Song>? songs) {
    final s = widget.services;
    if (_failed) {
      return _ErrorRetry(
        message: '新歌没加载出来，检查网络后再试一次',
        onRetry: () => _load(refresh: true),
      );
    }
    if (songs == null) {
      return ListView.builder(
        itemCount: 8,
        itemBuilder: (_, _) => const SkeletonRow(),
      );
    }
    if (songs.isEmpty) {
      return Center(
        child: Text('暂时没有可播放的新歌，稍后再来看看',
            style: TextStyle(fontSize: HubFont.body, color: HubColors.txtDim)),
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

// ============================================================
// 全部排行榜
// ============================================================

class ChartsPage extends StatelessWidget {
  const ChartsPage({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final feed = services.homeFeed;
    return Scaffold(
      backgroundColor: HubColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            const _PageHead(title: '排行榜', subtitle: '官方榜单，点进去听可播曲目'),
            Expanded(
              child: ListenableBuilder(
                listenable: feed,
                builder: (context, _) {
                  final charts = feed.charts;
                  if (charts.isEmpty) {
                    return _ErrorRetry(
                      message: '排行榜没加载出来',
                      onRetry: () => feed.load(force: true),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                        HubSpace.s4, 0, HubSpace.s4, HubSpace.s4),
                    itemCount: charts.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: HubSpace.s2),
                    itemBuilder: (context, i) {
                      final c = charts[i];
                      return InkWell(
                        borderRadius: BorderRadius.circular(HubRadius.m),
                        onTap: () {
                          Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => PlaylistPage(
                                services: services, card: c),
                          ));
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius:
                                    BorderRadius.circular(HubRadius.s),
                                child: SizedBox(
                                  width: 56,
                                  height: 56,
                                  child: CoverImage(
                                    services: services,
                                    url: c.cover,
                                    placeholder: Container(
                                      color: HubColors.bgCard,
                                      alignment: Alignment.center,
                                      child: const Icon(
                                          Icons.leaderboard_rounded,
                                          size: 24,
                                          color: HubColors.txtDim),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: HubSpace.s3),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(c.title,
                                        style: TextStyle(
                                            fontSize: HubFont.song,
                                            fontWeight: FontWeight.w600,
                                            color: HubColors.txt),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 3),
                                    Text(
                                      [
                                        if (c.trackCount > 0)
                                          '${c.trackCount} 首',
                                        if (c.note.isNotEmpty) c.note,
                                      ].join(' · '),
                                      style: TextStyle(
                                          fontSize: HubFont.cap,
                                          color: HubColors.txtDim),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded,
                                  color: HubColors.txtDim),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
