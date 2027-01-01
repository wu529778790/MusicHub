/// 歌手承载页：全部热门歌手（网格）+ 单个歌手页（头像 + 可播热歌列表）。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import '../core/result_merge.dart';
import '../core/search_engine.dart';
import 'cover_image.dart';
import 'player_page.dart';
import 'skeleton_row.dart';
import 'song_tile.dart';
import 'theme.dart';

Widget _singerAvatarCircle(
    AppServices services, String name, double size) {
  Widget fallback() => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          color: HubColors.bgCard,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          name.characters.first,
          style: TextStyle(
              fontSize: size * 0.36,
              fontWeight: FontWeight.w600,
              color: HubColors.txtHeader),
        ),
      );
  return ClipOval(
    child: SizedBox(
      width: size,
      height: size,
      child: FutureBuilder<String>(
        future: services.homeFeed.singerAvatar(name),
        builder: (context, snap) => CoverImage(
          services: services,
          url: snap.data ?? '',
          placeholder: fallback(),
        ),
      ),
    ),
  );
}

/// 全部热门歌手网格。
class SingersPage extends StatelessWidget {
  const SingersPage({
    super.key,
    required this.services,
    required this.names,
  });

  final AppServices services;
  final List<String> names;

  @override
  Widget build(BuildContext context) {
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
                  Text('热门歌手',
                      style: TextStyle(
                          fontSize: HubFont.title + 3,
                          fontWeight: FontWeight.w800,
                          color: HubColors.txt)),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  const pad = HubSpace.s4;
                  const cols = 4;
                  const gap = HubSpace.s3;
                  final itemW = (c.maxWidth - pad * 2 - gap * (cols - 1)) / cols;
                  final size = itemW < 60 ? itemW : 60.0;
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(
                        pad, HubSpace.s2, pad, HubSpace.s4),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: gap,
                      mainAxisSpacing: HubSpace.s3,
                      childAspectRatio: itemW / (size + 26),
                    ),
                    itemCount: names.length,
                    itemBuilder: (context, i) {
                      final name = names[i];
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => SingerPage(
                                services: services, name: name),
                          ));
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _singerAvatarCircle(services, name, size),
                            const SizedBox(height: 5),
                            Text(name,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: HubFont.cap,
                                    color: HubColors.txtHeader),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ],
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

/// 单个歌手页：头像 + 名字 + 四源聚合出来的可播热歌（边搜边出）。
class SingerPage extends StatefulWidget {
  const SingerPage({super.key, required this.services, required this.name});

  final AppServices services;
  final String name;

  @override
  State<SingerPage> createState() => _SingerPageState();
}

class _SingerPageState extends State<SingerPage> {
  late final SearchEngine _engine =
      SearchEngine(session: widget.services.session);

  @override
  void initState() {
    super.initState();
    _engine.query(widget.name);
  }

  @override
  void dispose() {
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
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
                  _singerAvatarCircle(s, widget.name, 56),
                  const SizedBox(width: HubSpace.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.name,
                            style: TextStyle(
                                fontSize: HubFont.player + 1,
                                fontWeight: FontWeight.w800,
                                color: HubColors.txt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text('热门可播歌曲',
                            style: TextStyle(
                                fontSize: HubFont.cap,
                                color: HubColors.txtDim)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: _engine,
              builder: (context, _) {
                if (!_engine.searching) return const SizedBox.shrink();
                return const LinearProgressIndicator(
                  minHeight: 2,
                  color: HubColors.txt,
                  backgroundColor: HubColors.bgAlt,
                );
              },
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: _engine,
                builder: (context, _) => _body(s),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(AppServices s) {
    final songs = mergeSearchRows(_engine.allReady);
    if (songs.isEmpty) {
      if (_engine.searching) {
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
              child: Row(
                children: [
                  const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: HubColors.txtDim),
                  ),
                  const SizedBox(width: 8),
                  Text('正在搜索 ${widget.name} 的歌…',
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim)),
                ],
              ),
            ),
            for (var i = 0; i < 4; i++) const SkeletonRow(),
          ],
        );
      }
      final offline = _engine.offline;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(offline ? Icons.wifi_off_rounded : Icons.search_off_rounded,
                  size: 40, color: HubColors.txtDim),
              const SizedBox(height: 10),
              Text(
                  offline
                      ? '网络好像断了，检查网络后再试'
                      : '暂时没找到「${widget.name}」的可播放歌曲',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: HubFont.body, color: HubColors.txt)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _engine.query(widget.name),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    final hub = s.hub;
    final showSkeleton = _engine.searching;
    return ListView.builder(
      itemCount: songs.length + (showSkeleton ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= songs.length) return const SkeletonRow();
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
  }
}

/// 供其它页面复用：按歌手名打开歌手页。
void openSingerPage(
    BuildContext context, AppServices services, String name) {
  Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => SingerPage(services: services, name: name),
  ));
}
