/// 收藏页 —— 本地收藏列表（收藏先后序），点行播放整表为队列，行尾可取消收藏。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import 'player_page.dart';
import 'song_tile.dart';
import 'theme.dart';

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final s = services;
    return ListenableBuilder(
      listenable: Listenable.merge([s.favorites, s.downloads, s.hub]),
      builder: (context, _) {
        final songs = s.favorites.songs;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  20, 10, 20, 0),
              child: Text('收藏',
                  style: TextStyle(
                      fontSize: HubFont.page,
                      fontWeight: FontWeight.w800,
                      color: HubColors.txt)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, HubSpace.s2),
              child: Text('${songs.length} 首 · 本地保存',
                  style: TextStyle(
                      fontSize: HubFont.cap, color: HubColors.txtDim)),
            ),
            if (songs.isNotEmpty)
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
            Expanded(
              child: songs.isEmpty
                  ? Center(
                      child: Text('还没收藏，播放页里点心形按钮收藏',
                          style: TextStyle(
                              fontSize: HubFont.body,
                              color: HubColors.txtDim)),
                    )
                  : ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (context, i) {
                        final song = songs[i];
                        final hub = s.hub;
                        final isCur = hub.current != null &&
                            hub.current!.src == song.src &&
                            hub.current!.id == song.id;
                        return SongTile(
                          services: s,
                          song: song,
                          job: s.downloads.jobOf(song),
                          isCurrent: isCur,
                          onPlay: () {
                            s.hub.playInQueue(songs, i);
                            showPlayer(context, s);
                          },
                          trailing: IconButton(
                            onPressed: () => s.favorites.toggle(song),
                            visualDensity: VisualDensity.compact,
                            tooltip: '取消收藏',
                            icon: const Icon(Icons.favorite_rounded,
                                color: HubColors.txt, size: 22),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
