/// 在线更新 —— 查 GitHub 最新 Release（APK 随每次 push 自动发布）→
/// 版本比较 → 分片下载 → 唤起系统安装器。
///
/// 版本口径：Release tag = `v<pubspec version>`（CI 从 pubspec.yaml 读），
/// 本机版本取 package_info（Android versionName）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'downloader.dart';

/// 版本比较：remote 严格大于 current 才算有新版。忽略 v 前缀与 +build 后缀，
/// 逐段比数字（段数不齐补 0），非数字段按相等处理（不猜语义）。
bool isNewerVersion(String remote, String current) {
  final r = _parts(remote);
  final c = _parts(current);
  for (var i = 0; i < r.length; i++) {
    final rv = r[i];
    final cv = i < c.length ? c[i] : 0;
    if (rv > cv) return true;
    if (rv < cv) return false;
  }
  return false;
}

List<int> _parts(String v) {
  var s = v.trim().toLowerCase();
  if (s.startsWith('v')) s = s.substring(1);
  s = s.split('+').first;
  return [
    for (final p in s.split('.'))
      int.tryParse(p.trim()) ?? 0,
  ];
}

/// /owner/repo/releases/tag/vX.Y.Z 这类 Location → vX.Y.Z；解析不出返回 ''。
String parseTagFromLocation(String location) {
  final segs = Uri.tryParse(location)?.pathSegments ?? const [];
  final i = segs.indexOf('tag');
  if (i < 0 || i + 1 >= segs.length) return '';
  return segs[i + 1];
}

enum UpdatePhase { idle, checking, upToDate, available, downloading, ready, error }

class Updater extends ChangeNotifier {
  Updater(this._downloader);

  final Downloader _downloader;
  final CancelToken _token = CancelToken();

  static const repo = 'wu529778790/MusicHub';

  UpdatePhase phase = UpdatePhase.idle;
  String error = '';

  /// 最新版信息（检查成功后有值）。
  String latestVersion = '';
  String releaseUrl = '';
  String apkUrl = '';

  /// 下载进度（0~1）。
  double? progress;

  /// 已下载好的 APK 路径（ready 态安装用）。
  String apkPath = '';

  /// 本机版本（首场检查时取一次）。
  String currentVersion = '';

  Future<void> check() async {
    if (phase == UpdatePhase.checking || phase == UpdatePhase.downloading) {
      return;
    }
    phase = UpdatePhase.checking;
    error = '';
    notifyListeners();
    try {
      final info = await PackageInfo.fromPlatform();
      currentVersion = info.version;
      final (tag, apk) = await _locateLatest();
      latestVersion = tag;
      apkUrl = apk;
      releaseUrl = 'https://github.com/$repo/releases/tag/$tag';
      if (latestVersion.isEmpty || apkUrl.isEmpty) {
        throw Exception('Release 里没有找到 APK');
      }
      phase = isNewerVersion(latestVersion, currentVersion)
          ? UpdatePhase.available
          : UpdatePhase.upToDate;
    } catch (e) {
      phase = UpdatePhase.error;
      error = _cleanErr(e);
    }
    notifyListeners();
  }

  /// 下载新 APK（断点续传引擎复用，进度条走 [progress]）。
  Future<void> download() async {
    if (apkUrl.isEmpty || phase == UpdatePhase.downloading) return;
    phase = UpdatePhase.downloading;
    progress = null;
    error = '';
    notifyListeners();
    try {
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}${Platform.pathSeparator}musichub_update.apk';
      final f = await _downloader.download(
        apkUrl,
        path,
        cancel: _token,
        onProgress: (p) {
          progress = p.fraction;
          notifyListeners();
        },
      );
      apkPath = f.path;
      phase = UpdatePhase.ready;
    } catch (e) {
      phase = UpdatePhase.error;
      error = _cleanErr(e);
    }
    notifyListeners();
  }

  /// 唤起系统安装器（open_filex 自带 FileProvider 与「未知来源」引导）。
  Future<void> install() async {
    if (apkPath.isEmpty) return;
    await OpenFilex.open(apkPath, type: 'application/vnd.android.package-archive');
  }

  /// 定位最新 Release：主路 = releases/latest 的 302 Location 直接拿 tag
  /// （不走 api.github.com——未认证按 IP 限流 60/h，手机蜂窝共享 NAT 必撞 403，
  /// 2026-12-31 真机实测）；资产名 CI 侧固定为 MusicHub-版本-arm64.apk，
  /// 下载 URL 直接拼。302 拿不到才回退 API（可能 403，尽力而为）。
  Future<(String, String)> _locateLatest() async {
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse('https://github.com/$repo/releases/latest'));
      req.followRedirects = false;
      req.headers.set('User-Agent', 'MusicHub');
      final res = await req.close().timeout(const Duration(seconds: 15));
      final tag = parseTagFromLocation(
          res.headers.value(HttpHeaders.locationHeader) ?? '');
      if (tag.isNotEmpty) {
        return (
          tag,
          'https://github.com/$repo/releases/download/$tag/MusicHub-$tag-arm64.apk'
        );
      }
    } catch (_) {
      // 落到 API 兜底
    } finally {
      client.close();
    }
    final json = await _fetchRelease();
    final tag = ((json['tag_name'] as String?) ?? '').trim();
    var apkUrl = '';
    for (final a in (json['assets'] as List<dynamic>? ?? const [])) {
      final u = (a as Map)['browser_download_url'] as String?;
      if (u != null && u.toLowerCase().endsWith('.apk')) {
        apkUrl = u;
        break;
      }
    }
    return (tag, apkUrl);
  }

  Future<Map<String, dynamic>> _fetchRelease() async {
    final req = await HttpClient()
        .getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'MusicHub');
    final res = await req.close().timeout(const Duration(seconds: 15));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      throw Exception('检查更新失败（HTTP ${res.statusCode}）');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  static String _cleanErr(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    return s.isEmpty ? '未知错误' : s;
  }

  @override
  void dispose() {
    _token.cancel();
    super.dispose();
  }
}
