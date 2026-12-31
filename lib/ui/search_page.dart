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

  /// 热门歌手（共 36 位，首屏横向条默认展示前 [_singersCollapsed] 位；
  /// 点「查看全部」展开为 6×6 网格正好铺满）。
  static const _allSingers = [
    '周杰伦', '林俊杰', '陈奕迅', '邓紫棋', '毛不易', '张学友', '朴树', '王菲',
    '薛之谦', '李荣浩', '周深', '五月天', '孙燕姿', '蔡依林', '田馥甄', '王力宏',
    '陶喆', '汪苏泷', '张杰', '华晨宇', '许嵩', '郭顶', '告五人', '凤凰传奇',
    '张信哲', '梁静茹', '张韶涵', '王心凌', '林宥嘉', '张碧晨', '李健', '张靓颖',
    '赵雷', '陈粒', '老狼', '许巍',
  ];
  static const _singersCollapsed = 10;
  bool _singersExpanded = false;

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
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.services.engine;
    final s = widget.services;
    return ListenableBuilder(
      listenable:
          Listenable.merge([engine, s.downloads, s.hub, s.homeFeed]),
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

  /// 首页：推荐歌单 + 热门新歌 + 热门歌手。
  /// 三个板块都做成紧凑的横向条，保证第一屏能同时看到。
  Widget _home() {
    final s = widget.services;
    final feed = s.homeFeed;
    final hot = feed.hotSongs;
    return ListView(
      padding: const EdgeInsets.only(top: HubSpace.s3, bottom: HubSpace.s4),
      children: [
        if (feed.playlists.isNotEmpty) ...[
          _padded(_sectionHead('推荐歌单')),
          _playlistRow(feed.playlists),
          const SizedBox(height: HubSpace.s4),
        ],
        if (hot.isNotEmpty) ...[
          _padded(_sectionHead('热门新歌')),
          _hotRow(hot),
          const SizedBox(height: HubSpace.s4),
        ],
        _padded(_sectionHead(
          '热门歌手',
          trailing: _singersExpanded ? null : '查看全部 ›',
          onTap: _singersExpanded
              ? null
              : () => setState(() => _singersExpanded = true),
        )),
        if (_singersExpanded)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
            child: LayoutBuilder(
              builder: (context, c) {
                // 6 列 × 6 行（36 位）：列宽按可用宽度均分，正好铺满横向，
                // 不留半行/右侧空隙。
                const cols = 6;
                const gap = HubSpace.s2;
                final itemW =
                    (c.maxWidth - gap * (cols - 1)) / cols - 0.01;
                final size = itemW < 52 ? itemW : 52.0;
                return Wrap(
                  spacing: gap,
                  runSpacing: HubSpace.s2,
                  children: [
                    for (final name in _allSingers)
                      _singerAvatar(name, width: itemW, size: size),
                  ],
                );
              },
            ),
          )
        else
          _singerRow(_allSingers.take(_singersCollapsed).toList()),
      ],
    );
  }

  Widget _padded(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        child: child,
      );

  Widget _sectionHead(String title, {String? trailing, VoidCallback? onTap}) {
    final text = Text(title,
        style: TextStyle(
            fontSize: HubFont.title,
            fontWeight: FontWeight.w700,
            color: HubColors.txt));
    return Padding(
      padding: const EdgeInsets.only(bottom: HubSpace.s2),
      child: trailing == null
          ? text
          : Row(
              children: [
                text,
                const Spacer(),
                GestureDetector(
                  onTap: onTap,
                  behavior: HitTestBehavior.opaque,
                  child: Text(trailing,
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim)),
                ),
              ],
            ),
    );
  }

  Widget _playlistRow(List<PlaylistCard> cards) {
    return SizedBox(
      height: 166,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: cards.length,
        separatorBuilder: (context, _) => const SizedBox(width: HubSpace.s2),
        itemBuilder: (context, i) => _playlistCard(cards[i]),
      ),
    );
  }

  Widget _hotRow(List<Song> hot) {
    final s = widget.services;
    return SizedBox(
      height: 156,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: hot.length,
        separatorBuilder: (context, _) => const SizedBox(width: HubSpace.s2),
        itemBuilder: (context, i) {
          final song = hot[i];
          return SizedBox(
            width: 104,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                s.hub.playInQueue(hot, i);
                showPlayer(context, s);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(HubRadius.m),
                    child: SizedBox(
                      width: 104,
                      height: 104,
                      child: FutureBuilder<String>(
                        future: s.covers.urlOf(song),
                        builder: (context, snap) => CoverImage(
                          services: s,
                          url: snap.data ?? '',
                          placeholder: _coverPlaceholder(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(song.name,
                      style: TextStyle(
                          fontSize: HubFont.body + 0.5,
                          fontWeight: FontWeight.w500,
                          color: HubColors.txt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 1),
                  Text(song.artist,
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _singerRow(List<String> names) {
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: names.length,
        separatorBuilder: (context, _) => const SizedBox(width: HubSpace.s3),
        itemBuilder: (context, i) => _singerAvatar(names[i]),
      ),
    );
  }

  /// 歌手入口：真实头像圆 + 名字（头像取不到时回退首字圆）。
  Widget _singerAvatar(String name, {double width = 60, double size = 56}) {
    final s = widget.services;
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
    return GestureDetector(
      onTap: () => _searchKw(name),
      child: SizedBox(
        width: width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FutureBuilder<String>(
              future: s.homeFeed.singerAvatar(name),
              builder: (context, snap) {
                final url = snap.data ?? '';
                return ClipOval(
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: CoverImage(
                      services: s,
                      url: url,
                      placeholder: fallback(),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Text(
              name,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: HubFont.cap, color: HubColors.txtDim),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  /// 推荐歌单卡片：真实封面（1:1）+ 标题 + 曲目数/播放量；点开歌单页。
  Widget _playlistCard(PlaylistCard card) {
    final s = widget.services;
    return SizedBox(
      width: 112,
      child: GestureDetector(
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => PlaylistPage(services: s, card: card),
          ));
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(HubRadius.m),
              child: SizedBox(
                width: 112,
                height: 112,
                child: _playlistCover(card.cover),
              ),
            ),
            const SizedBox(height: 6),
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
