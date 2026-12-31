/// 搜索页 —— 顶部搜索框 + 源筛选 chips + 按源分组的歌曲列表。
/// 点行 = 带整批可见结果进播放队列并打开播放页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/search_engine.dart';
import '../core/song.dart';
import 'player_page.dart';
import 'skeleton_row.dart';
import 'song_tile.dart';
import 'theme.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.services, this.autoSearch = ''});

  final AppServices services;
  final String autoSearch;

  @override
  SearchPageState createState() => SearchPageState();
}

class SearchPageState extends State<SearchPage> {
  final _controller = TextEditingController();
  int _filter = -1; // -1 = 全部，其余 = widget.services.engine.sources 下标

  /// 搜过之后首页内容被结果替换；再点一次「首页」Tab 回到首页。
  bool _showHome = true;

  /// AppShell 调：再次点首页 Tab 时回首页。
  void backHome() => setState(() => _showHome = true);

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
    if (kw.isEmpty) return;
    _showHome = false;
    // 引擎 query 自带 runId 作废旧轮，上一轮还在探测时点新词 = 直接切过去，
    // 不做 searching 防重入守卫（那会把探测期的点击静默吞掉）。
    widget.services.engine.query(kw);
    widget.services.recent.add(kw);
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.services.engine;
    final s = widget.services;
    return ListenableBuilder(
      listenable: Listenable.merge([engine, s.downloads, s.hub, s.recent]),
      builder: (context, _) {
        final atHome = engine.keyword.isEmpty || _showHome;
        final blocks = atHome
            ? const <SourceBlock>[]
            : [
                for (final b in engine.blocks)
                  if (_filter < 0 ||
                      b.source.id == engine.sources[_filter].id) b
              ];
        final songs = [for (final b in blocks) ...b.rows];

        return PopScope(
          // 结果页按系统返回键回首页，而不是直接退出 app。
          canPop: atHome,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) backHome();
          },
          child: Column(
            children: [
              _searchBar(),
              if (!atHome) _chips(),
              Expanded(
                child: atHome
                    ? _home()
                    : ListView.builder(
                        itemCount: _itemCount(blocks),
                        itemBuilder: (context, i) =>
                            _item(context, blocks, songs, i),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _searchBar() {
    final engine = widget.services.engine;
    final atHome = engine.keyword.isEmpty || _showHome;
    return Padding(
      padding: const EdgeInsets.fromLTRB(HubSpace.s4, 8, HubSpace.s4, 4),
      child: Row(
        children: [
          // 结果页给返回首页的明确入口；系统返回键同样回首页（PopScope）。
          if (!atHome)
            IconButton(
              onPressed: backHome,
              tooltip: '返回首页',
              icon: const Icon(Icons.arrow_back_rounded, color: HubColors.txt),
            ),
          Expanded(
            child: TextField(
              controller: _controller,
              onSubmitted: (_) => _search(),
              textInputAction: TextInputAction.search,
              decoration:
                  const InputDecoration(hintText: '搜索歌名、歌手、专辑'),
            ),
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

  /// 首页内容：最近搜索 + 热门歌手 + 热门歌单，全部点击即搜。
  Widget _home() {
    const singers = ['周杰伦', '林俊杰', '陈奕迅', '邓紫棋', '毛不易', '张学友', '朴树', '王菲'];
    const playlists = [
      ('深夜无损仓', 'Beyond · FLAC 精选', 'Beyond'),
      ('华语经典', '一代人的合唱', '张学友'),
      ('安静时分', '钢琴与纯音乐', '钢琴曲'),
      ('青春回忆', '校园民谣与流行', '朴树'),
    ];
    final recent = widget.services.recent.items;
    return ListView(
      padding: const EdgeInsets.fromLTRB(HubSpace.s4, HubSpace.s3, HubSpace.s4,
          120),
      children: [
        if (recent.isNotEmpty) ...[
          _sectionHead('最近搜索', onClear: () => widget.services.recent.clear()),
          Wrap(
            spacing: HubSpace.s2,
            runSpacing: HubSpace.s2,
            children: [
              for (final kw in recent)
                GestureDetector(
                  onTap: () => _searchKw(kw),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: HubColors.bgCard,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.history_rounded,
                            size: 14, color: HubColors.txtDim),
                        const SizedBox(width: 5),
                        Text(kw,
                            style: TextStyle(
                                fontSize: HubFont.body,
                                color: HubColors.txtHeader)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: HubSpace.s4),
        ],
        _sectionHead('热门歌手'),
        Wrap(
          spacing: HubSpace.s3,
          runSpacing: HubSpace.s3,
          children: [
            for (final name in singers) _singerAvatar(name),
          ],
        ),
        const SizedBox(height: HubSpace.s4),
        _sectionHead('热门歌单'),
        Wrap(
          spacing: HubSpace.s2,
          runSpacing: HubSpace.s2,
          children: [
            for (final (title, sub, kw) in playlists) _playlistCard(title, sub, kw),
          ],
        ),
      ],
    );
  }

  Widget _sectionHead(String title, {VoidCallback? onClear}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: HubSpace.s2),
      child: Row(
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: HubFont.title,
                  fontWeight: FontWeight.w700,
                  color: HubColors.txt)),
          const Spacer(),
          if (onClear != null)
            GestureDetector(
              onTap: onClear,
              child: Text('清空',
                  style: TextStyle(
                      fontSize: HubFont.cap, color: HubColors.txtDim)),
            ),
        ],
      ),
    );
  }

  /// 歌手入口：首字头像圆 + 名字。
  Widget _singerAvatar(String name) {
    return GestureDetector(
      onTap: () => _searchKw(name),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: HubColors.bgCard,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              name.characters.first,
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: HubColors.txtHeader),
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            width: 60,
            child: Text(
              name,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: HubFont.cap, color: HubColors.txtDim),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// 歌单卡片：占位封面块 + 标题 + 副标。歌单=主题词搜索，结果即歌单内容。
  Widget _playlistCard(String title, String sub, String keyword) {
    final w = (MediaQuery.of(context).size.width -
            HubSpace.s4 * 2 - HubSpace.s2) / 2;
    return GestureDetector(
      onTap: () => _searchKw(keyword),
      child: Container(
        width: w,
        padding: const EdgeInsets.all(HubSpace.s3),
        decoration: BoxDecoration(
          color: HubColors.bgCard,
          borderRadius: BorderRadius.circular(HubRadius.m),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: 64,
              decoration: BoxDecoration(
                color: HubColors.bgHover,
                borderRadius: BorderRadius.circular(HubRadius.s),
              ),
              alignment: Alignment.center,
              child: const Icon(Icons.queue_music_rounded,
                  size: 30, color: HubColors.txtDim),
            ),
            const SizedBox(height: HubSpace.s2),
            Text(title,
                style: TextStyle(
                    fontSize: HubFont.song,
                    fontWeight: FontWeight.w600,
                    color: HubColors.txt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            Text(sub,
                style: TextStyle(
                    fontSize: HubFont.cap, color: HubColors.txtDim),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  void _searchKw(String kw) {
    _controller.text = kw;
    _search();
  }

  int _itemCount(List<SourceBlock> blocks) {
    var n = 0;
    for (final b in blocks) {
      n += 1 + _blockRowCount(b);
    }
    return n;
  }

  /// 一个源块在结果列表里的行数：没数据（搜索中/探测中）铺骨架；
  /// 探测完 0 行（付费/试听被滤光）与出错块不再铺骨架——那是不可点的假行，
  /// 只留组头的提示文字。
  int _blockRowCount(SourceBlock b) =>
      b.rows.isNotEmpty
          ? b.rows.length
          : (b.phase == 'searching' || b.phase == 'probing' ? 4 : 0);

  Widget _item(
      BuildContext context, List<SourceBlock> blocks, List<Song> songs, int i) {
    var skip = 0;
    for (final b in blocks) {
      if (i < skip + 1) return _groupHead(b);
      skip += 1;
      final n = _blockRowCount(b);
      if (i < skip + n) {
        if (b.rows.isEmpty) return const SkeletonRow();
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
      skip += n;
    }
    return const SizedBox.shrink();
  }

  Widget _groupHead(SourceBlock b) {
    final (String label, Color color) = switch (b.phase) {
      'searching' => ('搜索中…', HubColors.txtDim),
      'probing' => ('探测中 ${b.probed} · 逐行校验直链与付费', HubColors.txtDim),
      'error' => (b.error.isEmpty ? '出错了' : b.error, HubColors.danger),
      _ => (b.rows.isEmpty
          ? '0 首 · 付费/试听片段已过滤'
          : '${b.rows.length} 首', HubColors.txtDim),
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
