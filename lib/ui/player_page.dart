/// 播放页 —— 大封面 + 滚动歌词 + 可拖动 seek + 上/下首 + 收藏/下载 + 队列弹层。
/// 从屏幕底部滑入（覆盖式路由）。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../core/app_services.dart';
import '../core/download_manager.dart';
import '../core/lyrics.dart';
import '../core/play_error.dart';
import '../core/player.dart';
import '../core/song.dart';
import '../core/sources/registry.dart';
import 'cover_image.dart';
import 'theme.dart';

/// 任意页面调这个打开播放页（底部滑入）。
void showPlayer(BuildContext context, AppServices services) {
  Navigator.of(context).push(PageRouteBuilder(
    opaque: false,
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => PlayerPage(services: services),
    transitionsBuilder: (_, anim, _, child) => SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 1),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
      child: child,
    ),
  ));
}

class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.services});

  final AppServices services;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  // ---- 歌词状态 ----
  String _lyricKey = '';
  List<LyricLine> _lyricLines = const [];
  bool _lyricLoading = false;

  /// 当前行号用 ValueNotifier（播放进度每帧都来，setState 会撞上 build 期）。
  final _curLine = ValueNotifier<int>(-1);
  final _lyricCtl = ScrollController();
  static const _lineH = 36.0;
  int _lastScrollCur = -1;

  /// 歌词自动跟随开关：用户手动拖动时暂停跟随，停手 4 秒后恢复。
  bool _lyricFollow = true;
  Timer? _lyricFollowTimer;

  // ---- seek 拖动状态 ----
  bool _dragging = false;
  double _dragValue = 0;

  /// 刚松手的 seek 目标（占显示位直到 positionStream 追上，避免跳回旧位置）。
  double? _pendingSeek;

  // ---- 下滑收起播放页 / 左右滑切歌 ----
  double _dismissOffset = 0;
  bool _dismissDragging = false;
  double _swipeDx = 0;
  bool _swipeDragging = false;

  void _onDismissDragStart(DragStartDetails _) {
    setState(() => _dismissDragging = true);
  }

  void _onDismissDragUpdate(DragUpdateDetails d) {
    final next = (_dismissOffset + d.delta.dy).clamp(0.0, 2000.0);
    if (next != _dismissOffset) setState(() => _dismissOffset = next);
  }

  void _onDismissDragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (_dismissOffset > 110 || v > 700) {
      _dismissDragging = false;
      // 路由自带的底部滑出反放动画会接着当前位置往下走。
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _dismissDragging = false;
      _dismissOffset = 0;
    });
  }

  void _onDismissDragCancel() {
    setState(() {
      _dismissDragging = false;
      _dismissOffset = 0;
    });
  }

  void _onSwipeStart(DragStartDetails _) {
    // 竖向收起与横向切歌共用封面/标题区：谁先启动由手势竞争决定。
    _swipeDragging = true;
  }

  void _onSwipeUpdate(DragUpdateDetails d) {
    final next = (_swipeDx + d.delta.dx).clamp(-90.0, 90.0);
    if (next != _swipeDx) setState(() => _swipeDx = next);
  }

  void _onSwipeEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final hub = widget.services.hub;
    final triggered = _swipeDx < -55 || v < -450
        ? (hub.hasNext ? 1 : 0)
        : (_swipeDx > 55 || v > 450)
            ? (hub.hasPrev ? -1 : 0)
            : 0;
    setState(() {
      _swipeDragging = false;
      _swipeDx = 0;
    });
    if (triggered == 1) hub.next();
    if (triggered == -1) hub.previous();
  }

  void _onSwipeCancel() {
    setState(() {
      _swipeDragging = false;
      _swipeDx = 0;
    });
  }

  @override
  void dispose() {
    _lyricCtl.dispose();
    _curLine.dispose();
    _lyricFollowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.services;
    return Scaffold(
      backgroundColor: HubColors.bg,
      body: AnimatedContainer(
        duration: (_dismissDragging || _swipeDragging)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(_swipeDx, _dismissOffset, 0),
        child: SafeArea(
          child: ListenableBuilder(
            // hub：歌/播放态；favorites：爱心实心态；downloads：下载进度层。
            listenable: Listenable.merge([s.hub, s.favorites, s.downloads]),
            builder: (context, _) {
              final hub = s.hub;
              final song = hub.current;
              if (song != null && _songKey(song) != _lyricKey) {
                _lyricKey = _songKey(song);
                _lyricLines = const [];
                _lyricLoading = true;
                _curLine.value = -1;
                _lastScrollCur = -1;
                _loadLyric(song);
              }
              return Column(
                children: [
                  // 封面/标题区支持下滑收起（歌词区要纵向滚动，不抢手势）。
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragStart: _onDismissDragStart,
                    onVerticalDragUpdate: _onDismissDragUpdate,
                    onVerticalDragEnd: _onDismissDragEnd,
                    onVerticalDragCancel: _onDismissDragCancel,
                    onHorizontalDragStart: _onSwipeStart,
                    onHorizontalDragUpdate: _onSwipeUpdate,
                    onHorizontalDragEnd: _onSwipeEnd,
                    onHorizontalDragCancel: _onSwipeCancel,
                    child: Column(
                      children: [
                        _head(),
                        _art(song),
                        _meta(song),
                      ],
                    ),
                  ),
                  Expanded(child: _lyrics()),
                  _seek(hub),
                  _controls(hub, song),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  // ---------- 顶部 ----------
  Widget _head() {
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: HubSpace.s2, vertical: 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: '收起',
            icon: const Icon(Icons.keyboard_arrow_down_rounded,
                color: HubColors.txt),
          ),
        ],
      ),
    );
  }

  // ---------- 封面 ----------
  Widget _art(Song? song) {
    return Center(
      child: FutureBuilder<String>(
        future: song == null
            ? Future.value('')
            : widget.services.covers.urlOf(song),
        builder: (context, snap) {
          final url = snap.data ?? '';
          final hasImg = song != null && url.isNotEmpty;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            width: 300,
            height: 300,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(HubRadius.l),
              color: HubColors.bgAlt,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(HubRadius.l),
              child: hasImg
                  ? CoverImage(
                      services: widget.services,
                      url: url,
                      placeholder: _artPlaceholder())
                  : _artPlaceholder(),
            ),
          );
        },
      ),
    );
  }

  Widget _artPlaceholder() => Container(
        color: HubColors.bgAlt,
        alignment: Alignment.center,
        child: const Icon(Icons.music_note_rounded,
            size: 90, color: HubColors.txtDim),
      );

  // ---------- 标题 ----------
  Widget _meta(Song? song) {
    final hub = widget.services.hub;
    final failed = hub.error.isNotEmpty;
    final loading = hub.loadingLabel;
    final meta = [
      if (song != null && song.artist.isNotEmpty) song.artist,
      if (loading.isNotEmpty)
        loading
      else if (song != null && song.ext.isNotEmpty)
        song.ext.toUpperCase(),
      if (hub.speed != 1.0) _speedText(hub.speed),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        children: [
          Text(
            song?.name.isEmpty ?? true ? '尚未播放' : song!.name,
            style: TextStyle(
                fontSize: HubFont.player,
                fontWeight: FontWeight.w700,
                color: HubColors.txt),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 5),
          Text(
            song == null ? '点搜索结果里的任意一行开始' : meta,
            style: TextStyle(
                fontSize: HubFont.body, color: HubColors.txtDim),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          if (failed) ...[
            const SizedBox(height: 10),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 28),
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(
                color: HubColors.bgCard,
                borderRadius: BorderRadius.circular(HubRadius.s),
                border: Border.all(
                    color: HubColors.danger.withValues(alpha: 0.45)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 16, color: HubColors.danger),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      friendlyPlayError(hub.error),
                      style: const TextStyle(
                          fontSize: HubFont.cap,
                          color: HubColors.danger),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  TextButton(
                    onPressed: () => hub.retry(),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(44, 30),
                    ),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------- 歌词 ----------
  Widget _lyrics() {
    final lines = _lyricLines;
    if (lines.isEmpty) {
      if (_lyricLoading) return const _LyricSkeleton();
      return Center(
        child: Text('暂无歌词',
            style:
                TextStyle(fontSize: HubFont.body, color: HubColors.txtDim)),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportH = constraints.maxHeight;
        // 上下各留半屏留白 ⇒ 任意一行（包括最后一行）都能滚到视口正中。
        final vPad = ((viewportH - _lineH) / 2).clamp(0.0, viewportH);
        return ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            stops: [0, 0.14, 0.86, 1],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: ValueListenableBuilder<int>(
            valueListenable: _curLine,
            builder: (context, cur, _) {
              if (cur >= 0 && cur != _lastScrollCur) {
                _lastScrollCur = cur;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  // 用户手动拖动查看期间不抢滚动，停手 4 秒后恢复跟随。
                  if (!_lyricFollow) return;
                  _scrollToLine(cur);
                });
              }
              return NotificationListener<UserScrollNotification>(
                onNotification: (n) {
                  if (n.direction != ScrollDirection.idle) {
                    _lyricFollow = false;
                    _lyricFollowTimer?.cancel();
                    _lyricFollowTimer = Timer(const Duration(seconds: 4), () {
                      _lyricFollow = true;
                      // 恢复跟随时立刻把当前行滚回正中。
                      final curNow = _curLine.value;
                      if (curNow >= 0 && mounted) _scrollToLine(curNow);
                    });
                  }
                  return false;
                },
                child: ListView.builder(
                  controller: _lyricCtl,
                  padding: EdgeInsets.symmetric(vertical: vPad),
                  itemExtent: _lineH,
                  itemCount: lines.length,
                  itemBuilder: (context, i) {
                    final active = i == cur;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // 点歌词 = 跳到这一句（想重听/跳前奏的常用操作）。
                      onTap: () {
                        _lyricFollow = true;
                        _lyricFollowTimer?.cancel();
                        widget.services.hub.seekTo(lines[i].t);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          style: TextStyle(
                            fontSize:
                                active ? HubFont.song + 4 : HubFont.song,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w400,
                            color: active ? HubColors.txt : HubColors.txtDim,
                          ),
                          child: Text(
                            lines[i].text,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        );
      },
    );
  }

  /// 把第 index 行滚到视口正中（留白对称 ⇒ 目标偏移恰为 index * 行高）。
  void _scrollToLine(int index, {bool animate = true}) {
    if (!_lyricCtl.hasClients) return;
    final pos = _lyricCtl.position;
    final maxExtent = pos.maxScrollExtent > 0 ? pos.maxScrollExtent : 0.0;
    final target = (index * _lineH).clamp(0.0, maxExtent).toDouble();
    if ((pos.pixels - target).abs() < 1) return;
    if (animate && mounted) {
      _lyricCtl.animateTo(target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic);
    } else {
      _lyricCtl.jumpTo(target);
    }
  }

  Future<void> _loadLyric(Song song) async {
    final s = widget.services;
    try {
      final src = sourceById(song.src);
      final text = src == null
          ? ''
          : await src
              .lyric(s.session, song, 'both')
              .timeout(const Duration(seconds: 10));
      if (!mounted || _lyricKey != _songKey(song)) return;
      final parsed = parseLrc(text);
      setState(() {
        _lyricLoading = false;
        _lyricLines = parsed;
      });
      if (parsed.isNotEmpty) {
        // 歌词到位后先把首行/当前行滚到正中（不然会贴在顶部或底部）。
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _lyricLines.isEmpty) return;
          final cur = _curLine.value < 0 ? 0 : _curLine.value;
          _scrollToLine(cur, animate: false);
        });
      }
    } catch (_) {
      if (mounted && _lyricKey == _songKey(song)) {
        setState(() {
          _lyricLoading = false;
          _lyricLines = const [];
        });
      }
    }
  }

  // ---------- 进度 ----------
  Widget _seek(HubPlayer hub) {
    final s = widget.services;
    return StreamBuilder<Duration>(
      stream: hub.positionStream,
      builder: (context, snap) {
        final pos = _dragging ? null : (snap.data ?? Duration.zero);
        final dur = hub.duration ?? Duration.zero;
        var v = (dur.inMilliseconds <= 0)
            ? 0.0
            : ((pos?.inMilliseconds ?? _dragValue * dur.inMilliseconds) /
                    dur.inMilliseconds)
                .clamp(0.0, 1.0);
        // seek 已发起但播放位置还没追上：显示目标位置而不是旧位置。
        if (!_dragging && _pendingSeek != null && dur.inMilliseconds > 0) {
          final target =
              (_pendingSeek! * dur.inMilliseconds).round();
          if (pos!.inMilliseconds >= target - 800) {
            _pendingSeek = null;
          } else {
            v = _pendingSeek!.clamp(0.0, 1.0);
          }
        }
        // 三层进度条第二层：已下载进度（下载完 = 全程，下载中按字节比例）。
        final job =
            hub.current == null ? null : s.downloads.jobOf(hub.current!);
        var downloaded = 0.0;
        if (job != null) {
          if (job.state == JobState.done) {
            downloaded = 1.0;
          } else if (job.total != null && job.total! > 0) {
            downloaded = (job.received / job.total!).clamp(0.0, 1.0);
          } else if (job.received > 0 && hub.current!.hasSize) {
            downloaded =
                (job.received / hub.current!.bytes).clamp(0.0, 1.0);
          }
        }
        if (downloaded < v) downloaded = v;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: [
              SizedBox(
                height: 42,
                child: LayoutBuilder(
                  builder: (context, c) {
                    final w = c.maxWidth;
                    final canSeek = dur.inMilliseconds > 0;
                    const cy = 21.0; // 轨道中心线
                    void startDrag(double dx) {
                      if (!canSeek) return;
                      setState(() {
                        _dragging = true;
                        _dragValue = (dx / w).clamp(0.0, 1.0);
                      });
                    }

                    void commit() {
                      if (!canSeek) return;
                      final x = _dragValue;
                      hub.seekTo(Duration(
                          milliseconds: (x * dur.inMilliseconds).round()));
                      setState(() {
                        _dragging = false;
                        _pendingSeek = x;
                      });
                      // 兜底清理：位置流异常追不上时 3 秒后交还显示权。
                      Future.delayed(const Duration(seconds: 3), () {
                        if (mounted && _pendingSeek == x) {
                          setState(() => _pendingSeek = null);
                        }
                      });
                    }
                    final thumbX = v * w;
                    BoxDecoration track(Color color) => BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(2),
                        );
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => startDrag(d.localPosition.dx),
                      onTapUp: (_) => commit(),
                      onHorizontalDragStart: (d) =>
                          startDrag(d.localPosition.dx),
                      onHorizontalDragUpdate: (d) {
                        if (!canSeek) return;
                        setState(() {
                          _dragging = true;
                          _dragValue =
                              (d.localPosition.dx / w).clamp(0.0, 1.0);
                        });
                      },
                      onHorizontalDragEnd: (_) => commit(),
                      child: SizedBox(
                        width: double.infinity,
                        height: 42,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // 最底层：未下载段（暗）
                            Positioned(
                              left: 0,
                              right: 0,
                              top: cy - 2,
                              child: Container(
                                  height: 4,
                                  decoration:
                                      track(HubColors.barTrack)),
                            ),
                            // 第二层：已下载未播放段（略亮）
                            Positioned(
                              left: 0,
                              top: cy - 2,
                              child: Container(
                                width: w * downloaded,
                                height: 4,
                                decoration:
                                    track(HubColors.barBuffered),
                              ),
                            ),
                            // 最上层：已播放段（最亮）
                            Positioned(
                              left: 0,
                              top: cy - 2,
                              child: Container(
                                width: w * v,
                                height: 4,
                                decoration: track(HubColors.barFill),
                              ),
                            ),
                            // 缓冲转圈画在小点上（大播放键不再套外圈）
                            if (hub.buffering)
                              Positioned(
                                left: thumbX - 8,
                                top: cy - 8,
                                child: const IgnorePointer(
                                  child: SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: HubColors.txt,
                                    ),
                                  ),
                                ),
                              )
                            else
                              Positioned(
                                left: thumbX - 6,
                                top: cy - 6,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: const BoxDecoration(
                                      color: HubColors.txt,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_fmt(dur * v),
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim)),
                  Text(hub.duration == null ? '--:--' : _fmt(hub.duration!),
                      style: TextStyle(
                          fontSize: HubFont.cap, color: HubColors.txtDim)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------- 主控件 ----------
  Widget _controls(HubPlayer hub, Song? song) {
    final s = widget.services;
    final fav = song != null && s.favorites.isFav(song);
    return Padding(
      padding:
          const EdgeInsets.symmetric(horizontal: 34, vertical: HubSpace.s3),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                onPressed: song == null ? null : () => s.favorites.toggle(song),
                tooltip: fav ? '取消收藏' : '收藏',
                icon: Icon(
                  fav
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: fav ? HubColors.txt : HubColors.txtDim,
                ),
              ),
              Row(children: [
                IconButton(
                  onPressed: hub.hasPrev ? hub.previous : null,
                  tooltip: '上一首',
                  icon: Icon(Icons.skip_previous_rounded,
                      color: hub.hasPrev ? HubColors.txt : HubColors.txtDim,
                      size: 36),
                ),
                const SizedBox(width: HubSpace.s4),
                _PlayButton(hub: hub),
                const SizedBox(width: HubSpace.s4),
                IconButton(
                  onPressed: hub.hasNext ? hub.next : null,
                  tooltip: '下一首',
                  icon: Icon(Icons.skip_next_rounded,
                      color: hub.hasNext ? HubColors.txt : HubColors.txtDim,
                      size: 36),
                ),
              ]),
              IconButton(
                onPressed: song == null ? null : () => _showQueue(),
                tooltip: '播放队列',
                icon: const Icon(Icons.queue_music_rounded,
                    color: HubColors.txt),
              ),
            ],
          ),
          const SizedBox(height: HubSpace.s2),
          // 歌词高亮跟随播放进度
          StreamBuilder<Duration>(
            stream: hub.positionStream,
            builder: (context, snap) {
              _updateCurLine(snap.data ?? Duration.zero);
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
    );
  }

  /// 播放进度 → 歌词当前行。只在帧后更新 ValueNotifier，不在 build 期 setState。
  void _updateCurLine(Duration pos) {
    var idx = -1;
    for (var i = 0; i < _lyricLines.length; i++) {
      if (_lyricLines[i].t <= pos) idx = i;
    }
    if (idx != _curLine.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _curLine.value = idx;
      });
    }
  }

  static String _speedText(double s) {
    final t = s.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return '${t}x';
  }

  // ---------- 队列弹层 ----------
  void _showQueue() {
    final s = widget.services;
    showModalBottomSheet(
      context: context,
      backgroundColor: HubColors.bgAlt,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(HubRadius.l)),
      ),
      isScrollControlled: true,
      builder: (context) {
        return ListenableBuilder(
          listenable: s.hub,
          builder: (context, _) {
            final hub = s.hub;
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.55,
                child: Column(
                  children: [
                    const SizedBox(height: HubSpace.s3),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: HubColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                          20, HubSpace.s3, 20, HubSpace.s2),
                      child: Row(
                        children: [
                          Text('当前队列',
                              style: TextStyle(
                                  fontSize: HubFont.title,
                                  fontWeight: FontWeight.w700,
                                  color: HubColors.txt)),
                          Text('  ${hub.queue.length} 首',
                              style: TextStyle(
                                  fontSize: HubFont.cap,
                                  color: HubColors.txtDim)),
                          const Spacer(),
                          if (hub.queue.isEmpty)
                            Text('点搜索结果即可填充队列',
                                style: TextStyle(
                                    fontSize: HubFont.cap,
                                    color: HubColors.txtDim)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: hub.queue.length,
                        itemBuilder: (context, i) {
                          final song = hub.queue[i];
                          final cur = i == hub.queueIndex;
                          return InkWell(
                            onTap: () {
                              hub.playAt(i);
                              Navigator.of(context).pop();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 9),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 18,
                                    child: Align(
                                      alignment: Alignment.center,
                                      child: cur
                                          ? const Icon(
                                              Icons.graphic_eq_rounded,
                                              size: 14,
                                              color: HubColors.txt)
                                          : Text(
                                              '${i + 1}',
                                              style: TextStyle(
                                                  fontSize: HubFont.cap,
                                                  color: HubColors.txtDim),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(width: HubSpace.s3),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text([
                                          song.name,
                                          if (song.artist.isNotEmpty)
                                            song.artist,
                                        ].where((e) => e.isNotEmpty).join(' - '),
                                            style: TextStyle(
                                                fontSize: HubFont.song,
                                                fontWeight: cur
                                                    ? FontWeight.w700
                                                    : FontWeight.w400,
                                                color: HubColors.txt),
                                            maxLines: 1,
                                            overflow:
                                                TextOverflow.ellipsis),
                                        if (song.ext.isNotEmpty)
                                          Text(
                                              [
                                                song.ext.toUpperCase(),
                                                song.sizeText.trim(),
                                              ]
                                                  .where((e) => e.isNotEmpty)
                                                  .join(' · '),
                                              style: TextStyle(
                                                  fontSize: HubFont.cap,
                                                  color:
                                                      HubColors.txtDim)),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: () => hub.removeFromQueue(i),
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '移出队列',
                                    icon: const Icon(Icons.close_rounded,
                                        size: 18, color: HubColors.txtDim),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  static String _songKey(Song s) => '${s.src}/${s.id}';

  static String _fmt(Duration d) {
    final m = d.inMinutes;
    final sec = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.hub});

  final HubPlayer hub;

  @override
  Widget build(BuildContext context) {
    // 准备/缓冲中把大按钮换成转圈（点下去立刻有反馈），播放中才显示暂停。
    final waiting = hub.waiting && !hub.playing;
    return GestureDetector(
      onTap: hub.current == null ? null : hub.toggle,
      child: SizedBox(
        width: 78,
        height: 78,
        child: Center(
          child: Container(
            width: 68,
            height: 68,
            decoration: const BoxDecoration(
              color: HubColors.txt,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: waiting
                ? const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.8,
                      color: HubColors.onAccent,
                    ),
                  )
                : Icon(
                    hub.playing
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: HubColors.onAccent,
                    size: 34,
                  ),
          ),
        ),
      ),
    );
  }
}

/// 歌词加载占位：几行脉冲灰条，避免切歌瞬间闪「暂无歌词」。
class _LyricSkeleton extends StatefulWidget {
  const _LyricSkeleton();

  @override
  State<_LyricSkeleton> createState() => _LyricSkeletonState();
}

class _LyricSkeletonState extends State<_LyricSkeleton>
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
    const widths = [0.52, 0.68, 0.44, 0.6, 0.36];
    return Center(
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.3, end: 0.85).animate(
          CurvedAnimation(parent: _c, curve: Curves.easeInOut),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final w in widths)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: FractionallySizedBox(
                  widthFactor: w,
                  child: Container(
                    height: 12,
                    decoration: BoxDecoration(
                      color: HubColors.bgHover,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------- 歌词解析 ----------
class LyricLine {
  const LyricLine(this.t, this.text);
  final Duration t;
  final String text;
}

final RegExp _timeTag = RegExp(r'\[(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?\]');

List<LyricLine> parseLrc(String raw) {
  final out = <LyricLine>[];
  for (final line in raw.split(RegExp(r'\r\n|\r|\n'))) {
    final tags = _timeTag.allMatches(line).toList();
    if (tags.isEmpty) continue;
    final text = line.replaceAll(_timeTag, '').trim();
    if (text.isEmpty) continue;
    if (isLyricCreditLine(text)) continue;
    for (final m in tags) {
      final frac = (m.group(3) ?? '0').padRight(3, '0');
      out.add(LyricLine(
        Duration(
          minutes: int.parse(m.group(1)!),
          seconds: int.parse(m.group(2)!),
          milliseconds: int.parse(frac),
        ),
        text,
      ));
    }
  }
  out.sort((a, b) => a.t.compareTo(b.t));
  return out;
}
