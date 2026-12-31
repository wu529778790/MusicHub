/// 首页内容源 —— 真实推荐歌单 + 热门新歌（网易云匿名公开接口，无需登录）。
///
/// 实测口径（2026-12-31）：
///   · 推荐歌单：GET /api/personalized/playlist?limit=6 返回 id/name/picUrl/
///     playCount/trackCount；歌单详情 /api/v1/playlist/detail 的 tracks 只给前
///     10 首预览，全量要靠 trackIds → /api/v3/song/detail 批量查（每批 50 个）；
///   · 热门新歌：GET /api/personalized/newsong?limit=10（song 字段结构同搜索）；
///   · 可播性统一用 batchSizes（官方 320k 直链有体积=免费可播）+ keepDownloadable
///     过滤（无体积 VIP / 试听片段），不依赖第三方聚合，1 次批量请求亚秒回来。
///   · 接口失败静默降级（对应板块隐藏/空态），不阻断首页其余内容。
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'heuristics.dart';
import 'home_cache.dart';
import 'song.dart';
import 'sources/http_session.dart';
import 'sources/netease_source.dart';

const String _base = 'https://music.163.com';

/// 歌单详情最多检查前 60 首（批量查详情 + 直链体积，避免整单几百首耗时）。
const int kPlaylistPreviewLimit = 60;

const Map<String, String> _headers = {
  'User-Agent': kNeteaseUa,
  'Referer': 'https://music.163.com/',
};

/// 首页歌单卡片（推荐歌单）。
class PlaylistCard {
  const PlaylistCard({
    required this.id,
    required this.title,
    required this.cover,
    this.trackCount = 0,
    this.playCount = 0,
    this.note = '',
  });

  final String id;
  final String title;
  final String cover;
  final int trackCount;
  final int playCount;

  /// 副标题补充（如榜单的"每天更新"）；歌单通常为空。
  final String note;

  String get metaText => [
        if (trackCount > 0) '$trackCount 首',
        if (formatPlayCount(playCount).isNotEmpty)
          '${formatPlayCount(playCount)} 播放',
      ].join(' · ');

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'cover': cover,
        'trackCount': trackCount,
        'playCount': playCount,
        if (note.isNotEmpty) 'note': note,
      };

  static PlaylistCard? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = asStr(raw['id']);
    final title = asStr(raw['title']).trim();
    if (id.isEmpty || title.isEmpty) return null;
    return PlaylistCard(
      id: id,
      title: title,
      cover: asStr(raw['cover']),
      trackCount: asInt(raw['trackCount']),
      playCount: asInt(raw['playCount']),
      note: asStr(raw['note']),
    );
  }
}

/// 播放量中文缩写：101871016 → "1 亿"，41427972 → "4143 万"。
String formatPlayCount(dynamic raw) {
  final n = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0;
  if (n <= 0) return '';
  if (n >= 100000000) {
    final v = n / 100000000;
    final s = v.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
    return '$s 亿';
  }
  if (n >= 10000) return '${(n / 10000).round()} 万';
  return '$n';
}

/// 解析 /api/personalized/playlist 响应（纯函数，单测用）。
List<PlaylistCard> parseRecommendedPlaylists(dynamic root) {
  if (root is! Map) return const [];
  final list = root['result'];
  if (list is! List) return const [];
  final out = <PlaylistCard>[];
  for (final it in list) {
    if (it is! Map) continue;
    final id = asStr(it['id']);
    final name = asStr(it['name']).trim();
    if (id.isEmpty || name.isEmpty) continue;
    out.add(PlaylistCard(
      id: id,
      title: name,
      cover: coverWithSize(asStr(it['picUrl']), 400),
      trackCount: asInt(it['trackCount']),
      playCount: it['playCount'] is num
          ? (it['playCount'] as num).toInt()
          : int.tryParse(asStr(it['playCount'])) ?? 0,
    ));
  }
  return out;
}

/// 解析 /api/toplist 官方榜单列表 → 卡片（id 当歌单 id 用，走同一套详情/过滤链路）。
List<PlaylistCard> parseToplist(dynamic root, {int limit = 12}) {
  if (root is! Map) return const [];
  final list = root['list'];
  if (list is! List) return const [];
  final out = <PlaylistCard>[];
  for (final it in list) {
    if (it is! Map) continue;
    final id = asStr(it['id']);
    final name = asStr(it['name']).trim();
    final cover = asStr(it['coverImgUrl']);
    if (id.isEmpty || name.isEmpty || cover.isEmpty) continue;
    out.add(PlaylistCard(
      id: id,
      title: name,
      cover: coverWithSize(cover, 300),
      trackCount: asInt(it['trackCount']),
      note: asStr(it['updateFrequency']),
    ));
    if (out.length >= limit) break;
  }
  return out;
}

/// 解析 /api/v1/playlist/detail 的 trackIds → 曲目 id 列表（截前 [limit] 首）。
List<String> parsePlaylistTrackIds(dynamic root, {int limit = 0}) {
  if (root is! Map) return const [];
  final pl = root['playlist'] ?? root['result'];
  if (pl is! Map) return const [];
  final tids = pl['trackIds'];
  if (tids is! List) return const [];
  final out = <String>[];
  for (final t in tids) {
    final id = t is Map ? asStr(t['id']) : '';
    if (id.isEmpty) continue;
    out.add(id);
    if (limit > 0 && out.length >= limit) break;
  }
  return out;
}

/// 解析 /api/v3/song/detail 响应 → 按 id 索引的歌曲行（带 500 档封面）。
Map<String, Song> parseSongDetailMap(dynamic root) {
  final out = <String, Song>{};
  if (root is! Map) return out;
  final songs = root['songs'];
  if (songs is! List) return out;
  for (final it in songs) {
    if (it is! Map) continue;
    final m = it.cast<String, dynamic>();
    final s = parseNeteaseSong(m);
    if (s == null) continue;
    var pic = asStr(((m['al'] as Map?)?['picUrl']));
    if (pic.isEmpty) pic = asStr(((m['album'] as Map?)?['picUrl']));
    out[s.id] = Song(
      id: s.id,
      name: s.name,
      artist: s.artist,
      album: s.album,
      duration: s.duration,
      src: s.src,
      cover: coverWithSize(pic, 500),
    );
  }
  return out;
}

/// 解析网易云歌手搜索响应 → 歌手头像 URL（200 档）；无结果返回空串。
String parseSingerAvatar(dynamic root) {
  if (root is! Map) return '';
  final result = root['result'];
  if (result is! Map) return '';
  final artists = result['artists'];
  if (artists is! List || artists.isEmpty) return '';
  final a = artists.first;
  if (a is! Map) return '';
  var pic = asStr(a['picUrl']);
  if (pic.isEmpty) pic = asStr(a['img1v1Url']);
  if (pic.isEmpty) return '';
  return coverWithSize(pic, 200);
}

/// 解析 /api/personalized/newsong 响应 → 歌曲行（封面取 picUrl，带 300 档）。
List<Song> parseNewsongSongs(dynamic root) {
  if (root is! Map) return const [];
  final list = root['result'];
  if (list is! List) return const [];
  final out = <Song>[];
  for (final it in list) {
    if (it is! Map) continue;
    final rawSong = it['song'];
    if (rawSong is! Map) continue;
    final s = parseNeteaseSong(rawSong.cast<String, dynamic>());
    if (s == null) continue;
    var pic = asStr(it['picUrl']);
    if (pic.isEmpty) pic = asStr(((rawSong['album'] as Map?)?['picUrl']));
    if (pic.isEmpty) pic = asStr(((rawSong['al'] as Map?)?['picUrl']));
    out.add(Song(
      id: s.id,
      name: s.name,
      artist: s.artist,
      album: s.album,
      duration: s.duration,
      src: s.src,
      cover: coverWithSize(pic, 300),
    ));
  }
  return out;
}

class HomeFeed extends ChangeNotifier {
  HomeFeed({required this.session, this.cache});

  final HttpSession session;

  /// 上次成功数据的本地缓存（可空：测试/离线场景）。
  final HomeCacheStore? cache;
  bool _cacheRead = false;

  List<PlaylistCard> playlists = const [];
  List<Song> hotSongs = const [];

  /// 官方排行榜（飙升/新歌/原创/热歌…），首页展示前 4，榜单页看全部。
  List<PlaylistCard> charts = const [];
  bool loading = false;
  bool loaded = false;

  // 「查看全部」页的会话缓存（30 条歌单 / 30 首新歌），避免来回进出重复请求。
  List<PlaylistCard>? _morePlaylists;
  List<Song>? _moreHotSongs;

  /// 整页加载失败（首页两块都没拿到且请求失败）时给用户看的提示；正常为空。
  String error = '';

  final Map<String, List<Song>> _playlistCache = {};

  // 歌手头像（首次点名时才查，会话内缓存；最多 4 路并发——串行排队会让
  // 展开 36 位时要等几十秒，无限并发又容易被接口限流。失败不缓存可重试）。
  final Map<String, Future<String>> _avatarCache = {};
  static const int _avatarMaxActive = 4;
  int _avatarActive = 0;
  final List<Completer<void>> _avatarWaiters = [];

  Future<T> _avatarSlot<T>(Future<T> Function() run) async {
    while (_avatarActive >= _avatarMaxActive) {
      final c = Completer<void>();
      _avatarWaiters.add(c);
      await c.future;
    }
    _avatarActive++;
    try {
      return await run();
    } finally {
      _avatarActive--;
      if (_avatarWaiters.isNotEmpty) {
        _avatarWaiters.removeAt(0).complete();
      }
    }
  }

  /// 歌手头像 URL（网易云歌手搜索 type=100 取 picUrl，200 档）。
  /// 取不到返回空串，UI 回退首字头像。
  Future<String> singerAvatar(String name) {
    return _avatarCache.putIfAbsent(name, () {
      return _avatarSlot(() async {
        try {
          final resp = await session.get(
            // /api/search/get/web 很快会回 405「操作频繁」，用老的 /api/search/get 稳。
            '$_base/api/search/get?s=${Uri.encodeQueryComponent(name)}'
            '&type=100&limit=1&offset=0',
            headers: _headers,
            timeout: const Duration(seconds: 8),
          );
          if (resp.ok) {
            final url = parseSingerAvatar(jsonDecode(resp.body));
            if (url.isNotEmpty) return url;
          }
        } catch (e) {
          debugPrint('[HomeFeed] 歌手头像加载失败 $name：$e');
        }
        _avatarCache.remove(name);
        return '';
      });
    });
  }

  /// 首页数据加载（启动时调一次；失败的各板块保持空、界面自然隐藏）。
  Future<void> load({bool force = false}) async {
    if (loading) return;
    if (loaded && !force) return;
    loading = true;
    error = '';
    var useFreshCache = false;
    // 冷启动：先读本地缓存。网易推荐歌单每次请求都随机换一批，所以 24 小时内
    // 直接用缓存不再请求（首页按天固定）；过期/无缓存/用户下拉刷新才重拉。
    if (!_cacheRead && playlists.isEmpty && hotSongs.isEmpty && cache != null) {
      _cacheRead = true;
      final cached = await cache!.load();
      if (cached != null) {
        if (cached.playlists.isNotEmpty) playlists = cached.playlists;
        if (cached.hotSongs.isNotEmpty) hotSongs = cached.hotSongs;
        if (cached.charts.isNotEmpty) charts = cached.charts;
        // 老缓存没有榜单数据（升级前）→ 当作不新鲜，刷新一次补齐。
        if (!force && cached.isFresh() && cached.charts.isNotEmpty) {
          useFreshCache = true;
        }
      }
    }
    notifyListeners();
    if (useFreshCache) {
      loading = false;
      loaded = true;
      notifyListeners();
      return;
    }
    final results =
        await Future.wait([_loadPlaylists(), _loadHotSongs(), _loadCharts()]);
    loading = false;
    loaded = true;
    // 两块都失败且手上一份数据都没有 → 首页失败态（带重试）；有任一块成功
    // 或已有旧数据就正常显示，不让单块抖动把整页变成错误页。
    if (!results.any((ok) => ok) && playlists.isEmpty && hotSongs.isEmpty) {
      error = '网络不太顺，首页推荐没加载出来';
    } else if (results.any((ok) => ok) && cache != null) {
      // 有新数据才覆盖缓存；单块成功也存，保留旧块数据。
      unawaited(cache!.save(playlists, hotSongs, charts: charts));
    }
    notifyListeners();
  }

  Future<bool> _loadPlaylists() async {
    try {
      final resp = await session.get(
          '$_base/api/personalized/playlist?limit=6',
          headers: _headers,
          timeout: const Duration(seconds: 10));
      if (!resp.ok) return false;
      final list = parseRecommendedPlaylists(jsonDecode(resp.body));
      if (list.isEmpty) return false;
      playlists = list;
      return true;
    } catch (e) {
      debugPrint('[HomeFeed] 推荐歌单加载失败：$e');
      return false;
    }
  }

  Future<bool> _loadHotSongs() async {
    try {
      final resp = await session.get(
          '$_base/api/personalized/newsong?limit=6',
          headers: _headers,
          timeout: const Duration(seconds: 10));
      if (!resp.ok) return false;
      final base = parseNewsongSongs(jsonDecode(resp.body));
      if (base.isEmpty) return false;
      final kept = await _playableNewsongs(base);
      if (kept.isEmpty) return false;
      hotSongs = List.unmodifiable(kept);
      return true;
    } catch (e) {
      debugPrint('[HomeFeed] 热门新歌加载失败：$e');
      return false;
    }
  }

  /// 热门新歌批量补体积 + 过滤不可播/试听片段。
  Future<List<Song>> _playableNewsongs(List<Song> base) async {
    final sizes = await batchSizes(session, [for (final s in base) s.id]);
    final rows = <Song>[];
    for (final s in base) {
      final sz = sizes[s.id] ?? 0;
      if (sz <= 0) continue;
      rows.add(Song(
        id: s.id,
        name: s.name,
        artist: s.artist,
        album: s.album,
        duration: s.duration,
        src: s.src,
        cover: s.cover,
        ext: 'mp3',
        bytes: sz,
        sizeText: fmtSize(sz),
      ));
    }
    return keepDownloadable(rows);
  }

  Future<bool> _loadCharts() async {
    try {
      final resp = await session.get('$_base/api/toplist',
          headers: _headers, timeout: const Duration(seconds: 10));
      if (!resp.ok) return false;
      final list = parseToplist(jsonDecode(resp.body), limit: 12);
      if (list.isEmpty) return false;
      charts = List.unmodifiable(list);
      return true;
    } catch (e) {
      debugPrint('[HomeFeed] 排行榜加载失败：$e');
      return false;
    }
  }

  // ---- 「查看全部」页数据（会话缓存；失败返回 null 让页面给重试）----

  Future<List<PlaylistCard>?> morePlaylists(
      {int limit = 30, bool refresh = false}) async {
    if (!refresh && _morePlaylists != null) return _morePlaylists;
    try {
      final resp = await session.get(
          '$_base/api/personalized/playlist?limit=$limit',
          headers: _headers,
          timeout: const Duration(seconds: 10));
      if (!resp.ok) return null;
      final list = parseRecommendedPlaylists(jsonDecode(resp.body));
      if (list.isEmpty) return null;
      _morePlaylists = List.unmodifiable(list);
      return _morePlaylists;
    } catch (e) {
      debugPrint('[HomeFeed] 全部歌单加载失败：$e');
      return null;
    }
  }

  Future<List<Song>?> moreHotSongs({int limit = 30, bool refresh = false}) async {
    if (!refresh && _moreHotSongs != null) return _moreHotSongs;
    try {
      final resp = await session.get(
          '$_base/api/personalized/newsong?limit=$limit',
          headers: _headers,
          timeout: const Duration(seconds: 10));
      if (!resp.ok) return null;
      final base = parseNewsongSongs(jsonDecode(resp.body));
      if (base.isEmpty) return const [];
      final kept = await _playableNewsongs(base);
      _moreHotSongs = List.unmodifiable(kept);
      return _moreHotSongs;
    } catch (e) {
      debugPrint('[HomeFeed] 全部新歌加载失败：$e');
      return null;
    }
  }

  /// 歌单曲目：前 [kPlaylistPreviewLimit] 首过滤出可播放的（内存缓存）。
  Future<List<Song>> playlistSongs(PlaylistCard card,
      {bool refresh = false}) async {
    if (!refresh && _playlistCache.containsKey(card.id)) {
      return _playlistCache[card.id]!;
    }
    List<Song> songs;
    try {
      songs = List.unmodifiable(await _fetchPlaylistSongs(card.id));
    } catch (e) {
      debugPrint('[HomeFeed] 歌单 ${card.id} 曲目加载失败：$e');
      songs = const [];
    }
    if (songs.isNotEmpty || refresh) {
      _playlistCache[card.id] = songs;
    }
    return songs;
  }

  Future<List<Song>> _fetchPlaylistSongs(String id) async {
    final detResp = await session.get(
        '$_base/api/v1/playlist/detail?id=$id',
        headers: _headers,
        timeout: const Duration(seconds: 10));
    if (!detResp.ok) return const [];
    final ids = parsePlaylistTrackIds(jsonDecode(detResp.body),
        limit: kPlaylistPreviewLimit);
    if (ids.isEmpty) return const [];

    // 批量查歌曲详情（每批 50 个，顺序不保证 ⇒ 按 id 归位）。
    final detailById = <String, Song>{};
    for (var i = 0; i < ids.length; i += 50) {
      final batch = ids.sublist(i, i + 50 > ids.length ? ids.length : i + 50);
      final cj = batch.map((x) => '{"id":$x}').join(',');
      final resp = await session.get(
          '$_base/api/v3/song/detail?c=${Uri.encodeComponent('[$cj]')}',
          headers: {'User-Agent': kNeteaseUa, 'Accept': '*/*'},
          timeout: const Duration(seconds: 15));
      if (!resp.ok) continue;
      detailById.addAll(parseSongDetailMap(jsonDecode(resp.body)));
    }
    final sizes = await batchSizes(session, ids);
    final rows = <Song>[];
    for (final tid in ids) {
      final s = detailById[tid];
      if (s == null) continue;
      final sz = sizes[tid] ?? 0;
      if (sz <= 0) continue;
      rows.add(Song(
        id: s.id,
        name: s.name,
        artist: s.artist,
        album: s.album,
        duration: s.duration,
        src: s.src,
        cover: s.cover,
        ext: 'mp3',
        bytes: sz,
        sizeText: fmtSize(sz),
      ));
    }
    return keepDownloadable(rows);
  }
}
