/// 搜索页 —— 顶部搜索框 + 源筛选 chips + 按源分组的歌曲列表。
/// 点行 = 带整批可见结果进播放队列并打开播放页。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import '../core/home_feed.dart';
import '../core/result_merge.dart';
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

  /// AppShell 调：回首页（清掉搜索框旧词，避免回到首页后新搜索把旧词拼在一起）。
  void backHome() {
    if (_controller.text.isNotEmpty) _controller.clear();
    FocusManager.instance.primaryFocus?.unfocus();
    if (!mounted) return;
    setState(() => _showHome = true);
  }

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

  void _search({bool record = true}) {
    final kw = _controller.text.trim();
    if (kw.isEmpty) return;
    // 收起键盘：搜完直接看结果，不让软键盘盖住半屏列表。
    FocusManager.instance.primaryFocus?.unfocus();
    _showHome = false;
    if (record) widget.services.searchHistory.add(kw);
    // 引擎 query 自带 runId 作废旧轮，上一轮还在探测时点新词 = 直接切过去，
    // 不做 searching 防重入守卫（那会把探测期的点击静默吞掉）。
    widget.services.engine.query(kw);
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.services.engine;
    final s = widget.services;
    return ListenableBuilder(
      listenable: Listenable.merge([
        engine,
        s.downloads,
        s.hub,
        s.homeFeed,
        s.searchHistory,
        s.recentPlayed,
      ]),
      builder: (context, _) {
        final atHome = engine.keyword.isEmpty || _showHome;
        // 逐行就绪：按就绪先后展示（engine.allReady 就是发射顺序），同名同歌手
        // 只留一条、无损/更大体积的版本原地替换。还在搜/探测的行不占顶部位置
        // （慢源骨架在顶部一挂 20 秒，还会让结果整体下移、点了没反应），
        // 统一收进列表底部：至多 3 行骨架 + 「仍在搜索其他音源…」提示。
        final items = <Song>[];
        final indexByKey = <String, int>{};
        var rawCount = 0;
        var pendingRows = 0;
        if (!atHome) {
          for (final b in engine.blocks) {
            rawCount += b.rawCount;
            if (b.phase == 'error') continue;
            pendingRows += b.phase == 'searching' ? 2 : b.pending;
          }
          for (final r in engine.allReady) {
            final k = searchRowKey(r);
            final i = indexByKey[k];
            if (i == null) {
              indexByKey[k] = items.length;
              items.add(r);
            } else if (isBetterSearchRow(r, items[i])) {
              items[i] = r;
            }
          }
        }
        final songs = items;
        final outcome = classifySearchOutcome(engine.blocks,
            searching: engine.searching, hasResults: songs.isNotEmpty);
        final failedNames = [
          for (final b in engine.blocks)
            if (b.phase == 'error') b.source.name,
        ];
        final skeletonCount = pendingRows > 3 ? 3 : pendingRows;
        final showSearchingFooter =
            !atHome && engine.searching && songs.isNotEmpty;
        final listCount =
            songs.length + skeletonCount + (showSearchingFooter ? 1 : 0);

        return PopScope(
          // 结果页按系统返回键回首页，而不是直接退出 app。
          canPop: atHome,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) backHome();
          },
          child: Column(
            children: [
              _searchBar(),
              // 搜索进行中的细进度条（不遮挡内容，结果照常往下滚）。
              if (!atHome && engine.searching)
                const LinearProgressIndicator(
                  minHeight: 2,
                  color: HubColors.txt,
                  backgroundColor: HubColors.bgAlt,
                ),
              // 还没有任何结果时明确告诉用户在搜什么，不让空骨架像卡死。
              if (!atHome && engine.searching && songs.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: HubColors.txtDim),
                      ),
                      const SizedBox(width: 8),
                      Text('正在搜索 ${engine.blocks.length} 个音源…',
                          style: TextStyle(
                              fontSize: HubFont.cap, color: HubColors.txtDim)),
                    ],
                  ),
                ),
              // 部分源挂了：不静默吞掉，明确说是谁没响应并给重试。
              if (!atHome &&
                  !engine.searching &&
                  !engine.offline &&
                  failedNames.isNotEmpty)
                _sourceFailStrip(failedNames, songs.isNotEmpty),
              Expanded(
                child: atHome
                    ? _home()
                    : (listCount == 0 && !engine.searching)
                        ? _resultEmpty(
                            outcome, failedNames, rawCount, engine.offline)
                        : ListView.builder(
                            itemCount: listCount,
                            itemBuilder: (context, i) {
                              if (i < songs.length) {
                                final row = songs[i];
                                return SongTile(
                                  services: s,
                                  song: row,
                                  job: s.downloads.jobOf(row),
                                  isCurrent: _isCurrent(s, row),
                                  onPlay: () => _play(songs, row),
                                  onDownload: () => _download(s, row),
                                );
                              }
                              if (showSearchingFooter &&
                                  i == songs.length) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 10),
                                  child: Center(
                                    child: Text('仍在搜索其他音源…',
                                        style: TextStyle(
                                            fontSize: HubFont.cap,
                                            color: HubColors.txtDim)),
                                  ),
                                );
                              }
                              return const SkeletonRow();
                            },
                          ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _retry() {
    final kw = widget.services.engine.keyword.trim();
    if (kw.isNotEmpty) widget.services.engine.query(kw);
  }

  Widget _sourceFailStrip(List<String> failedNames, bool hasResults) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 2, 8, 2),
      color: HubColors.bgAlt,
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded,
              size: 14, color: HubColors.txtDim),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '${failedNames.join('、')} 没响应'
              '${hasResults ? '，已显示其他音源的结果' : ''}',
              style: const TextStyle(
                  fontSize: HubFont.cap, color: HubColors.txtDim),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: _retry,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(44, 32),
            ),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  Widget _resultEmpty(SearchOutcome outcome, List<String> failedNames,
      int rawCount, bool offline) {
    final kw = widget.services.engine.keyword;
    final String title;
    final String desc;
    final IconData icon;
    if (offline) {
      icon = Icons.wifi_off_rounded;
      title = '网络好像断了';
      desc = '检查一下 Wi-Fi 或移动数据，恢复后点重试';
    } else {
      switch (outcome) {
        case SearchOutcome.allFailed:
          icon = Icons.cloud_off_rounded;
          title = '音源都连不上';
          desc = '网络可能断了，或者几个音源同时超时。检查网络后再试一次';
        case SearchOutcome.partialFailure:
          icon = Icons.wifi_tethering_error_rounded;
          title = '部分音源没响应，没找到「$kw」';
          desc = rawCount > 0
              ? '${failedNames.join('、')} 超时或出错；其他音源找到 $rawCount 首但都不可播放'
              : '${failedNames.join('、')} 超时或出错，其他音源没搜到这首歌';
        case SearchOutcome.loading:
        case SearchOutcome.results:
        case SearchOutcome.empty:
          icon = Icons.search_off_rounded;
          if (rawCount > 0) {
            title = '找到 $rawCount 首，但没有可播放的版本';
            desc = '付费/会员与试听片段已自动过滤，换个歌名、加歌手名或试试其他版本';
          } else {
            title = '没有找到「$kw」';
            desc = '换个歌名或歌手再试试，可能只是歌名写法不一样';
          }
      }
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: HubColors.txtDim),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: HubFont.song, color: HubColors.txt)),
            const SizedBox(height: 8),
            Text(desc,
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: HubFont.cap, color: HubColors.txtDim)),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _retry,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('重试'),
            ),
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
    final hasSections = feed.playlists.isNotEmpty || hot.isNotEmpty;
    final loading = feed.loading || !feed.loaded;
    final showSkeleton = loading && !hasSections;
    return RefreshIndicator(
      color: HubColors.txt,
      backgroundColor: HubColors.bgAlt,
      onRefresh: () => feed.load(force: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: HubSpace.s3, bottom: HubSpace.s4),
        children: [
          if (s.searchHistory.terms.isNotEmpty) ...[
            _padded(_sectionHead('最近搜索',
                trailing: '清空',
                onTap: () => s.searchHistory.clear())),
            _historyRow(s.searchHistory.terms),
            const SizedBox(height: HubSpace.s3),
          ],
          if (s.recentPlayed.songs.isNotEmpty) ...[
            _padded(_sectionHead('最近播放')),
            _recentRow(s.recentPlayed.songs),
            const SizedBox(height: HubSpace.s3),
          ],
          if (showSkeleton)
            const _HomeSkeleton()
          else ...[
            if (feed.error.isNotEmpty)
              _homeError(feed.error)
            else if (!hasSections)
              _padded(Padding(
                padding: const EdgeInsets.only(bottom: HubSpace.s4),
                child: Text('推荐内容暂时没拉到，下拉刷新试试',
                    style: TextStyle(
                        fontSize: HubFont.cap, color: HubColors.txtDim)),
              )),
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
      ),
    );
  }

  Widget _homeError(String msg) {
    final feed = widget.services.homeFeed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          HubSpace.s4, HubSpace.s2, HubSpace.s4, HubSpace.s4),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        decoration: BoxDecoration(
          color: HubColors.bgCard,
          borderRadius: BorderRadius.circular(HubRadius.m),
        ),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_rounded,
                size: 18, color: HubColors.txtDim),
            const SizedBox(width: 10),
            Expanded(
              child: Text(msg,
                  style: TextStyle(
                      fontSize: HubFont.body, color: HubColors.txt)),
            ),
            TextButton(
              onPressed:
                  feed.loading ? null : () => feed.load(force: true),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  /// 最近搜索：横向 chip 条，点一下直接搜（记一次历史并置顶）。
  Widget _historyRow(List<String> terms) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: terms.length,
        separatorBuilder: (_, _) => const SizedBox(width: HubSpace.s2),
        itemBuilder: (context, i) {
          final t = terms[i];
          return GestureDetector(
            onTap: () => _searchTerm(t),
            onLongPress: () => widget.services.searchHistory.remove(t),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: HubColors.bgInput,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(t,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: HubFont.body, color: HubColors.txtHeader)),
            ),
          );
        },
      ),
    );
  }

  /// 最近播放：横向 chip 条，点一首 = 以整个最近列表为队列从该首播起。
  Widget _recentRow(List<Song> songs) {
    final s = widget.services;
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: songs.length,
        separatorBuilder: (_, _) => const SizedBox(width: HubSpace.s2),
        itemBuilder: (context, i) {
          final song = songs[i];
          final label = song.artist.isEmpty
              ? song.name
              : '${song.name} - ${song.artist}';
          return GestureDetector(
            onTap: () {
              s.hub.playInQueue(songs, i);
              showPlayer(context, s);
            },
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: HubColors.bgInput,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.music_note_rounded,
                      size: 14, color: HubColors.txtDim),
                  const SizedBox(width: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: HubFont.body,
                            color: HubColors.txtHeader)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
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

  /// 点热门歌手等固定入口：搜索但不记进「最近搜索」（避免把推荐词堆成历史）。
  void _searchKw(String kw) {
    _controller.text = kw;
    _search(record: false);
  }

  /// 点历史词/最近播放：记一次搜索（挪到最前）。
  void _searchTerm(String kw) {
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

/// 首页首屏骨架：与真实板块同构（标题条 + 横向卡片 + 歌手圆），整体一套脉冲，
/// 数据到了就地替换，不出现"先空白再突然弹出"的跳版。
class _HomeSkeleton extends StatefulWidget {
  const _HomeSkeleton();

  @override
  State<_HomeSkeleton> createState() => _HomeSkeletonState();
}

class _HomeSkeletonState extends State<_HomeSkeleton>
    with SingleTickerProviderStateMixin {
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head(),
          _cardRow(112, 3),
          const SizedBox(height: HubSpace.s4),
          _head(),
          _cardRow(104, 4),
          const SizedBox(height: HubSpace.s4),
          _head(width: 72),
          const SizedBox(height: HubSpace.s2),
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
              itemCount: 6,
              separatorBuilder: (_, _) => const SizedBox(width: HubSpace.s3),
              itemBuilder: (_, _) => Column(
                children: [
                  _box(56, 56, 28),
                  const SizedBox(height: 8),
                  _box(40, 9, 4),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _head({double width = 64}) => Padding(
        padding: const EdgeInsets.fromLTRB(
            HubSpace.s4, 0, HubSpace.s4, HubSpace.s2),
        child: _box(width, 14, 5),
      );

  Widget _cardRow(double size, int count) => SizedBox(
        height: size + 48,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: HubSpace.s2),
          itemBuilder: (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _box(size, size, 12),
              const SizedBox(height: 8),
              _box(size * 0.82, 11, 5),
              const SizedBox(height: 6),
              _box(size * 0.5, 9, 4),
            ],
          ),
        ),
      );

  Widget _box(double w, double h, double r) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: HubColors.bgHover,
          borderRadius: BorderRadius.circular(r),
        ),
      );
}
