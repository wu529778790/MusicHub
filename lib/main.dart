import 'package:flutter/material.dart';

import 'core/download_manager.dart';
import 'core/player.dart';
import 'core/search_engine.dart';
import 'core/song.dart';
import 'core/sources/http_session.dart';
import 'ui/theme.dart';

void main() {
  runApp(const MusicHubApp());
}

class MusicHubApp extends StatelessWidget {
  const MusicHubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MusicHub',
      debugShowCheckedModeBanner: false,
      theme: buildHubTheme(),
      home: const SearchPage(),
    );
  }
}

/// 搜索页：四源并发搜索 → 探测补直链/体积 → 按源分组展示 → 点行下载（行内进度）。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  // 冒烟入口：flutter run --dart-define=AUTO_SEARCH=周杰伦 启动即自动搜索（正常启动不生效）。
  static const _autoSearch = String.fromEnvironment('AUTO_SEARCH');

  final _controller = TextEditingController();
  final _session = HttpSession();
  late final _engine = SearchEngine(session: _session);
  late final _downloads = DownloadManager(session: _session);
  late final _hub = HubPlayer(downloads: _downloads);

  @override
  void initState() {
    super.initState();
    if (_autoSearch.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller.text = _autoSearch;
        _search();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _hub.dispose();
    _downloads.dispose();
    _engine.dispose();
    _session.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          // 顶栏：标题 + 搜索框
          Container(
            color: HubColors.bgAlt,
            padding: const EdgeInsets.fromLTRB(
                HubSpace.s4, HubSpace.s4, HubSpace.s4, HubSpace.s3),
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  Text(
                    'MusicHub',
                    style: TextStyle(
                      fontSize: HubFont.title,
                      fontWeight: FontWeight.w600,
                      color: HubColors.txt,
                    ),
                  ),
                  const SizedBox(width: HubSpace.s4),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      onSubmitted: (_) => _search(),
                      decoration: const InputDecoration(
                        hintText: '搜索歌名、歌手、专辑',
                        prefixIcon: Icon(Icons.search, color: HubColors.txtDim),
                      ),
                    ),
                  ),
                  const SizedBox(width: HubSpace.s2),
                  IconButton(
                    onPressed: _search,
                    tooltip: '搜索',
                    icon: const Icon(Icons.arrow_forward,
                        color: HubColors.txt),
                  ),
                ],
              ),
            ),
          ),
          // 结果区：按源分组的列表
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge([_engine, _downloads, _hub]),
              builder: (context, _) {
                if (_engine.keyword.isEmpty) {
                  return Center(
                    child: Text(
                      '搜索结果会显示在这里',
                      style: TextStyle(
                          color: HubColors.txtDim, fontSize: HubFont.body),
                    ),
                  );
                }
                return ListView.builder(
                  itemCount: _engine.blocks.fold<int>(
                      0, (n, b) => n + _blockChildren(b).length),
                  itemBuilder: (context, i) {
                    var skip = 0;
                    for (final b in _engine.blocks) {
                      final children = _blockChildren(b);
                      if (i < skip + children.length) {
                        return children[i - skip];
                      }
                      skip += children.length;
                    }
                    return const SizedBox.shrink();
                  },
                );
              },
            ),
          ),
          // 底部播放条（边下边播）
          _PlayerBar(hub: _hub),
        ],
      ),
    );
  }

  void _search() {
    final kw = _controller.text.trim();
    if (kw.isEmpty || _engine.searching) return;
    _engine.query(kw);
  }

  /// 一个源块展开成 UI 列表：头部 1 行 + 每首歌 1 行（下载中的行多 1 行进度条）。
  List<Widget> _blockChildren(SourceBlock b) {
    return [
      _BlockHeader(block: b),
      for (final row in b.rows)
        _SongTile(
          song: row,
          job: _downloads.jobOf(row),
          onTap: () {
            if (_downloads.isDownloading(row)) {
              _downloads.cancel(row);
            } else {
              _downloads.start(row);
            }
          },
          onPlay: () => _hub.play(row),
        ),
    ];
  }
}

class _PlayerBar extends StatelessWidget {
  final HubPlayer hub;
  const _PlayerBar({required this.hub});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final song = hub.current;
        return Container(
      color: HubColors.bgSide,
      padding: const EdgeInsets.symmetric(
          horizontal: HubSpace.s4, vertical: HubSpace.s2),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 播放进度（已播/总时长）
            StreamBuilder<Duration>(
              stream: hub.positionStream,
              builder: (context, snap) {
                final pos = snap.data ?? Duration.zero;
                final dur = hub.duration;
                final value =
                    (dur == null || dur.inMilliseconds <= 0) ? 0.0 : pos.inMilliseconds / dur.inMilliseconds;
                return SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    value: value.clamp(0.0, 1.0),
                    minHeight: 2,
                  ),
                );
              },
            ),
            Row(
              children: [
                IconButton(
                  onPressed: song == null ? null : hub.toggle,
                  icon: Icon(
                    hub.playing ? Icons.pause : Icons.play_arrow,
                    color: song == null ? HubColors.txtDim : HubColors.txt,
                  ),
                ),
                const SizedBox(width: HubSpace.s2),
                Expanded(
                  child: Text(
                    song == null
                        ? '尚未播放'
                        : '${song.name} - ${song.artist}',
                    style: TextStyle(
                        color: song == null
                            ? HubColors.txtDim
                            : HubColors.txt,
                        fontSize: HubFont.body),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hub.error.isNotEmpty)
                  Flexible(
                    child: Text(
                      hub.error,
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.danger),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
        );
      },
    );
  }
}

class _BlockHeader extends StatelessWidget {
  final SourceBlock block;
  const _BlockHeader({required this.block});

  @override
  Widget build(BuildContext context) {
    final (String label, Color color) = switch (block.phase) {
      'searching' => ('搜索中…', HubColors.txtDim),
      'probing' => ('探测中 ${block.probed}', HubColors.txtDim),
      'error' => (block.error.isEmpty ? '出错了' : block.error, HubColors.danger),
      _ => ('${block.rows.length} 首', HubColors.txtHeader),
    };
    return Container(
      color: HubColors.bgAlt,
      padding: const EdgeInsets.symmetric(
          horizontal: HubSpace.s4, vertical: HubSpace.s2),
      child: Row(
        children: [
          Text(
            block.source.name,
            style: TextStyle(
              fontSize: HubFont.body,
              fontWeight: FontWeight.w600,
              color: HubColors.txt,
            ),
          ),
          const SizedBox(width: HubSpace.s2),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: HubFont.cap, color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _SongTile extends StatelessWidget {
  final Song song;
  final DownloadJob? job;
  final VoidCallback onTap;
  final VoidCallback onPlay;

  const _SongTile({
    required this.song,
    required this.job,
    required this.onTap,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final downloading = job?.state == JobState.downloading;
    final meta = [
      if (song.ext.isNotEmpty) song.ext.toUpperCase(),
      if (song.sizeText.isNotEmpty) song.sizeText.trim(),
    ].join(' · ');
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: HubSpace.s4, vertical: HubSpace.s3),
            child: Row(
              children: [
                // 状态图标
                _stateIcon(),
                const SizedBox(width: HubSpace.s3),
                // 歌名 + 元信息
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${song.name} - ${song.artist}',
                        style: TextStyle(
                            fontSize: HubFont.body, color: HubColors.txt),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          style: TextStyle(
                              fontSize: HubFont.cap, color: HubColors.txtDim),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                // 错误提示
                if (job?.state == JobState.error)
                  Flexible(
                    child: Text(
                      job!.error,
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.danger),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                // 播放按钮（边下边播）
                IconButton(
                  onPressed: onPlay,
                  visualDensity: VisualDensity.compact,
                  tooltip: '播放',
                  icon: const Icon(Icons.play_circle_outline,
                      color: HubColors.txt, size: 28),
                ),
              ],
            ),
          ),
        ),
        // 行内下载进度
        if (downloading)
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: HubSpace.s4),
            child: SizedBox(
              height: 2,
              child: LinearProgressIndicator(
                value: job!.fraction,
                minHeight: 2,
              ),
            ),
          ),
        const Divider(height: 1),
      ],
    );
  }

  Widget _stateIcon() {
    return switch (job?.state) {
      JobState.downloading => const Icon(Icons.stop, color: HubColors.txt),
      JobState.done =>
        const Icon(Icons.check_circle_outline, color: HubColors.barDone),
      JobState.error => const Icon(Icons.error_outline, color: HubColors.danger),
      _ => const Icon(Icons.download, color: HubColors.txtDim),
    };
  }
}
