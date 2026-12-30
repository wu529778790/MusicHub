/// 搜索页 —— 顶部搜索框 + 源筛选 chips + 按源分组的歌曲列表。
/// 点行 = 带整批可见结果进播放队列并打开播放页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/search_engine.dart';
import '../core/song.dart';
import 'player_page.dart';
import 'song_tile.dart';
import 'theme.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.services, this.autoSearch = ''});

  final AppServices services;
  final String autoSearch;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  int _filter = -1; // -1 = 全部，其余 = widget.services.engine.sources 下标

  @override
  void initState() {
    super.initState();
    if (widget.autoSearch.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller.text = widget.autoSearch;
        _search();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _search() {
    final kw = _controller.text.trim();
    if (kw.isEmpty || widget.services.engine.searching) return;
    widget.services.engine.query(kw);
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.services.engine;
    final s = widget.services;
    return ListenableBuilder(
      listenable: Listenable.merge([engine, s.downloads, s.hub]),
      builder: (context, _) {
        final blocks = (engine.keyword.isEmpty)
            ? const <SourceBlock>[]
            : [
                for (final b in engine.blocks)
                  if (_filter < 0 ||
                      b.source.id == engine.sources[_filter].id) b
              ];
        final songs = [for (final b in blocks) ...b.rows];

        return Column(
          children: [
            _searchBar(),
            _chips(),
            Expanded(
              child: engine.keyword.isEmpty
                  ? _empty()
                  : ListView.builder(
                      itemCount: _itemCount(blocks),
                      itemBuilder: (context, i) =>
                          _item(context, blocks, songs, i),
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(HubSpace.s4, 8, HubSpace.s4, 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              onSubmitted: (_) => _search(),
              textInputAction: TextInputAction.search,
              decoration:
                  const InputDecoration(hintText: '搜索歌名、歌手、专辑'),
            ),
          ),
          const SizedBox(width: HubSpace.s2),
          IconButton(
            onPressed: _search,
            tooltip: '搜索',
            icon: const Icon(Icons.arrow_forward_rounded,
                color: HubColors.txt),
          ),
        ],
      ),
    );
  }

  Widget _chips() {
    final engine = widget.services.engine;
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding:
            const EdgeInsets.symmetric(horizontal: HubSpace.s4, vertical: 6),
        children: [
          _chip('全部', -1),
          for (var i = 0; i < engine.sources.length; i++)
            _chip(engine.sources[i].name, i),
        ],
      ),
    );
  }

  Widget _chip(String label, int index) {
    final on = _filter == index;
    return Padding(
      padding: const EdgeInsets.only(right: HubSpace.s2),
      child: GestureDetector(
        onTap: () => setState(() => _filter = index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: on ? HubColors.txt : HubColors.bgAlt,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: HubFont.body,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? HubColors.onAccent : HubColors.txtDim,
            ),
          ),
        ),
      ),
    );
  }

  /// 空状态：热词（点击直接搜）。
  Widget _empty() {
    const hot = ['晴天 周杰伦', '夜曲', '毛不易', '告白气球', '海阔天空'];
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.music_note_rounded,
              size: 44, color: HubColors.txtDim),
          const SizedBox(height: HubSpace.s2),
          Text('搜首歌试试', style: TextStyle(color: HubColors.txtDim, fontSize: HubFont.body)),
          const SizedBox(height: HubSpace.s4),
          Wrap(
            spacing: HubSpace.s2,
            runSpacing: HubSpace.s2,
            alignment: WrapAlignment.center,
            children: [
              for (final w in hot)
                GestureDetector(
                  onTap: () {
                    _controller.text = w;
                    _search();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: HubColors.bgCard,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(w,
                        style: TextStyle(
                            fontSize: HubFont.body,
                            color: HubColors.txtHeader)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  int _itemCount(List<SourceBlock> blocks) {
    var n = 0;
    for (final b in blocks) {
      n += 1 + b.rows.length;
    }
    return n;
  }

  Widget _item(
      BuildContext context, List<SourceBlock> blocks, List<Song> songs, int i) {
    var skip = 0;
    for (final b in blocks) {
      if (i < skip + 1) return _groupHead(b);
      skip += 1;
      if (i < skip + b.rows.length) {
        final row = b.rows[i - skip];
        final s = widget.services;
        return SongTile(
          services: s,
          song: row,
          job: s.downloads.jobOf(row),
          isCurrent: _isCurrent(s, row),
          onPlay: () => _play(songs, row, b),
          onDownload: () => _download(s, row),
        );
      }
      skip += b.rows.length;
    }
    return const SizedBox.shrink();
  }

  Widget _groupHead(SourceBlock b) {
    final (String label, Color color) = switch (b.phase) {
      'searching' => ('搜索中…', HubColors.txtDim),
      'probing' => ('探测中 ${b.probed}', HubColors.txtDim),
      'error' => (b.error.isEmpty ? '出错了' : b.error, HubColors.danger),
      _ => ('${b.rows.length} 首', HubColors.txtDim),
    };
    return Padding(
      padding:
          const EdgeInsets.fromLTRB(HubSpace.s4, 14, HubSpace.s4, 4),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
                color: HubColors.txtDim, shape: BoxShape.circle),
          ),
          const SizedBox(width: HubSpace.s2),
          Text(b.source.name,
              style: TextStyle(
                  fontSize: HubFont.title,
                  fontWeight: FontWeight.w700,
                  color: HubColors.txt)),
          const SizedBox(width: HubSpace.s2),
          Expanded(
            child: Text(label,
                style:
                    TextStyle(fontSize: HubFont.cap, color: color),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  bool _isCurrent(AppServices s, Song row) =>
      s.hub.current != null &&
      s.hub.current!.src == row.src &&
      s.hub.current!.id == row.id;

  void _play(List<Song> songs, Song row, SourceBlock b) {
    final s = widget.services;
    // 歌曲行可能在行还在探测时被点（songs 未含它）——至少保证单曲可播。
    final idx = songs.indexWhere(
        (e) => e.src == row.src && e.id == row.id);
    if (idx >= 0) {
      s.hub.playInQueue(songs, idx);
    } else {
      s.hub.play(row);
    }
    showPlayer(context, s);
  }

  void _download(AppServices s, Song row) {
    if (s.downloads.isDownloading(row)) {
      s.downloads.cancel(row);
    } else {
      s.downloads.start(row);
    }
  }
}
