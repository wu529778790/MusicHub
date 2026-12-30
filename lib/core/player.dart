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
  }

  final DownloadManager downloads;
  final AudioPlayer _player = AudioPlayer();

  Song? current;
  String error = '';

  bool get playing => _player.playing;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<bool> get playingStream => _player.playingStream;
  Duration? get duration => _player.duration;

  Future<void> play(Song song) async {
    error = '';
    final sameSong =
        current != null && current!.src == song.src && current!.id == song.id;
    if (sameSong) {
      _player.playing ? await _player.pause() : await _player.play();
      notifyListeners();
      return;
    }
    current = song;
    notifyListeners();

    // 播放即下载（幂等：下载中/已完成则 start 内部直接跳过或复用）
    final job = downloads.jobOf(song);
    if (job == null ||
        job.state == JobState.idle ||
        job.state == JobState.error) {
      unawaited(downloads.start(song));
    }

    // 等前缀就位（半成品文件出现且有 ≥512KB，或整文件下载完）
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    String? path;
    while (DateTime.now().isBefore(deadline)) {
      final j = downloads.jobOf(song);
      if (j?.state == JobState.error) {
        error = j!.error.isEmpty ? '拿不到直链' : j.error;
        current = null;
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
    if (path == null) {
      error = '缓冲超时（20s 内前缀没就位）';
      current = null;
      notifyListeners();
      return;
    }

    try {
      await _player.setFilePath(path);
      await _player.play();
    } catch (e) {
      error = '播放失败：$e';
    }
    notifyListeners();
  }

  Future<void> toggle() async {
    _player.playing ? await _player.pause() : await _player.play();
    notifyListeners();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }
}
