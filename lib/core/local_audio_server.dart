/// 本地流式音频服务 —— 把正在下载的半成品文件通过 127.0.0.1 HTTP 暴露给播放器。
///
/// 为什么需要（实测踩坑）：ExoPlayer 的 FileDataSource 在 open 时按当时文件
/// 长度定死可读上限，半成品播到那个长度就报 completed（表现为：点播后有声音，
/// 播 10~20 秒突然没了，等整首下载完才「追尾自愈」跳回续播，中间十几秒静音）。
/// 改为 HTTP 渐进流：按真实总长声明 Content-Length，数据还没下到时阻塞等待
/// 追加，播放器就能一路连续读完整首；Range 请求（seek）从已有字节起读，
/// 超出已有部分同样等待下载追加。
///
/// 格式提示（macOS 实测踩坑）：AVFoundation 对 HTTP 字节源不做内容嗅探，
/// URL 没扩展名 + Content-Type 是 octet-stream 就选不出解码器，直接报
/// -11828 AVErrorFileFormatNotRecognized（"Cannot Open"）；同一文件走 file://
/// 却能播。ExoPlayer / mpv 都嗅探内容，所以 Android/Windows 从未暴露。
/// 对策双保险：流 URL 带上文件扩展名 + Content-Type 按扩展名给具体音频类型。
library;

import 'dart:async';
import 'dart:io';

/// 扩展名 → 音频 MIME（CoreMedia 认这些类型；表外的一律 octet-stream，
/// 反正 AVFoundation 也不支持）。
const Map<String, String> _audioMime = {
  'flac': 'audio/flac',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'oga': 'audio/ogg',
  'opus': 'audio/ogg',
  'wma': 'audio/x-ms-wma',
  'mka': 'audio/x-matroska',
};

/// 文件扩展名（小写、不含点）；没有或不是音频类型返回 ''。
String audioHintExt(String fileName) {
  final name = fileName.replaceAll('\\', '/').split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  final ext = name.substring(dot + 1).toLowerCase();
  return _audioMime.containsKey(ext) ? ext : '';
}

/// 按文件扩展名给 Content-Type；表外回落 application/octet-stream。
String audioMimeTypeFor(String fileName) =>
    _audioMime[audioHintExt(fileName)] ?? 'application/octet-stream';

class _Entry {
  _Entry({required this.filePath, required this.total, required this.done});

  final String filePath;

  /// 流 URL 末尾的格式提示扩展名（含点），如 '.flac'；没有为 ''。
  String get hint {
    final ext = audioHintExt(filePath);
    return ext.isEmpty ? '' : '.$ext';
  }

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
  /// URL 末尾带文件扩展名作格式提示（见文件头说明）。
  Future<String> register({
    required String key,
    required String filePath,
    required int? Function() total,
    required bool Function() done,
  }) async {
    await _ensureStarted();
    final e = _Entry(filePath: filePath, total: total, done: done);
    _entries[key] = e;
    return 'http://127.0.0.1:${_server!.port}/stream/'
        '${Uri.encodeComponent(key)}${e.hint}';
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
      // key 后面可能跟着格式提示扩展名（kuwo/123.flac → kuwo/123）；
      // 只剥「表内音频扩展名」，key 本身带点也不会误伤。
      var key = seg[1];
      final hint = audioHintExt(key);
      if (hint.isNotEmpty) key = key.substring(0, key.length - hint.length - 1);
      final entry = _entries[key];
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
      resp.headers.set(
          HttpHeaders.contentTypeHeader, audioMimeTypeFor(entry.filePath));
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
