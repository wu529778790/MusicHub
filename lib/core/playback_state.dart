/// 上次播放状态 —— 当前歌 / 队列 / 队列指针 / 进度，本地 JSON 持久化
/// （应用文档目录 musichub_playback.json）。
///
/// 冷启动恢复用：进程被系统杀掉后重新打开，迷你条仍接着上次那首歌与队列；
/// 不自动出声，点播放从上次位置续播。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';
import 'song.dart';

class PlaybackState {
  const PlaybackState({
    required this.current,
    this.queue = const [],
    this.queueIndex = -1,
    this.position = Duration.zero,
  });

  final Song? current;
  final List<Song> queue;

  /// current 在 queue 里的下标；不在队列里为 -1。
  final int queueIndex;
  final Duration position;

  Map<String, dynamic> toJson() => {
        'version': 1,
        'current': current?.toJson(),
        'queue': [for (final s in queue) s.toJson()],
        'queueIndex': queueIndex,
        'positionMs': position.inMilliseconds,
      };

  /// 解析持久化 JSON；缺当前歌或数据损坏返回 null（当没有可恢复状态）。
  static PlaybackState? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final rawCurrent = raw['current'];
    if (rawCurrent is! Map) return null;
    final current = Song.fromJson(rawCurrent.cast<String, dynamic>());
    if (current.id.isEmpty) return null;
    final queue = <Song>[];
    final rawQueue = raw['queue'];
    if (rawQueue is List) {
      for (final e in rawQueue) {
        if (e is! Map) continue;
        final s = Song.fromJson(e.cast<String, dynamic>());
        if (s.id.isNotEmpty) queue.add(s);
      }
    }
    // 指针越界或指到别的歌 → 回退到队列里匹配 current 的行（没有则 -1）。
    var index = _int(raw['queueIndex'], -1);
    if (index < 0 || index >= queue.length || !_same(queue[index], current)) {
      index = queue.indexWhere((s) => _same(s, current));
    }
    var posMs = _int(raw['positionMs'], 0);
    if (posMs < 0) posMs = 0;
    return PlaybackState(
      current: current,
      queue: List<Song>.unmodifiable(queue),
      queueIndex: index,
      position: Duration(milliseconds: posMs),
    );
  }

  static bool _same(Song a, Song b) => a.src == b.src && a.id == b.id;

  static int _int(dynamic v, int fallback) =>
      v is int ? v : int.tryParse('$v') ?? fallback;
}

/// 落盘层：读写 musichub_playback.json（读失败按无上次播放继续，不阻断启动）。
class PlaybackStore {
  PlaybackStore({Future<Directory> Function()? dir})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dir;
  Future<void> _writeChain = Future.value();

  Future<File> _file() async {
    final docs = await _dir();
    return File(
        '${docs.path}${Platform.pathSeparator}musichub_playback.json');
  }

  Future<PlaybackState?> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      return PlaybackState.fromJson(jsonDecode(await f.readAsString()));
    } catch (e) {
      debugPrint('[PlaybackStore] 读取失败（按无上次播放继续）：$e');
      return null;
    }
  }

  Future<void> save(PlaybackState state) {
    // 串行写：播放中每几秒存一次，避免并发写同一文件互相截断。
    _writeChain = _writeChain.then((_) async {
      try {
        final f = await _file();
        await atomicWriteString(f, jsonEncode(state.toJson()));
      } catch (e) {
        debugPrint('[PlaybackStore] 保存失败：$e');
      }
    });
    return _writeChain;
  }
}
