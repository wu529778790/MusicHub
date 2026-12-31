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

  /// 搜索中/探测中的源块在扁平列表里铺的骨架行数。
  static const _skeletonRows = 4;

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
    // 收起键盘：搜完直接看结果，不让软键盘盖住半屏列表。
    FocusManager.instance.primaryFocus?.unfocus();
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
        // 扁平化结果：不按源分组（用户只关心能不能听），同名词去重——
        // 不同源搜到同一首歌只留一条，先到的源优先。只展示探测完（done）的块：
        // 探测中的块行还没定稿（缺直链/可能是试听片段，收尾会被滤掉），提前
        // 展示并可点击会出现「点了播失败、随后这行又消失」。未完成的块铺骨架。
        final songs = <Song>[];
        final loadingBlocks = <SourceBlock>[];
        final seen = <String>{};
        for (final b in atHome ? const <SourceBlock>[] : engine.blocks) {
          if (b.phase != 'done') {
            if (b.phase == 'searching' || b.phase == 'probing') {
              loadingBlocks.add(b);
            }
            continue;
          }
          for (final r in b.rows) {
            final k = '${r.name}|${r.artist}';
            if (seen.contains(k)) continue;
            seen.add(k);
            songs.add(r);
          }
        }
        final itemCount = songs.length + loadingBlocks.length * _skeletonRows;

        return PopScope(
          // 结果页按系统返回键回首页，而不是直接退出 app。
          canPop: atHome,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) backHome();
          },
          child: Column(
            children: [
              _searchBar(),
              Expanded(
                child: atHome
                    ? _home()
                    : (songs.isEmpty &&
                            loadingBlocks.isEmpty &&
                            !engine.searching)
                        ? _emptyResult(engine.keyword)
                        : ListView.builder(
                            itemCount: itemCount,
                            itemBuilder: (context, i) {
                              if (i >= songs.length) {
                                return const SkeletonRow();
                              }
                              final row = songs[i];
                              return SongTile(
                                services: s,
                                song: row,
                                job: s.downloads.jobOf(row),
                                isCurrent: _isCurrent(s, row),
                                onPlay: () => _play(songs, row),
                                onDownload: () => _download(s, row),
                              );
                            },
                          ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _emptyResult(String kw) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off_rounded,
                size: 44, color: HubColors.txtDim),
            const SizedBox(height: 12),
            Text('没有找到「$kw」的可播放版本',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: HubFont.song, color: HubColors.txt)),
            const SizedBox(height: 8),
            Text('付费/试听片段与无效结果已自动过滤，换个歌名或歌手再试试',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: HubFont.cap, color: HubColors.txtDim)),
          ],
        ),
      ),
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
              decoration: InputDecoration(
                hintText: '搜索歌名、歌手、专辑',
                suffixIcon: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _controller,
                  builder: (context, v, _) => v.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: '清空',
                          onPressed: _controller.clear,
                          icon: const Icon(Icons.close_rounded,
                              size: 18, color: HubColors.txtDim),
                        ),
                ),
              ),
            ),
          ),
        ],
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

  bool _isCurrent(AppServices s, Song row) =>
      s.hub.current != null &&
      s.hub.current!.src == row.src &&
      s.hub.current!.id == row.id;

  void _play(List<Song> songs, Song row) {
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
