/// 本地流式音频服务 —— 把正在下载的半成品文件通过 127.0.0.1 HTTP 暴露给播放器。
///
/// 为什么需要（实测踩坑）：ExoPlayer 的 FileDataSource 在 open 时按当时文件
/// 长度定死可读上限，半成品播到那个长度就报 completed（表现为：点播后有声音，
/// 播 10~20 秒突然没了，等整首下载完才「追尾自愈」跳回续播，中间十几秒静音）。
/// 改为 HTTP 渐进流：按真实总长声明 Content-Length，数据还没下到时阻塞等待
/// 追加，播放器就能一路连续读完整首；Range 请求（seek）从已有字节起读，
/// 超出已有部分同样等待下载追加。
library;

import 'dart:async';
import 'dart:io';

class _Entry {
  _Entry({required this.filePath, required this.total, required this.done});

  final String filePath;

  /// 文件真实总长（下载器从 Content-Range 解析；未知时回退声明体积）。
  final int? Function() total;

  /// 下载是否已结束（完成或失败）；结束后不再等待追加，读到现有末尾即收尾。
  final bool Function() done;
}

class LocalAudioServer {
  HttpServer? _server;
  final Map<String, _Entry> _entries = {};

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen(_handle);
    _server = s;
  }

  /// 注册一个可供流式播放的文件（同 key 覆盖），返回本地 URL。
  Future<String> register({
    required String key,
    required String filePath,
    required int? Function() total,
    required bool Function() done,
  }) async {
    await _ensureStarted();
    _entries[key] = _Entry(filePath: filePath, total: total, done: done);
    return 'http://127.0.0.1:${_server!.port}/stream/${Uri.encodeComponent(key)}';
  }

  void close() {
    _server?.close(force: true);
    _server = null;
    _entries.clear();
  }

  Future<void> _handle(HttpRequest req) async {
    HttpResponse resp = req.response;
    try {
      if (req.method != 'GET' && req.method != 'HEAD') {
        resp.statusCode = HttpStatus.methodNotAllowed;
        await resp.close();
        return;
      }
      final seg = req.uri.pathSegments;
      if (seg.length != 2 || seg[0] != 'stream') {
        resp.statusCode = HttpStatus.notFound;
        await resp.close();
        return;
      }
      final entry = _entries[seg[1]];
      if (entry == null) {
        resp.statusCode = HttpStatus.notFound;
        await resp.close();
        return;
      }

      // 等总长就绪（首片响应带 Content-Range 总长；稍等兜底）。
      var total = entry.total() ?? 0;
      for (var i = 0; i < 50 && total <= 0 && !entry.done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        total = entry.total() ?? 0;
      }
      if (total <= 0) {
        try {
          total = await File(entry.filePath).length();
        } catch (_) {
          total = 0;
        }
      }
      if (total <= 0) {
        resp.statusCode = HttpStatus.serviceUnavailable;
        await resp.close();
        return;
      }

      var start = 0;
      var end = total - 1;
      var hasRange = false;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      if (range != null && range.startsWith('bytes=')) {
        final parts = range.substring(6).split('-');
        final s = int.tryParse(parts[0]);
        if (s != null) {
          start = s;
          hasRange = true;
          if (parts.length > 1 && parts[1].isNotEmpty) {
            final e = int.tryParse(parts[1]);
            if (e != null) end = e;
          }
        }
      }
      if (end >= total) end = total - 1;
      if (start < 0 || start > end) {
        resp.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        resp.headers
            .set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await resp.close();
        return;
      }

      resp.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      resp.headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream');
      resp.headers.set(HttpHeaders.contentLengthHeader, '${end - start + 1}');
      if (hasRange) {
        resp.statusCode = HttpStatus.partialContent;
        resp.headers
            .set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
      } else {
        resp.statusCode = HttpStatus.ok;
      }
      if (req.method == 'HEAD') {
        await resp.close();
        return;
      }

      final raf = await File(entry.filePath).open();
      var pos = start;
      try {
        while (pos <= end) {
          if (entry.done() && pos >= end + 1) break;
          int len;
          try {
            len = await raf.length();
          } catch (_) {
            len = 0;
          }
          if (pos >= len) {
            if (entry.done()) break;
            await Future<void>.delayed(const Duration(milliseconds: 80));
            continue;
          }
          var toRead = end - pos + 1;
          if (toRead > 128 * 1024) toRead = 128 * 1024;
          final avail = len - pos;
          if (toRead > avail) toRead = avail;
          await raf.setPosition(pos);
          final chunk = await raf.read(toRead);
          if (chunk.isEmpty) {
            if (entry.done()) break;
            await Future<void>.delayed(const Duration(milliseconds: 80));
            continue;
          }
          resp.add(chunk);
          pos += chunk.length;
          try {
            await resp.flush();
          } catch (_) {
            break; // 客户端断开/seek 切连接
          }
        }
      } finally {
        try {
          await raf.close();
        } catch (_) {}
        try {
          await resp.close();
        } catch (_) {}
      }
    } catch (_) {
      try {
        await resp.close();
      } catch (_) {}
    }
  }
}
