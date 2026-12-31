/// 分片下载引擎 —— 旧版 dl_engine.leno 的 Dart 移植（骨架）。
///
/// 沿袭的关键口径（踩坑沉淀，别删）：
///   · 1MB 分片：太小 ⇒ 请求过多；太大 ⇒ 进度条一跳一大格；
///   · 断点续传：起始偏移 = 本地已有字节数，顺序**追加写**；
///     「文件前缀自洽」正是边下边播能成立的前提；
///   · Range 起点校验：服务端/中间缓存无视 Range 从 0 开始回时，直接追加会拼出
///     「重复前缀」（前半段能读、后半段全乱）⇒ 206 的 Content-Range 起点必须等于
///     我们的 offset，200 且 offset>0 一律视为异常；
///   · 单个分片最大重试 3 次（网络抖动/偶发 5xx）。
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// 1MB 分片。
const int kChunkSize = 1 << 20;

/// 单个分片请求的最大重试次数。
const int kMaxRetries = 3;

class DownloadCancelled implements Exception {
  final String path;
  DownloadCancelled(this.path);
  @override
  String toString() => '下载已取消：$path';
}

class DownloadProgress {
  final int received;
  final int? total;
  const DownloadProgress(this.received, this.total);
  double? get fraction =>
      (total == null || total! <= 0) ? null : received / total!;
}

class CancelToken {
  bool _cancelled = false;
  void cancel() => _cancelled = true;
  bool get isCancelled => _cancelled;
}

class Downloader {
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);

  /// 入口：http 明文直链先升 https 重下（Android 默认拦明文请求；三大 CDN
  /// 均支持 https，2026-12-31 实测酷我/酷狗/网易同链双协议都 206），失败回退
  /// 原链接（配 manifest usesCleartextTraffic 兜底 http-only 的源）。
  /// 断点续传文件同名同内容，半成品追加无缝衔接。
  Future<File> download(
    String url,
    String savePath, {
    void Function(DownloadProgress)? onProgress,
    CancelToken? cancel,
  }) async {
    if (url.startsWith('http://') && !_isIpOrLocal(url)) {
      try {
        return await _downloadImpl(
            url.replaceFirst('http://', 'https://'), savePath,
            onProgress: onProgress, cancel: cancel);
      } catch (e) {
        if (cancel?.isCancelled ?? false) rethrow;
      }
    }
    return _downloadImpl(url, savePath,
        onProgress: onProgress, cancel: cancel);
  }

  /// IP 直连/本地测试地址不升级（假 CDN 测试服务全在 127.0.0.1 上）。
  static bool _isIpOrLocal(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ||
        host == 'localhost' ||
        RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);
  }

  Future<File> _downloadImpl(
    String url,
    String savePath, {
    void Function(DownloadProgress)? onProgress,
    CancelToken? cancel,
  }) async {
    final file = File(savePath);
    await file.parent.create(recursive: true);
    int offset = await file.exists() ? await file.length() : 0;
    int? total;
    final sink = file.openWrite(mode: FileMode.append);
    try {
      while (true) {
        if (cancel?.isCancelled ?? false) {
          throw DownloadCancelled(savePath);
        }
        final (chunkBytes, chunkTotal) = await _fetchChunk(url, offset, kChunkSize);
        if (chunkTotal != null) total = chunkTotal;
        if (chunkBytes.isEmpty) break; // 416：本地已是完整文件（续传完成）
        await sink.addStream(Stream.value(chunkBytes));
        offset += chunkBytes.length;
        onProgress?.call(DownloadProgress(offset, total));
        if (total != null && offset >= total) break;
        if (chunkBytes.length < kChunkSize) break; // 不足一片 = 服务端已到末尾
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    return file;
  }

  /// 取一片：返回 (字节, 服务端告知的文件总长)。带重试；
  /// 206 时校验 Content-Range 起点；200 且 offset>0 视为异常。
  Future<(List<int>, int?)> _fetchChunk(
    String url,
    int offset,
    int length,
  ) async {
    Object? lastError;
    for (var attempt = 1; attempt <= kMaxRetries; attempt++) {
      try {
        final req = await _http.getUrl(Uri.parse(url));
        req.headers.set('Range', 'bytes=$offset-${offset + length - 1}');
        req.headers.set('User-Agent', 'MusicHub');
        final res = await req.close().timeout(const Duration(seconds: 30));
        final (body, t) = await _collect(res);
        final status = res.statusCode;
        if (status == HttpStatus.requestedRangeNotSatisfiable) {
          // 416 = 起点已在文件末尾（本地已是完整文件）⇒ 视为完成。
          return (const <int>[], t);
        }
        if (status == HttpStatus.partialContent) {
          final start = _rangeStart(res.headers.value('content-range') ?? '');
          if (start >= 0 && start != offset) {
            throw StateError(
                'Range 起点不符：期望 $offset，服务端回 $start（疑似无视 Range）');
          }
          return (body, t);
        }
        if (status == HttpStatus.ok) {
          // 200 = 服务端不支持 Range：offset>0 时追加会拼出重复前缀，必须拒绝。
          if (offset > 0) {
            throw StateError('服务端不支持断点续传（HTTP 200 覆盖整文件）');
          }
          return (body, t);
        }
        throw HttpException('HTTP $status');
      } catch (e) {
        lastError = e;
        await Future<void>.delayed(Duration(milliseconds: 200 * attempt));
      }
    }
    throw lastError ?? StateError('分片下载失败');
  }

  Future<(List<int>, int?)> _collect(HttpClientResponse res) async {
    int? total;
    final cr = res.headers.value('content-range');
    if (cr != null) {
      final slash = cr.lastIndexOf('/');
      if (slash >= 0) {
        final t = int.tryParse(cr.substring(slash + 1));
        if (t != null && t > 0) total = t;
      }
    } else {
      final cl = res.headers.value('content-length');
      final t = cl == null ? null : int.tryParse(cl);
      if (t != null && t > 0) total = t;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
    }
    return (builder.takeBytes(), total);
  }

  /// "bytes 1048576-2097151/26012257" 的起始偏移；解析不出返回 -1。
  static int _rangeStart(String contentRange) {
    if (contentRange.isEmpty) return -1;
    var s = contentRange.trim().toLowerCase();
    if (s.startsWith('bytes ')) s = s.substring(6).trim();
    final dash = s.indexOf('-');
    if (dash <= 0) return -1;
    return int.tryParse(s.substring(0, dash).trim()) ?? -1;
  }

  void close() => _http.close(force: true);
}
