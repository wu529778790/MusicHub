/// 搜索页 —— 顶部搜索框 + 源筛选 chips + 按源分组的歌曲列表。
/// 点行 = 带整批可见结果进播放队列并打开播放页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/home_feed.dart';
import '../core/search_engine.dart';
import '../core/song.dart';
import 'cover_image.dart';
import 'player_page.dart';
import 'playlist_page.dart';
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
      listenable: Listenable.merge(
          [engine, s.downloads, s.hub, s.recent, s.homeFeed]),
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

  /// 首页内容：最近搜索 + 推荐歌单（真实接口）+ 热门新歌 + 热门歌手。
  Widget _home() {
    const singers = ['周杰伦', '林俊杰', '陈奕迅', '邓紫棋', '毛不易', '张学友', '朴树', '王菲'];
    final s = widget.services;
    final recent = s.recent.items;
    final feed = s.homeFeed;
    final hot = feed.hotSongs;
    return ListView(
      padding: const EdgeInsets.fromLTRB(HubSpace.s4, HubSpace.s3, HubSpace.s4,
          120),
      children: [
        if (recent.isNotEmpty) ...[
          _sectionHead('最近搜索', onClear: () => s.recent.clear()),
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
        if (feed.playlists.isNotEmpty) ...[
          _sectionHead('推荐歌单'),
          _playlistGrid(feed.playlists),
          const SizedBox(height: HubSpace.s4),
        ],
        if (hot.isNotEmpty) ...[
          _sectionHead('热门新歌'),
          for (var i = 0; i < hot.length; i++)
            SongTile(
              services: s,
              song: hot[i],
              job: s.downloads.jobOf(hot[i]),
              isCurrent: _isCurrent(s, hot[i]),
              onPlay: () {
                s.hub.playInQueue(hot, i);
                showPlayer(context, s);
              },
              onDownload: () => _download(s, hot[i]),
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
      ],
    );
  }

  Widget _playlistGrid(List<PlaylistCard> cards) {
    final w = (MediaQuery.of(context).size.width -
            HubSpace.s4 * 2 - HubSpace.s2) /
        2;
    return Wrap(
      spacing: HubSpace.s2,
      runSpacing: HubSpace.s3,
      children: [
        for (final c in cards) _playlistCard(c, w),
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

  /// 推荐歌单卡片：真实封面（1:1）+ 标题 + 曲目数/播放量；点开歌单页。
  Widget _playlistCard(PlaylistCard card, double w) {
    final s = widget.services;
    return SizedBox(
      width: w,
      child: GestureDetector(
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PlaylistPage(services: s, card: card),
          ));
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(HubRadius.m),
              child: AspectRatio(
                aspectRatio: 1,
                child: _playlistCover(card.cover),
              ),
            ),
            const SizedBox(height: HubSpace.s2),
            Text(card.title,
                style: TextStyle(
                    fontSize: HubFont.song,
                    fontWeight: FontWeight.w600,
                    color: HubColors.txt),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(card.metaText,
                style: TextStyle(
                    fontSize: HubFont.cap, color: HubColors.txtDim),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _playlistCover(String url) {
    return CoverImage(
      services: widget.services,
      url: url,
      placeholder: _coverPlaceholder(),
    );
  }

  Widget _coverPlaceholder() => Container(
        color: HubColors.bgCard,
        alignment: Alignment.center,
        child: const Icon(Icons.music_note_rounded,
            size: 34, color: HubColors.txtDim),
      );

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
