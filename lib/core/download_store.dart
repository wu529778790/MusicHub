/// 已下载记录 —— 本地 JSON 持久化（应用文档目录 musichub_downloads.json）。
///
/// 下载任务表是会话内存态；只有「已完成」的落盘记录在这里持久化，
/// 重启后下载页仍可见、点歌可离线播放（恢复时校验文件仍在且大小吻合）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'atomic_write.dart';
import 'song.dart';

class DownloadedRecord {
  const DownloadedRecord({
    required this.song,
    required this.filePath,
    this.bytes = 0,
  });

  final Song song;
  final String filePath;
  final int bytes;

  Map<String, dynamic> toJson() => {
        'song': song.toJson(),
        'filePath': filePath,
        'bytes': bytes,
      };

  /// 缺歌或缺落盘路径视为脏记录丢弃。
  static DownloadedRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final rawSong = raw['song'];
    if (rawSong is! Map) return null;
    final song = Song.fromJson(rawSong.cast<String, dynamic>());
    final path = (raw['filePath'] ?? '').toString();
    if (song.id.isEmpty || path.isEmpty) return null;
    final b = raw['bytes'];
    final bytes = b is int ? b : int.tryParse('$b') ?? 0;
    return DownloadedRecord(
      song: song,
      filePath: path,
      bytes: bytes < 0 ? 0 : bytes,
    );
  }
}

class DownloadStore {
  DownloadStore({Future<Directory> Function()? dir})
      : _dir = dir ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _dir;
  Future<void> _writeChain = Future.value();

  Future<File> _file() async {
    final docs = await _dir();
    return File(
        '${docs.path}${Platform.pathSeparator}musichub_downloads.json');
  }

  Future<List<DownloadedRecord>> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return const [];
      final raw = jsonDecode(await f.readAsString());
      if (raw is! List) return const [];
      final out = <DownloadedRecord>[];
      for (final e in raw) {
        final r = DownloadedRecord.fromJson(e);
        if (r != null) out.add(r);
      }
      return out;
    } catch (e) {
      debugPrint('[DownloadStore] 读取失败（按无已下载记录继续）：$e');
      return const [];
    }
  }

  Future<void> save(List<DownloadedRecord> records) {
    // 串行写：多任务同时完成时避免并发写同一文件互相截断。
    _writeChain = _writeChain.then((_) async {
      try {
        final f = await _file();
        await atomicWriteString(
            f, jsonEncode([for (final r in records) r.toJson()]));
      } catch (e) {
        debugPrint('[DownloadStore] 保存失败：$e');
      }
    });
    return _writeChain;
  }
}
