/// 在线更新 —— 查 GitHub 最新 Release（更新包随每次 push 自动发布）→
/// 版本比较 → 分片下载 → 安装。
///
/// Android：下载 APK → open_filex 唤起系统安装器；
/// Windows：下载 zip → 解压到临时目录 → 资源管理器打开（手动换新版）；
/// macOS：下载 zip → ditto 解压（保可执行位/符号链接/签名）→ 拉起独立脚本，
///         本进程退出后原位替换 .app 并重新打开（替换不了则在访达定位新版手动拖）。
///
/// 版本口径：Release tag = `v<pubspec version>`（CI 从 pubspec.yaml 读），
/// 本机版本取 package_info（Android versionName）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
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

/// 更新目标平台：决定 Release 资产名、更新包后缀与安装方式。
enum UpdateTarget { android, windows, macos }

/// 本机更新目标（Windows/macOS 之外一律按 Android 处理）。
UpdateTarget get currentUpdateTarget => Platform.isWindows
    ? UpdateTarget.windows
    : Platform.isMacOS
        ? UpdateTarget.macos
        : UpdateTarget.android;

/// Release 更新资产名（CI 侧固定命名，app 直接按 tag 拼 URL）。
/// Android=arm64 APK，Windows=x64 zip（免安装便携包），
/// macOS=universal zip（Apple Silicon + Intel 通用，内含 MusicHub.app；
/// 出通用包需 Flutter ≥ 3.47，见 Release.xcconfig 注释）。
String releaseAssetName(String tag, UpdateTarget target) => switch (target) {
      UpdateTarget.android => 'MusicHub-$tag-arm64.apk',
      UpdateTarget.windows => 'MusicHub-$tag-windows-x64.zip',
      UpdateTarget.macos => 'MusicHub-$tag-macos-universal.zip',
    };

/// API 兜底路径里按名字认本平台的资产：按「平台关键字 + 后缀」匹配
/// （zip 在 Windows/macOS 之间靠 `-windows-`/`-macos-` 区分，不能只看后缀）。
bool isReleaseAssetFor(String assetName, UpdateTarget target) {
  final n = assetName.toLowerCase();
  return switch (target) {
    UpdateTarget.android => n.endsWith('.apk'),
    UpdateTarget.windows => n.endsWith('.zip') && n.contains('-windows-'),
    UpdateTarget.macos => n.endsWith('.zip') && n.contains('-macos-'),
  };
}

/// 更新包临时文件名（按 tag 隔离，避免旧版本残留文件被断点续传接着写）。
/// 只保留安全字符，防止奇葩 tag 带出路径分隔符。
String updatePackageFileName(String tag, UpdateTarget target) {
  final safe = tag.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final ext = switch (target) {
    UpdateTarget.android => 'apk',
    UpdateTarget.windows || UpdateTarget.macos => 'zip',
  };
  return 'musichub_update_${safe.isEmpty ? 'unknown' : safe}.$ext';
}

/// 从可执行文件路径取所在 .app 包路径：
/// `/Applications/MusicHub.app/Contents/MacOS/MusicHub` → `/Applications/MusicHub.app`。
/// 不是从 .app 里启动（裸二进制/路径不规范）返回 ''——此时无法原位替换。
String macAppBundlePath(String executablePath) {
  const marker = '.app/Contents/MacOS/';
  final norm = executablePath.replaceAll('\\', '/');
  // 只要绝对路径：脚本里要拿它做 mv，相对路径在脚本的工作目录下未必指向同一个包。
  if (!norm.startsWith('/')) return '';
  final i = norm.lastIndexOf(marker);
  if (i < 0 || i + marker.length >= norm.length) return '';
  return norm.substring(0, i + '.app'.length);
}

/// 在解压目录里找 .app（CI 用 ditto --keepParent 打包，正常就在第一层；
/// 多搜一层兼容外面再套目录的包）。找不到返回 null。
Directory? findMacAppBundle(Directory extracted, {int depth = 0}) {
  for (final e in extracted.listSync()) {
    if (e is! Directory) continue;
    if (e.path.endsWith('.app')) return e;
    if (depth < 2) {
      final hit = findMacAppBundle(e, depth: depth + 1);
      if (hit != null) return hit;
    }
  }
  return null;
}

/// macOS 原位替换脚本（`/bin/sh -c` 执行；`$1`=本进程 pid，`$2`=旧 .app，`$3`=解压出的新 .app）。
///
/// 流程：等旧进程退出（最多 60s）→ 旧包改名备份 → 新包挪到原路径 → 删备份并重新打开。
/// 新包挪不进去就把备份挪回去（旧版仍在）；旧包一开始就动不了（Gatekeeper 转置到
/// 只读随机路径 / 目录无写权限）则不折腾——两条失败路径都在访达定位新版，
/// 交给用户手动拖进「应用程序」覆盖。POSIX sh，不依赖 bash。
const String macReplaceScript = r'''
PID="$1"
APP="$2"
NEW="$3"
OLD="$APP.old.$PID"
i=0
while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 200 ]; do
  sleep 0.3
  i=$((i + 1))
done
if mv "$APP" "$OLD" 2>/dev/null; then
  if mv "$NEW" "$APP" 2>/dev/null; then
    rm -rf "$OLD"
    open "$APP"
  else
    mv "$OLD" "$APP"
    open -R "$NEW"
  fi
else
  open -R "$NEW"
fi
''';

/// 已有本地文件能否直接续传：只有远端总长已知且与本地长度完全一致才复用。
/// 长度不同（旧版本残留/半成品被覆盖）必须删掉重下，否则续传拼出混合包，
/// 系统安装器报「解析软件包出现问题：Package info is null」。
bool canReuseExistingUpdate(int? localLength, int? remoteTotal) {
  if (remoteTotal == null || remoteTotal <= 0) return false;
  return localLength == remoteTotal;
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

  final UpdateTarget _target = currentUpdateTarget;

  UpdatePhase phase = UpdatePhase.idle;
  String error = '';

  /// 最新版信息（检查成功后有值）。
  String latestVersion = '';
  String releaseUrl = '';
  String apkUrl = '';

  /// 下载进度（0~1）。
  double? progress;

  /// 已下载好的更新包路径（ready 态安装用）。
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
      final (tag, pkg) = await _locateLatest();
      latestVersion = tag;
      apkUrl = pkg;
      releaseUrl = 'https://github.com/$repo/releases/tag/$tag';
      if (latestVersion.isEmpty || apkUrl.isEmpty) {
        throw Exception('Release 里没有找到更新包');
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

  /// 下载新更新包（断点续传引擎复用，进度条走 [progress]）。
  Future<void> download() async {
    if (apkUrl.isEmpty || phase == UpdatePhase.downloading) return;
    phase = UpdatePhase.downloading;
    progress = null;
    error = '';
    notifyListeners();
    try {
      final dir = await getTemporaryDirectory();
      final fileName = updatePackageFileName(latestVersion, _target);
      final path = '${dir.path}${Platform.pathSeparator}$fileName';
      // 清掉旧命名/旧版本的更新包与解压残留目录。
      await for (final ent in dir.list()) {
        final name = ent.uri.pathSegments.last;
        if (name.startsWith('musichub_update') && name != fileName) {
          try {
            await ent.delete(recursive: true);
          } catch (_) {}
        }
      }
      final remoteTotal = await _remoteTotal(apkUrl);
      final existing = File(path);
      if (await existing.exists()) {
        final keep = canReuseExistingUpdate(
            await existing.length(), remoteTotal);
        if (!keep) {
          try {
            await existing.delete();
          } catch (_) {}
        }
      }
      final f = await _downloader.download(
        apkUrl,
        path,
        cancel: _token,
        onProgress: (p) {
          progress = p.fraction;
          notifyListeners();
        },
      );
      // 下载结果必须与远端总长一致，否则宁可报错重试也不交给安装器。
      if (remoteTotal != null && await f.length() != remoteTotal) {
        try {
          await f.delete();
        } catch (_) {}
        throw Exception('安装包下载不完整，请重试');
      }
      apkPath = f.path;
      progress = 1.0;
      phase = UpdatePhase.ready;
    } catch (e) {
      phase = UpdatePhase.error;
      error = _cleanErr(e);
    }
    notifyListeners();
  }

  /// 安装。Android：open_filex 唤起系统安装器（自带 FileProvider 与
  /// 「未知来源」引导）；Windows：解压 zip 到同级目录并打开资源管理器，
  /// 用户关掉旧版后把新文件夹里的内容覆盖过去（便携包，不写注册表）；
  /// macOS：拉起独立脚本后本进程退出，由脚本原位替换 .app 并重新打开。
  /// 失败回到 error 态（设置页能看到原因），不抛未处理异常。
  Future<void> install() async {
    if (apkPath.isEmpty) return;
    try {
      switch (_target) {
        case UpdateTarget.windows:
          final dest = Directory(
              '${apkPath.substring(0, apkPath.length - 4)}_extracted');
          await extractFileToDisk(apkPath, dest.path);
          await Process.run('explorer.exe', [dest.path]);
        case UpdateTarget.macos:
          await _installMac();
        case UpdateTarget.android:
          await OpenFilex.open(
              apkPath, type: 'application/vnd.android.package-archive');
      }
    } catch (e) {
      phase = UpdatePhase.error;
      error = _cleanErr(e);
      notifyListeners();
    }
  }

  /// macOS 安装：ditto 解压（archive 包解出来主程序没有可执行位，App 打不开，
  /// 所以用系统 ditto）→ 找到新 .app → 拉起独立 sh 等本进程退出后替换并重开。
  Future<void> _installMac() async {
    final dest =
        Directory('${apkPath.substring(0, apkPath.length - 4)}_extracted');
    final r =
        await Process.run('/usr/bin/ditto', ['-x', '-k', apkPath, dest.path]);
    if (r.exitCode != 0) {
      throw Exception('解压更新包失败：${r.stderr.toString().trim()}');
    }
    final newApp = findMacAppBundle(dest);
    if (newApp == null) throw Exception('更新包里没有找到 MusicHub.app');
    final app = macAppBundlePath(Platform.resolvedExecutable);
    if (app.isEmpty) {
      // 不是从 .app 启动（开发期裸产物）：没法原位替换，定位新版交给用户。
      await Process.run('/usr/bin/open', ['-R', newApp.path]);
      throw Exception(
          '当前不是从 MusicHub.app 运行，已在新版位置打开访达，请手动替换');
    }
    // 脚本独立于本进程（detached）：本进程退出后它还在，负责替换与重新打开。
    await Process.start(
        '/bin/sh', ['-c', macReplaceScript, 'sh', '$pid', app, newApp.path],
        mode: ProcessStartMode.detached);
    exit(0);
  }

  /// 定位最新 Release：主路 = releases/latest 的 302 Location 直接拿 tag
  /// （不走 api.github.com——未认证按 IP 限流 60/h，手机蜂窝共享 NAT 必撞 403，
  /// 2026-12-31 真机实测）；资产名按平台固定（[releaseAssetName]），下载 URL
  /// 直接拼。302 拿不到才回退 API（可能 403，尽力而为）。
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
        final asset = releaseAssetName(tag, _target);
        return (
          tag,
          'https://github.com/$repo/releases/download/$tag/$asset'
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
      final name = (a['name'] as String?) ?? '';
      if (u != null && isReleaseAssetFor(name, _target)) {
        apkUrl = u;
        break;
      }
    }
    return (tag, apkUrl);
  }

  /// 远端 APK 总长（Range 0-0 探 206 的 Content-Range；拿不到返回 null）。
  Future<int?> _remoteTotal(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('Range', 'bytes=0-0');
      req.headers.set('User-Agent', 'MusicHub');
      final res = await req.close().timeout(const Duration(seconds: 15));
      int? total;
      final cr = res.headers.value('content-range') ?? '';
      final slash = cr.lastIndexOf('/');
      if (slash >= 0) {
        total = int.tryParse(cr.substring(slash + 1).trim());
      }
      if (total == null) {
        final cl = res.headers.value('content-length');
        if (res.statusCode == HttpStatus.ok && cl != null) {
          total = int.tryParse(cl);
        }
      }
      // 206 只有 1 字节，读完释放连接；200 说明 Range 被忽略，直接记长度后
      // 由 finally 的 close(force: true) 中断，不白下整包。
      if (res.statusCode == HttpStatus.partialContent) {
        await res.drain<void>().catchError((_) {});
      }
      return total;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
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
