/// 播放器 —— 边下边播：播放即触发下载（同一份落盘文件），文件有足够前缀
/// （或已下载完）就开始播。
///
/// 依赖下载引擎的「文件前缀自洽」口径（顺序追加写）：开头 512KB 已落盘即可开播，
/// 且 CDN 下载速度（实测 4.5MB/s）远高于播放消耗（flac ≈1.5MB/s），基本不会追尾。
/// 同一首歌再点一次 = 播放/暂停切换。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'download_manager.dart';
import 'song.dart';

/// 开播前要求的前缀字节数（约半秒 flac 都不到，安全余量）。
const int _kStartPrefixBytes = 512 << 10;

class HubPlayer extends ChangeNotifier {
  HubPlayer({required this.downloads}) {
    // 状态日志（冒烟期用 adb logcat / flutter run 观察）
    _player.playerStateStream.listen((s) {
      debugPrint(
          '[HubPlayer] state=${s.processingState} playing=${s.playing}');
    });
    _player.durationStream.listen((d) {
      debugPrint('[HubPlayer] duration=$d');
    });
    // 播放态变化（焦点丢失/自动暂停等）同步通知 UI，别只靠 play()/toggle 的 notify。
    _player.playingStream.listen((p) {
      notifyListeners();
    });
    // 一首播完：优先排查「追尾」（播放跑赢下载、撞到已写入末尾），真播完才
    // 自动下一首/停在结尾。
    _player.processingStateStream.listen((st) {
      if (st == ProcessingState.completed && !_chasing) {
        final job = current == null ? null : downloads.jobOf(current!);
        if (job?.state == JobState.downloading) {
          unawaited(_resumeWhenDownloaded());
          return;
        }
        if (hasNext) {
          unawaited(next());
          return;
        }
        unawaited(_player.pause());
      }
      notifyListeners();
    });
  }

  final DownloadManager downloads;
  final AudioPlayer _player = AudioPlayer();

  Song? current;
  String error = '';

  /// 播放队列（= 触发播放的那批搜索结果/收藏列表），供播放页上一首/下一首/队列弹层。
  List<Song> queue = const [];
  int queueIndex = -1;

  bool get hasNext => queueIndex >= 0 && queueIndex + 1 < queue.length;
  bool get hasPrev => queueIndex > 0;

  bool get playing => _player.playing;

  /// 取直链/等前缀/加载音频中（UI 用它把播放键换成转圈，避免像卡死）。
  bool get buffering =>
      _preparing ||
      _chasing ||
      (current != null &&
          error.isEmpty &&
          (_player.processingState == ProcessingState.loading ||
              _player.processingState == ProcessingState.buffering));

  /// play() 从点下到 setAudioSource 完成之间的准备期（含等下载前缀）。
  bool _preparing = false;

  /// 追尾等待下载期（completed 是撞到半成品末尾，不是真播完）。
  bool _chasing = false;

  /// 追尾处理：等下载完成，把文件重新载入并从停住处续播。
  Future<void> _resumeWhenDownloaded() async {
    final song = current;
    if (song == null) return;
    _chasing = true;
    notifyListeners();
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    var job = downloads.jobOf(song);
    while (DateTime.now().isBefore(deadline)) {
      job = downloads.jobOf(song);
      if (job?.state == JobState.done || job?.state == JobState.error) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    _chasing = false;
    // 等待期间用户切了歌：本轮作废（新歌的 play 流程已在跑）。
    if (!identical(current, song)) return;
    if (job?.state != JobState.done) {
      error = job?.state == JobState.error
          ? (job!.error.isEmpty ? '下载中断' : job.error)
          : '下载超时，播放中断（点播放重试）';
      await _player.pause();
      notifyListeners();
      return;
    }
    final pos = _player.position;
    try {
      await _player.setAudioSource(
        AudioSource.file(job!.filePath, tag: _mediaItem(song)),
      );
      await _player.seek(pos);
      await _player.play();
    } catch (e) {
      error = '播放失败：${_cleanErr(e)}';
    }
    notifyListeners();
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<bool> get playingStream => _player.playingStream;
  Duration? get duration => _player.duration;

  /// 带队列上下文播放：点搜索结果第 index 行时把整批结果登记为队列。
  Future<void> playInQueue(List<Song> songs, int index) async {
    queue = List<Song>.unmodifiable(songs);
    queueIndex = (index >= 0 && index < songs.length) ? index : -1;
    await play(songs[index]);
  }

  /// 点队列弹层里的某一行切歌。
  Future<void> playAt(int index) async {
    if (index < 0 || index >= queue.length) return;
    queueIndex = index;
    await play(queue[index]);
  }

  Future<void> next() async {
    if (hasNext) await playAt(queueIndex + 1);
  }

  Future<void> previous() async {
    if (hasPrev) await playAt(queueIndex - 1);
  }

  /// 从队列删一行（删当前行不打断播放）。
  void removeFromQueue(int index) {
    if (index < 0 || index >= queue.length) return;
    final list = [...queue]..removeAt(index);
    if (index < queueIndex) queueIndex -= 1;
    queue = List<Song>.unmodifiable(list);
    notifyListeners();
  }

  Future<void> play(Song song) async {
    final sameSong =
        current != null && current!.src == song.src && current!.id == song.id;
    // 从别处（如收藏页）点播同一首歌时把队列指针校到该行。
    final qi =
        queue.indexWhere((s) => s.src == song.src && s.id == song.id);
    if (qi >= 0) queueIndex = qi;
    // 失败态再点同一首 = 重试，而不是当播放/暂停切换。
    final retrying = sameSong && error.isNotEmpty;
    if (sameSong && !retrying) {
      await toggle();
      return;
    }
    current = song;
    error = '';
    _preparing = true;
    notifyListeners();

    // 播放即下载（幂等：下载中/已完成则 start 内部直接跳过或复用）
    final job = downloads.jobOf(song);
    if (job == null ||
        job.state == JobState.idle ||
        job.state == JobState.error) {
      unawaited(downloads.start(song));
    }

    // 等前缀就位（半成品文件出现且有 ≥512KB，或整文件下载完）。
    // 期间用户点了别的歌（current 已换人）本轮直接作废，防止旧歌后到覆盖新歌。
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    String? path;
    while (DateTime.now().isBefore(deadline)) {
      if (!identical(current, song)) return;
      final j = downloads.jobOf(song);
      if (j?.state == JobState.error) {
        // 保留 current：迷你播放条不闪退，UI 显示失败原因，再点播放=重试。
        error = j!.error.isEmpty ? '拿不到直链' : j.error;
        _preparing = false;
        notifyListeners();
        return;
      }
      final p = j?.filePath;
      if (p != null && p.isNotEmpty) {
        final f = File(p);
        if (await f.exists()) {
          final len = await f.length();
          if (j?.state == JobState.done || len >= _kStartPrefixBytes) {
            path = p;
            break;
          }
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    if (!identical(current, song)) return;
    if (path == null) {
      error = '缓冲超时（20s 内前缀没就位）';
      _preparing = false;
      notifyListeners();
      return;
    }

    try {
      // 带媒体信息播（just_audio_background）：锁屏/通知栏有歌名与控制按钮。
      // 封面用搜索行里带的 URL（没有就不带图，避免为通知再打一次接口）。
      await _player.setAudioSource(
        AudioSource.file(path, tag: _mediaItem(song)),
      );
      if (!identical(current, song)) return;
      await _player.play();
    } catch (e) {
      error = '播放失败：${_cleanErr(e)}';
    }
    _preparing = false;
    notifyListeners();
  }

  Future<void> toggle() async {
    // 失败态点播放 = 重试当前曲（下载/取直链），不是空播放器上的假播放。
    if (current != null && error.isNotEmpty) {
      await play(current!);
      return;
    }
    // 播完停在结尾后点播放 = 从头再放（completed 状态下裸 play() 是空操作）。
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
      await _player.play();
      notifyListeners();
      return;
    }
    _player.playing ? await _player.pause() : await _player.play();
    notifyListeners();
  }

  /// 播放页进度条拖动 seek。
  Future<void> seekTo(Duration position) => _player.seek(position);

  /// 通知栏/锁屏媒体信息。
  MediaItem _mediaItem(Song song) => MediaItem(
        id: '${song.src}/${song.id}',
        title: song.name.isEmpty ? '未知歌曲' : song.name,
        artist: song.artist.isEmpty ? null : song.artist,
        album: song.album.isEmpty ? null : song.album,
        artUri: song.cover.isEmpty ? null : Uri.tryParse(song.cover),
      );

  /// 错误文案清洗：去掉 Exception: 前缀，给用户看人话。
  static String _cleanErr(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    return s.isEmpty ? '未知错误' : s;
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }
}
