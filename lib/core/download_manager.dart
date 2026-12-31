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

  /// 引擎实例（更新器复用同一份分片下载引擎）。
  Downloader get downloader => _downloader;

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
    // 已完成的任务不重复下载（误点不整首重下）；要重下走失败态或重启会话。
    if (job.state == JobState.done) return;
    job
      ..state = JobState.downloading
      ..error = ''
      ..received = 0
      ..total = song.hasSize ? song.bytes : null;
    notifyListeners();
    try {
      // 已下载去重：同 song+src 的落盘文件已存在且字节数与标称一致 → 直接复用。
      // 重启后 job 表清空不再整首重下；已下载的歌点播放也秒开。只信「大小完全
      // 一致」的文件，中断的半成品（大小不符）照常重下。
      if (song.hasSize && song.ext.isNotEmpty) {
        final dir = outDir ?? await _ensureOutDir();
        final path =
            '$dir${Platform.pathSeparator}${songBaseName(song)}.${song.ext}';
        final f = File(path);
        if (await f.exists() && await f.length() == song.bytes) {
          job
            ..state = JobState.done
            ..filePath = path
            ..received = song.bytes
            ..total = song.bytes
            ..error = '';
          notifyListeners();
          return;
        }
      }
      // 行内 URL 是搜索/探测时抓的，各源直链都有时效；挂久了会过期。
      // 第一段用行内 URL，失败（非取消）自动换新鲜直链重试一次，免去手动重搜。
      var url = song.url;
      var fromRow = url.isNotEmpty;
      for (var attempt = 0;; attempt++) {
        if (url.isEmpty) {
          url = await _directOf(song);
          if (!httpUrlOk(url)) {
            throw Exception('拿不到直链（付费或已失效）');
          }
        }
        try {
          await _downloadTo(job, song, url);
          break;
        } catch (e) {
          if (attempt == 0 && fromRow && e is! DownloadCancelled) {
            // 换直链重试：旧半成品来自失效链接，续传会拼出脏数据，删掉重来。
            fromRow = false;
            url = '';
            job
              ..received = 0
              ..total = song.hasSize ? song.bytes : null;
            final partial = File(job.filePath);
            if (job.filePath.isNotEmpty && await partial.exists()) {
              await partial.delete();
            }
            continue;
          }
          rethrow;
        }
      }
      job
        ..state = JobState.done
        .._token = null;
    } catch (e) {
      job
        ..state = JobState.error
        .._token = null
        ..error = e is DownloadCancelled ? '已取消' : _errMsg(e);
    }
    notifyListeners();
  }

  /// 测试注入：绕过注册表现取直链（离线假源场景）。
  Future<String> Function(Song song)? directResolver;

  Future<String> _directOf(Song song) async {
    if (directResolver != null) return directResolver!(song);
    final src = sourceById(song.src);
    if (src == null) {
      throw Exception('未知音源：${song.src}');
    }
    return src.direct(session, song.id);
  }

  Future<void> _downloadTo(DownloadJob job, Song song, String url) async {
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
    job.filePath = file.path;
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
