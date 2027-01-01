/// 播放器 —— 边下边播：播放即触发下载（同一份落盘文件），文件有足够前缀
/// （或已下载完）就开始播。
///
/// 依赖下载引擎的「文件前缀自洽」口径（顺序追加写）：开头 512KB 已落盘即可开播，
/// 且 CDN 下载速度（实测 4.5MB/s）远高于播放消耗（flac ≈1.5MB/s），基本不会追尾。
/// 同一首歌再点一次 = 播放/暂停切换。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'download_manager.dart';
import 'local_audio_server.dart';
import 'playback_state.dart';
import 'song.dart';

/// 开播前要求的前缀字节数（约半秒 flac 都不到，安全余量）。
const int _kStartPrefixBytes = 512 << 10;

/// 播放中进度落盘间隔（切歌/暂停/seek 另外立即存）。
const Duration _kPersistInterval = Duration(seconds: 5);

class HubPlayer extends ChangeNotifier {
  HubPlayer({required this.downloads, PlaybackStore? store})
      : store = store ?? PlaybackStore() {
    // 状态日志（冒烟期用 adb logcat / flutter run 观察）
    // 状态日志（冒烟期用 adb logcat / flutter run 观察）
    _subs.add(_player.playerStateStream.listen((s) {
      debugPrint(
          '[HubPlayer] state=${s.processingState} playing=${s.playing}');
    }));
    _subs.add(_player.positionStream.listen((_) {
      if (current == null || !_player.playing) return;
      if (DateTime.now().difference(_lastPersist) >= _kPersistInterval) {
        _persist();
      }
    }));
    _subs.add(_player.durationStream.listen((d) {
      debugPrint('[HubPlayer] duration=$d');
    }));
    // 播放态变化（焦点丢失/自动暂停等）同步通知 UI，别只靠 play()/toggle 的 notify。
    _subs.add(_player.playingStream.listen((p) {
      notifyListeners();
    }));
    // 一首播完：优先排查「追尾」（播放跑赢下载、撞到已写入末尾），真播完才
    // 自动下一首/停在结尾。
    _subs.add(_player.processingStateStream.listen((st) {
      if (st == ProcessingState.completed && !_chasing) {
        final job = current == null ? null : downloads.jobOf(current!);
        if (job?.state == JobState.downloading) {
          unawaited(_resumeWhenDownloaded());
          return;
        }
        if (stopAfterCurrent) {
          // 定时「播完本曲」：停在结尾，不自动切下一首。
          stopAfterCurrent = false;
          unawaited(_player.pause());
          notifyListeners();
          return;
        }
        if (hasNext) {
          unawaited(next());
          return;
        }
        unawaited(_player.pause());
      }
      notifyListeners();
    }));
  }

  final DownloadManager downloads;

  /// 上次播放状态持久化（当前歌/队列/指针/进度）。
  final PlaybackStore store;

  final AudioPlayer _player = AudioPlayer();

  /// just_audio 各流的订阅：dispose 时必须先取消，否则 _player.dispose() 后
  /// 流里还会再来一个终态事件，对已 dispose 的 ChangeNotifier notify 会炸断言。
  final List<StreamSubscription<dynamic>> _subs = [];

  /// 正在下载的半成品文件走本地 HTTP 渐进流播放：ExoPlayer 对本地文件在打开时
  /// 按当时长度封顶，播到半成品末尾就提前 completed（静音等下载完才续播）。
  final LocalAudioServer _audioServer = LocalAudioServer();

  Song? current;
  String error = '';

  /// 播放队列（= 触发播放的那批搜索结果/收藏列表），供播放页上一首/下一首/队列弹层。
  List<Song> queue = const [];
  int queueIndex = -1;

  /// 音频源是否已载入 just_audio。冷启动恢复的歌只有元数据，
  /// 点播放时走完整取链/开播流程并从 [_resumePos] 续播。
  bool _hasSource = false;

  /// 冷启动恢复的待续播位置（载入音频源后 seek 过去；切歌清空）。
  Duration _resumePos = Duration.zero;

  DateTime _lastPersist = DateTime.fromMillisecondsSinceEpoch(0);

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

  /// 点下播放到真正出声之间的准备期（取直链 + 等文件前缀）。
  bool get preparing => _preparing;

  /// 是否处于"需要给用户看正在忙"的状态（准备 / 追尾 / 播放器缓冲）。
  bool get waiting => error.isEmpty && buffering;

  /// 当前阶段的用户可读文案；空闲或失败时为空串。
  String get loadingLabel {
    if (error.isNotEmpty || current == null) return '';
    if (!waiting) return '';
    if (_chasing) return '缓冲中…';
    if (_preparing) {
      final job = downloads.jobOf(current!);
      // 落盘路径出现前 = 还在取直链/下载任务起步；出现后 = 在等文件前缀。
      if (job == null || job.filePath.isEmpty) return '正在获取音源…';
      return '缓冲中…';
    }
    return '缓冲中…';
  }

  /// 失败态点重试（与 toggle 的区别：无效状态下也能明确触发）。
  Future<void> retry() async {
    final song = current;
    if (song == null) return;
    await play(song);
  }

  /// play() 从点下到 setAudioSource 完成之间的准备期（含等下载前缀）。
  bool _preparing = false;

  /// 追尾等待下载期（completed 是撞到半成品末尾，不是真播完）。
  bool _chasing = false;

  /// 倍速（1.0 = 原速）。
  double speed = 1.0;

  Future<void> setSpeed(double s) async {
    speed = s.clamp(0.5, 3.0).toDouble();
    await _player.setSpeed(speed);
    notifyListeners();
  }

  /// 定时关闭：到点自动暂停。与「播完本曲停」互斥。
  DateTime? sleepAt;
  Duration? sleepDuration; // 弹层里高亮当前选中的时长
  bool stopAfterCurrent = false;
  Timer? _sleepTimer;

  void setSleepAfter(Duration? after) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    stopAfterCurrent = false;
    sleepDuration = after;
    sleepAt = after == null ? null : DateTime.now().add(after);
    if (after != null) {
      _sleepTimer = Timer(after, () {
        _sleepTimer = null;
        sleepAt = null;
        sleepDuration = null;
        unawaited(_player.pause());
        notifyListeners();
      });
    }
    notifyListeners();
  }

  /// 播完当前曲目后暂停，不自动切下一首。
  void setStopAfterCurrent() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepAt = null;
    sleepDuration = null;
    stopAfterCurrent = true;
    notifyListeners();
  }

  /// 取消定时（含「播完本曲」）。
  void clearSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepAt = null;
    sleepDuration = null;
    stopAfterCurrent = false;
    notifyListeners();
  }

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
      _hasSource = true;
      await _player.seek(pos);
      unawaited(_player.play());
    } catch (e) {
      error = '播放失败：${_cleanErr(e)}';
    }
    notifyListeners();
  }

  Stream<Duration> get positionStream => _player.positionStream;
  Stream<bool> get playingStream => _player.playingStream;
  Duration? get duration => _player.duration;

  /// 当前待落盘快照：已载入音频源取实时位置，否则取恢复的续播位置。
  PlaybackState snapshot() => PlaybackState(
        current: current,
        queue: queue,
        queueIndex: queueIndex,
        position: _hasSource ? _player.position : _resumePos,
      );

  void _persist() {
    if (current == null) return;
    _lastPersist = DateTime.now();
    unawaited(store.save(snapshot()));
  }

  /// 冷启动恢复上次播放：只恢复当前歌/队列/指针/位置（不自动出声），
  /// 用户点播放时走完整开播流程并从上次位置续播。
  Future<void> restore() async {
    final st = await store.load();
    // 读盘期间用户已点播（或已恢复过）：不覆盖。
    if (st == null || st.current == null || current != null) return;
    queue = List<Song>.unmodifiable(st.queue);
    queueIndex = st.queueIndex;
    current = st.current;
    error = '';
    _resumePos = st.position;
    _hasSource = false;
    notifyListeners();
  }

  /// 带队列上下文播放：点搜索结果第 index 行时把整批结果登记为队列。
  Future<void> playInQueue(List<Song> songs, int index) async {
    queue = List<Song>.unmodifiable(songs);
    queueIndex = (index >= 0 && index < songs.length) ? index : -1;
    await play(songs[index]);
  }

  /// 随机播放整批：打乱成新队列从第一首开始（队列弹层里仍可看/切）。
  Future<void> playShuffled(List<Song> songs, {Random? random}) async {
    if (songs.isEmpty) return;
    final list = [...songs]..shuffle(random ?? Random());
    await playInQueue(list, 0);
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
    _persist();
  }

  Future<void> play(Song song) async {
    final sameSong =
        current != null && current!.src == song.src && current!.id == song.id;
    // 从别处（如收藏页）点播同一首歌时把队列指针校到该行。
    final qi =
        queue.indexWhere((s) => s.src == song.src && s.id == song.id);
    if (qi >= 0) queueIndex = qi;
    // 失败态再点同一首 = 重试，而不是当播放/暂停切换；
    // 冷启动恢复的歌还没载入音频源，也走完整开播流程（从上次位置续播）。
    final retrying = sameSong && error.isNotEmpty;
    if (sameSong && !retrying && _hasSource) {
      await toggle();
      return;
    }
    // 恢复的歌保留待续播位置；重试已载入过的歌从当前停住处续；切歌从 0 开始。
    final resume = !sameSong
        ? Duration.zero
        : (_hasSource ? _player.position : _resumePos);
    current = song;
    error = '';
    _resumePos = resume;
    _hasSource = false;
    _preparing = true;
    notifyListeners();
    _persist(); // 切歌即落盘（含新队列/指针）

    // 播放即下载（幂等：下载中/已完成则 start 内部直接跳过或复用）
    final job = downloads.jobOf(song);
    if (job == null ||
        job.state == JobState.idle ||
        job.state == JobState.error) {
      unawaited(downloads.start(song));
    }

    // 等前缀就位（半成品文件出现且有 ≥512KB，或整文件下载完）。
    // 期间用户点了别的歌（current 已换人）本轮直接作废，防止旧歌后到覆盖新歌。
    // 续播（冷启动恢复/失败重试）例外：目标位置在文件里可能还没下到，对半成品
    // seek 会卡住播放器，等整首下完再播；超时则退回从头播（前缀已可用）。
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    String? path;
    var resumeAt = resume;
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
          if (j?.state == JobState.done ||
              (resumeAt <= Duration.zero && len >= _kStartPrefixBytes)) {
            path = p;
            break;
          }
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    if (!identical(current, song)) return;
    if (path == null) {
      final j = downloads.jobOf(song);
      final p = j?.filePath ?? '';
      if (resumeAt > Duration.zero &&
          p.isNotEmpty &&
          await File(p).exists() &&
          await File(p).length() >= _kStartPrefixBytes) {
        path = p;
        resumeAt = Duration.zero;
      } else {
        error = '缓冲超时（20s 内前缀没就位）';
        _preparing = false;
        notifyListeners();
        return;
      }
    }

    try {
      // 带媒体信息播（just_audio_background）：锁屏/通知栏有歌名与控制按钮。
      // 封面用搜索行里带的 URL（没有就不带图，避免为通知再打一次接口）。
      // 下载中：走本地 HTTP 渐进流（Content-Length=真实总长，未下到的字节
      // 阻塞等待追加），避免半成品文件播到当前长度被 ExoPlayer 判定播完。
      // 已下载完：直接播本地文件。
      final downloading =
          downloads.jobOf(song)?.state == JobState.downloading;
      AudioSource source;
      if (downloading) {
        final url = await _audioServer.register(
          key: '${song.src}/${song.id}',
          filePath: path,
          total: () {
            final j = downloads.jobOf(song);
            if (j?.total != null && j!.total! > 0) return j.total;
            return song.hasSize ? song.bytes : null;
          },
          done: () {
            final j = downloads.jobOf(song);
            return j == null || j.state != JobState.downloading;
          },
        );
        source = AudioSource.uri(Uri.parse(url), tag: _mediaItem(song));
      } else {
        source = AudioSource.file(path, tag: _mediaItem(song));
      }
      await _player.setAudioSource(source);
      _hasSource = true;
      if (!identical(current, song)) return;
      // 冷启动恢复/失败重试：从上次停住处续播（新歌 resume=0 不 seek）。
      // seek 加超时兜底：万一卡住就从头播，不能把 _preparing 永远挂住。
      if (resumeAt > Duration.zero) {
        try {
          await _player.seek(resumeAt).timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('[HubPlayer] 续播 seek 失败，从头播：$e');
          try {
            await _player
                .seek(Duration.zero)
                .timeout(const Duration(seconds: 2));
          } catch (_) {}
        }
      }
      if (!identical(current, song)) return;
      // just_audio 的 play() Future 直到暂停/播完才完成，不能 await：
      // 否则 _preparing 整个播放期都为 true，UI 一直显示「缓冲中…」转圈。
      unawaited(_player.play());
      _resumePos = Duration.zero;
      _persist();
    } catch (e) {
      _hasSource = false;
      error = '播放失败：${_cleanErr(e)}';
    } finally {
      // 本轮仍属于当前歌才清准备态（已切歌时由新一轮接管）。
      if (identical(current, song)) {
        _preparing = false;
        notifyListeners();
      }
    }
  }

  Future<void> toggle() async {
    // 失败态点播放 = 重试当前曲（下载/取直链），不是空播放器上的假播放。
    if (current != null && error.isNotEmpty) {
      await play(current!);
      return;
    }
    if (current == null) return;
    // 正在准备（取直链/等前缀）时不重复触发开播。
    if (_preparing) return;
    // 冷启动恢复的歌还没载入音频源：走完整开播流程续播。
    if (!_hasSource) {
      await play(current!);
      return;
    }
    // 播完停在结尾后点播放 = 从头再放（completed 状态下裸 play() 是空操作）。
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
      unawaited(_player.play());
      notifyListeners();
      _persist();
      return;
    }
    if (_player.playing) {
      await _player.pause();
    } else {
      unawaited(_player.play());
    }
    notifyListeners();
    _persist();
  }

  /// 播放页进度条拖动 seek。
  Future<void> seekTo(Duration position) async {
    if (_hasSource) {
      await _player.seek(position);
    } else {
      // 恢复态尚未载入音频源：只记位置，开播时 seek 过去。
      _resumePos = position;
    }
    _persist();
  }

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
    _sleepTimer?.cancel();
    _persist();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _audioServer.close();
    _player.dispose();
    super.dispose();
  }
}
