/// 共享 HTTP 会话 —— 旧版 WebNet + net_policy.leno 的 Dart 等价物。
///
/// 口径：
///   · TLS 证书校验**默认关闭**（旧版 net_policy.platform 的现实妥协：部分平台接口
///     与第三方 CDN 证书链不完整，schannel/libcurl 都得过且过）—— 收口在唯一出口；
///   · 每个请求可带覆盖头表（旧版 replaceHeaders 的头表污染问题在此根治：
///     不再共享可变头表，调用方按请求传头）；
///   · 302 只读 Location 的场景用 `followRedirects: false`（baka meting 探直链）。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

class HttpResult {
  final int statusCode;
  final Uint8List bodyBytes;
  final Map<String, String> headers;
  HttpResult(this.statusCode, this.bodyBytes, this.headers);

  bool get ok => statusCode >= 200 && statusCode < 300;
  String get body => utf8.decode(bodyBytes, allowMalformed: true);
  String header(String name) => headers[name] ?? headers[name.toLowerCase()] ?? '';
}

class HttpSession {
  late final HttpClient _c;
  final Duration defaultTimeout;

  HttpSession({this.defaultTimeout = const Duration(seconds: 20)}) {
    _c = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..badCertificateCallback = ((cert, host, port) => true); // net_policy.platform
  }

  Future<HttpResult> get(String url,
      {Map<String, String>? headers,
      Duration? timeout,
      bool followRedirects = true}) =>
      _send('GET', url, headers: headers, timeout: timeout, followRedirects: followRedirects);

  Future<HttpResult> post(String url, String body,
      {Map<String, String>? headers, Duration? timeout}) =>
      _send('POST', url, body: body, headers: headers, timeout: timeout);

  Future<HttpResult> head(String url,
      {Map<String, String>? headers, Duration? timeout}) =>
      _send('HEAD', url, headers: headers, timeout: timeout);

  Future<HttpResult> _send(
    String method,
    String url, {
    String? body,
    Map<String, String>? headers,
    Duration? timeout,
    bool followRedirects = true,
  }) async {
    final req = await _c.openUrl(method, Uri.parse(url));
    req.followRedirects = followRedirects;
    req.maxRedirects = followRedirects ? 5 : 0;
    final hs = headers ?? const {};
    hs.forEach(req.headers.set);
    if (body != null) {
      req.add(utf8.encode(body));
    }
    final res = await req.close().timeout(timeout ?? defaultTimeout);
    final data = <int>[];
    await for (final chunk in res) {
      data.addAll(chunk);
    }
    final h = <String, String>{};
    res.headers.forEach((name, values) {
      if (values.isNotEmpty) h[name.toLowerCase()] = values.first;
    });
    return HttpResult(res.statusCode, Uint8List.fromList(data), h);
  }

  void close() => _c.close(force: true);
}

// ==================== 通用小工具 ====================

/// http/https 白名单（与壳子侧 httpUrlOk 同口径；直链/封面只收这两个 scheme）。
bool httpUrlOk(String u) {
  final t = u.trim().toLowerCase();
  if (!t.startsWith('http://') && !t.startsWith('https://')) return false;
  for (final code in t.codeUnits) {
    if (code <= 32 || code == 127) return false;
  }
  return true;
}

/// 字节 → "13.66 MB"（旧版 fmtsize 同口径）。
String fmtSize(int nbytes) {
  if (nbytes <= 0) return '';
  String fixed2(int unit, String suffix) {
    final hundredths = nbytes * 100 ~/ unit;
    return '${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}$suffix';
  }
  if (nbytes >= 1073741824) return fixed2(1073741824, ' GB');
  if (nbytes >= 1048576) return fixed2(1048576, ' MB');
  return '${nbytes ~/ 1024} KB';
}

/// "7.73Mb"/"999.06Kb"/"zpMb"(脏值) → 字节；认不出 ⇒ -1（酷我 MINFO 口径）。
int parseCellSize(String raw) {
  var s = raw.trim().toLowerCase();
  if (s.isEmpty) return -1;
  double factor;
  if (s.endsWith('kb')) {
    factor = 1024;
    s = s.substring(0, s.length - 2);
  } else if (s.endsWith('mb')) {
    factor = 1048576;
    s = s.substring(0, s.length - 2);
  } else if (s.endsWith('gb')) {
    factor = 1073741824;
    s = s.substring(0, s.length - 2);
  } else if (s.endsWith('b')) {
    factor = 1;
    s = s.substring(0, s.length - 1);
  } else {
    return -1;
  }
  final v = double.tryParse(s.trim());
  if (v == null) return -1;
  return (v * factor).toInt();
}

/// 直链后缀 → 扩展名（比接口宣传的档位可信；认不出 ⇒ ''）。
String extFromUrl(String link) {
  var low = link.toLowerCase();
  final q = low.indexOf('?');
  if (q >= 0) low = low.substring(0, q);
  for (final ext in const ['flac', 'mp3', 'm4a', 'ogg', 'wav', 'ape']) {
    if (low.endsWith('.$ext')) return ext;
  }
  return '';
}

int asInt(dynamic v, [int dflt = 0]) =>
    v is int ? v : int.tryParse('$v') ?? dflt;

String asStr(dynamic v, [String dflt = '']) =>
    (v ?? dflt).toString();
