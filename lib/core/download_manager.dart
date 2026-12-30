/// 下载管理器 —— UI 与下载引擎之间的状态层：一首歌一个 DownloadJob，
/// 行内进度（received/total）、再点取消（CancelToken）、完成态记落盘路径。
///
/// 直链优先用搜索已带回的 song.url；没有才按 src 找源现取 direct()。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'downloader.dart';
import 'naming.dart';
import 'song.dart';
import 'sources/http_session.dart';
import 'sources/registry.dart';

enum JobState { idle, downloading, done, error }

class DownloadJob {
  final Song song;
  JobState state = JobState.idle;
  int received = 0;
  int? total;
  String error = '';
  String filePath = '';
  CancelToken? _token;

  DownloadJob(this.song);

  double? get fraction =>
      (total == null || total! <= 0) ? null : received / total!;
}

class DownloadManager extends ChangeNotifier {
  DownloadManager({required this.session}) : _downloader = Downloader();

  final HttpSession session;
  final Downloader _downloader;

  /// 下载输出目录；null = 启动时由 [_ensureOutDir] 决定（系统下载目录，
  /// 拿不到回落应用文档目录）。
  String? outDir;

  final Map<String, DownloadJob> _jobs = {};

  static String keyOf(Song song) => '${song.src}/${song.id}';

  DownloadJob? jobOf(Song song) => _jobs[keyOf(song)];

  /// 全部任务（下载管理页展示用；插入序 = 会话内首次触达序）。
  List<DownloadJob> get allJobs => _jobs.values.toList(growable: false);
  int get activeCount =>
      _jobs.values.where((j) => j.state == JobState.downloading).length;

  bool isDownloading(Song song) =>
      jobOf(song)?.state == JobState.downloading;

  Future<void> start(Song song) async {
    final job = _jobs.putIfAbsent(keyOf(song), () => DownloadJob(song));
    if (job.state == JobState.downloading) return;
    job
      ..state = JobState.downloading
      ..error = ''
      ..received = 0
      ..total = song.hasSize ? song.bytes : null;
    notifyListeners();
    try {
      var url = song.url;
      if (url.isEmpty) {
        final src = sourceById(song.src);
        if (src == null) {
          throw Exception('未知音源：${song.src}');
        }
        url = await src.direct(session, song.id);
      }
      if (!httpUrlOk(url)) {
        throw Exception('拿不到直链（付费或已失效）');
      }
      final dir = outDir ?? await _ensureOutDir();
      final ext = song.ext.isEmpty ? extFromUrl(url) : song.ext;
      final base = songBaseName(song);
      final path = '$dir${Platform.pathSeparator}$base.$ext';
      // 先登记落盘路径再开下：播放器靠它找到「边下边播」的半成品文件。
      job.filePath = path;
      final token = CancelToken();
      job._token = token;
      final file = await _downloader.download(
        url,
        path,
        cancel: token,
        onProgress: (p) {
          job
            ..received = p.received
            ..total = p.total ?? job.total;
          notifyListeners();
        },
      );
      job
        ..state = JobState.done
        ..filePath = file.path
        .._token = null;
    } catch (e) {
      job
        ..state = JobState.error
        .._token = null
        ..error = e is DownloadCancelled ? '已取消' : _errMsg(e);
    }
    notifyListeners();
  }

  void cancel(Song song) => _jobs[keyOf(song)]?._token?.cancel();

  String? _dirCache;

  Future<String> _ensureOutDir() async {
    if (_dirCache != null) return _dirCache!;
    final docs = await getApplicationDocumentsDirectory();
    var dir = await getDownloadsDirectory();
    dir ??= Directory('${docs.path}${Platform.pathSeparator}MusicHub');
    final d = Directory(dir.path);
    if (!await d.exists()) await d.create(recursive: true);
    return _dirCache = d.path;
  }

  static String _errMsg(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    return s.isEmpty ? '未知错误' : s;
  }
}
