/// 搜索页 —— 顶部搜索框 + 源筛选 chips + 按源分组的歌曲列表。
/// 点行 = 带整批可见结果进播放队列并打开播放页。
library;

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';
import '../core/home_feed.dart';
import '../core/result_merge.dart';
import '../core/search_engine.dart';
import '../core/song.dart';
import 'browse_pages.dart';
import 'cover_image.dart';
import 'player_page.dart';
import 'playlist_page.dart';
import 'singers_page.dart';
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

  /// 热门歌手（共 36 位，首页横条展示前 [_singersCollapsed] 位，
  /// 「查看全部」进歌手网格页）。
  static const _allSingers = [
    '周杰伦', '林俊杰', '陈奕迅', '邓紫棋', '毛不易', '张学友', '朴树', '王菲',
    '薛之谦', '李荣浩', '周深', '五月天', '孙燕姿', '蔡依林', '田馥甄', '王力宏',
    '陶喆', '汪苏泷', '张杰', '华晨宇', '许嵩', '郭顶', '告五人', '凤凰传奇',
    '张信哲', '梁静茹', '张韶涵', '王心凌', '林宥嘉', '张碧晨', '李健', '张靓颖',
    '赵雷', '陈粒', '老狼', '许巍',
  ];
  static const _singersCollapsed = 10;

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
      listenable: Listenable.merge([
        engine,
        s.downloads,
        s.hub,
        s.homeFeed,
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

  /// 首页：推荐歌单（横滑大卡）+ 热门排行 + 热门新歌（纵向列表）+ 热门歌手。
  /// 每个板块都有「查看全部」承载页；高度按屏高动态分配，能铺满就不留大片空白。
  Widget _home() {
    final s = widget.services;
    final feed = s.homeFeed;
    final hot = feed.hotSongs;
    final charts = feed.charts;
    final hasSections =
        feed.playlists.isNotEmpty || hot.isNotEmpty || charts.isNotEmpty;
    final loading = feed.loading || !feed.loaded;
    final showSkeleton = loading && !hasSections;
    return RefreshIndicator(
      color: HubColors.txt,
      backgroundColor: HubColors.bgAlt,
      onRefresh: () => feed.load(force: true),
      child: LayoutBuilder(
        builder: (context, c) {
          const padTop = HubSpace.s3;
          const padBottom = HubSpace.s4;
          const headH = 39.0; // 板块标题行（含「查看全部」热区高度）
          const gap = HubSpace.s4;
          const singerH = 84.0;
          const cardTextH = 70.0; // 歌单卡文字区（标题两行 + 曲目/播放量）
          const chartCover = 96.0;
          const chartTextH = 52.0; // 榜单卡文字区
          const hotTileMin = 52.0;
          final w = c.maxWidth;
          final h = c.maxHeight;
          // 歌单卡：宽度按屏宽算（露 3 张多一点，提示可横滑）
          final cover = ((w - HubSpace.s4 * 2 - HubSpace.s2 * 2) / 3.15)
              .clamp(96.0, 150.0)
              .floorToDouble();
          final playlistBody = cover + cardTextH;
          const chartBody = chartCover + chartTextH;
          // 可用高度扣掉固定项后分给「热门新歌」：至少 3 行，放不下就整体滚动
          final usable = h -
              padTop -
              padBottom -
              headH * 4 -
              gap * 3 -
              singerH -
              playlistBody -
              chartBody;
          final layoutHot = (usable / 58).floor().clamp(3, 6).toInt();
          final hotRowH = usable <= 0
              ? hotTileMin
              : (usable / layoutHot).clamp(hotTileMin, 72.0).toDouble();
          final hotCount = hot.isEmpty
              ? 0
              : (hot.length < layoutHot ? hot.length : layoutHot);
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: padTop, bottom: padBottom),
            children: [
              if (showSkeleton)
                _HomeSkeleton(
                  playlistCover: cover,
                  chartCover: chartCover,
                  hotRows: layoutHot,
                  hotRowH: hotRowH,
                )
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
                  _padded(_sectionHead('推荐歌单',
                      trailing: '查看全部 ›',
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  PlaylistsPage(services: s))))),
                  _playlistRow(feed.playlists, cover),
                  const SizedBox(height: gap),
                ],
                if (charts.isNotEmpty) ...[
                  _padded(_sectionHead('热门排行',
                      trailing: '查看全部 ›',
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => ChartsPage(services: s))))),
                  _chartRow(charts.take(4).toList(), chartCover),
                  const SizedBox(height: gap),
                ],
                if (hot.isNotEmpty) ...[
                  _padded(_sectionHead('热门新歌',
                      trailing: '查看全部 ›',
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => NewSongsPage(services: s))))),
                  _hotList(hot, hotCount, hotRowH),
                  const SizedBox(height: gap),
                ],
              ],
              _padded(_sectionHead('热门歌手',
                  trailing: '查看全部 ›',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => SingersPage(
                          services: s, names: _allSingers))))),
              _singerRow(_allSingers.take(_singersCollapsed).toList()),
            ],
          );
        },
      ),
    );
  }

  /// 热门排行：横滑小方卡（封面 + 榜名 + 更新频率），点开榜单曲目页。
  Widget _chartRow(List<PlaylistCard> charts, double cover) {
    final s = widget.services;
    return SizedBox(
      height: cover + 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: charts.length,
        separatorBuilder: (context, _) => const SizedBox(width: HubSpace.s2),
        itemBuilder: (context, i) {
          final c = charts[i];
          final sub = c.note.isNotEmpty
              ? c.note
              : (c.trackCount > 0 ? '${c.trackCount} 首' : '');
          return SizedBox(
            width: cover,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => PlaylistPage(services: s, card: c),
                ));
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(HubRadius.m),
                    child: SizedBox(
                      width: cover,
                      height: cover,
                      child: CoverImage(
                        services: s,
                        url: c.cover,
                        placeholder: _coverPlaceholder(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(c.title,
                      style: TextStyle(
                          fontSize: HubFont.song,
                          fontWeight: FontWeight.w600,
                          color: HubColors.txt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(sub,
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
      padding: EdgeInsets.only(bottom: trailing == null ? HubSpace.s2 : 0),
      child: trailing == null
          ? text
          : SizedBox(
              height: 39,
              child: Row(
                children: [
                  text,
                  const Spacer(),
                  GestureDetector(
                    onTap: onTap,
                    behavior: HitTestBehavior.opaque,
                    // 放大点击热区（原来只有 15dp 高的文字，很难点中）
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 2, 10),
                      child: Text(trailing,
                          style: TextStyle(
                              fontSize: HubFont.cap,
                              color: HubColors.txtDim)),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _playlistRow(List<PlaylistCard> cards, double cover) {
    return SizedBox(
      height: cover + 70,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
        itemCount: cards.length,
        separatorBuilder: (context, _) => const SizedBox(width: HubSpace.s2),
        itemBuilder: (context, i) => _playlistCard(cards[i], cover),
      ),
    );
  }

  /// 热门新歌（纵向紧凑列表）：小封面 + 歌名/歌手 + 播放箭头。
  Widget _hotList(List<Song> hot, int count, double rowH) {
    return Column(
      children: [
        for (var i = 0; i < count && i < hot.length; i++)
          _hotTile(hot, i, rowH),
      ],
    );
  }

  Widget _hotTile(List<Song> hot, int i, double rowH) {
    final s = widget.services;
    final song = hot[i];
    // 行高富余时封面临时放大一点，避免"小图 + 大片空"显得松散。
    final coverSize = (rowH - 18).clamp(44.0, 60.0).toDouble();
    return SizedBox(
      height: rowH,
      child: InkWell(
        onTap: () {
          s.hub.playInQueue(hot, i);
          showPlayer(context, s);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(HubRadius.s),
                child: SizedBox(
                  width: coverSize,
                  height: coverSize,
                  child: FutureBuilder<String>(
                    future: s.covers.urlOf(song),
                    builder: (context, snap) => CoverImage(
                      services: s,
                      url: snap.data ?? '',
                      placeholder:
                          _coverPlaceholder(iconSize: coverSize * 0.45),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: HubSpace.s3),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.name,
                      style: TextStyle(
                          fontSize: HubFont.song,
                          fontWeight: FontWeight.w500,
                          color: HubColors.txt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: HubSpace.s2),
              const Icon(Icons.play_arrow_rounded,
                  size: 20, color: HubColors.txtDim),
            ],
          ),
        ),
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
      behavior: HitTestBehavior.opaque,
      onTap: () => openSingerPage(context, s, name),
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

  /// 推荐歌单卡片：真实封面（1:1）+ 标题（两行）+ 曲目数/播放量；点开歌单页。
  Widget _playlistCard(PlaylistCard card, double cover) {
    final s = widget.services;
    return SizedBox(
      width: cover,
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
                width: cover,
                height: cover,
                child: _playlistCover(card.cover),
              ),
            ),
            const SizedBox(height: 6),
            Text(card.title,
                style: TextStyle(
                    fontSize: HubFont.song,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                    color: HubColors.txt),
                maxLines: 2,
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

  Widget _coverPlaceholder({double iconSize = 34}) => Container(
        color: HubColors.bgCard,
        alignment: Alignment.center,
        child: Icon(Icons.music_note_rounded,
            size: iconSize, color: HubColors.txtDim),
      );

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

/// 首页首屏骨架：与真实板块同构（歌单大卡 + 新歌纵向列表 + 歌手圆），
/// 尺寸由 _home 按可用高度传入，数据到了就地替换、不跳版。
class _HomeSkeleton extends StatefulWidget {
  const _HomeSkeleton({
    required this.playlistCover,
    required this.chartCover,
    required this.hotRows,
    required this.hotRowH,
  });

  final double playlistCover;
  final double chartCover;
  final int hotRows;
  final double hotRowH;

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
    final cover = widget.playlistCover;
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 0.9).animate(
        CurvedAnimation(parent: _c, curve: Curves.easeInOut),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _head(),
          SizedBox(
            height: cover + 70,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
              itemCount: 3,
              separatorBuilder: (_, _) => const SizedBox(width: HubSpace.s2),
              itemBuilder: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _box(cover, cover, 12),
                  const SizedBox(height: 8),
                  _box(cover * 0.86, 11, 5),
                  const SizedBox(height: 6),
                  _box(cover * 0.55, 11, 5),
                  const SizedBox(height: 8),
                  _box(cover * 0.5, 9, 4),
                ],
              ),
            ),
          ),
          const SizedBox(height: HubSpace.s4),
          _head(),
          SizedBox(
            height: widget.chartCover + 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: HubSpace.s2),
              itemBuilder: (_, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _box(widget.chartCover, widget.chartCover, 12),
                  const SizedBox(height: 8),
                  _box(widget.chartCover * 0.7, 11, 5),
                  const SizedBox(height: 6),
                  _box(widget.chartCover * 0.45, 9, 4),
                ],
              ),
            ),
          ),
          const SizedBox(height: HubSpace.s4),
          _head(),
          for (var i = 0; i < widget.hotRows; i++)
            SizedBox(
              height: widget.hotRowH,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: HubSpace.s4),
                child: Row(
                  children: [
                    _box(44, 44, 8),
                    const SizedBox(width: HubSpace.s3),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _box(150, 11, 5),
                          const SizedBox(height: 7),
                          _box(90, 9, 4),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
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

  Widget _box(double w, double h, double r) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: HubColors.bgHover,
          borderRadius: BorderRadius.circular(r),
        ),
      );
}
