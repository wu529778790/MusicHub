/// QQ 音乐设备指纹（QIMEI36）注册 —— 旧版 qq_crypto.leno 的移植。
///
/// 为什么非要有它（旧版实测）：musicu.fcg 必须带有效 QIMEI36 才给数据 ——
/// 带：35 KB 真结果；不带：2.2 KB 空壳。上游公开兜底值多人共用会被限流。
///
/// 注册协议三步（材料来自 musicdl qqutils.py，全是公开值）：
///   ① crypt_key/nonce：各 16 个 hex 字符
///   ② key = base64(RSA_PKCS1v15(crypt_key))；params = base64(AES-128-CBC(key=crypt_key, iv=crypt_key, 指纹 JSON))
///   ③ sign = md5(key + params + ts*1000 + nonce + SECRET + extra)
///      请求头再带 md5(盐 + ts) 的 sign —— ⚠ 盐已含 appid 前缀，别再拼一次
///      （旧版踩过的坑：多拼 ⇒ -30000 鉴权失败 ⇒ 注册永远失败 ⇒ 搜索长期 0 条）
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:pointycastle/export.dart';

import '../crypto/crypto_math.dart';
import 'http_session.dart';

const String kQimeiSecret = 'ZdJqM15EeO2zWc08';
const String kQimeiAppKey = '0AND0HD6FE4HY80F';
const String _proxy = 'https://api.tencentmusic.com/tme/trpc/proxy';
const String kQimeiProxyAppid = 'qimei_qq_android';
// ⚠ 盐已含 appid 前缀（"qimei_qq_android" + "pzAuCmaFAaFaHrdakPjLIEqKrGnSOOvH"）
const String kQimeiSignSalt = 'qimei_qq_androidpzAuCmaFAaFaHrdakPjLIEqKrGnSOOvH';
const String kQimeiAppVersion = '20.9.0.8';
const String kQimeiSdkVersion = '1.2.13.6';
const String _hexChars = '0123456789abcdef';
const String _deviceTokenKey = 'lvcwmSYVr2Axv1gn';
const String _deviceTokenIv = 'Zs0ntDqG2jyhKN0c';

/// QQ 客户端内置的 1024 位 RSA 公钥模数（公开值）。
const String kQqModulusHex =
    'c4231830a2eb5fc2827170641e79d80fec51bda9a22e4b4ab37d1f205a4ae44d928cda25879f66a3429051663312a127faf8a246bdaaf63918417e90d7c95b5908aa6a2d0f852e4a6770294a548ac1c2fe8f1f252fb826f4ac86ab9a00e7ce47d002a56e7c4b51eb889acc60ca6adbc9f72e81f4d31b1dd7464805264530ab1d';
const int kQqPubExp = 65537;

/// 上游注册失败时的兜底值（能用但不稳 ⇒ 只作最后手段）。
const String kQimeiFallback = '6c9d3cd110abca9b16311cee10001e717614';

final Random _rand = Random.secure();

String _randStr(int len, String charset) =>
    List.generate(len, (_) => charset[_rand.nextInt(charset.length)]).join();

/// AES-128-CBC（PKCS7）+ base64；IV 可指定（设备指纹 oz/oo 用固定密钥与 IV）。
String aesB64Iv(String text, String key, String iv) {
  final cipher = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()));
  cipher.init(
    true,
    PaddedBlockCipherParameters(
      ParametersWithIV<KeyParameter>(
        KeyParameter(utf8.encode(key)),
        Uint8List.fromList(utf8.encode(iv)),
      ),
      null,
    ),
  );
  return base64.encode(cipher.process(utf8.encode(text)));
}

String aesB64(String text, String key) => aesB64Iv(text, key, key);

/// RSA PKCS#1 v1.5：EM = 00 || 02 || PS(非零随机 ≥8) || 00 || M，整块 128 字节。
/// ⚠ 与网易那种"字符串直接当大整数"不同，这里有标准填充。
String? rsaPkcs1(String msg) {
  final m = utf8.encode(msg);
  final pslen = 128 - 3 - m.length;
  if (pslen < 8) return null;
  final em = <int>[0, 2];
  for (var i = 0; i < pslen; i++) {
    em.add(_rand.nextInt(254) + 1); // 非零填充字节
  }
  em.add(0);
  em.addAll(m);
  final v = hex2int(bytes2hex(em));
  final c = powMod(v, BigInt.from(kQqPubExp), hex2int(kQqModulusHex));
  return int2hex(c).padLeft(256, '0');
}

/// 15 位 IMEI（末位标准 Luhn 校验位）。
String randomImei() {
  final head = List.generate(14, (_) => _rand.nextInt(10)).join();
  var sum = 0;
  for (var i = 0; i < head.length; i++) {
    final d = int.parse(head[i]);
    if (i % 2 == 1) {
      var t = d * 2;
      if (t > 9) t -= 9;
      sum += t;
    } else {
      sum += d;
    }
  }
  return '$head${(10 - sum % 10) % 10}';
}

/// beaconIdSrc：40 段 "k1:…;k2:…;"（服务端基本不校验，保持形状一致）。
String randomBeacon() {
  final now = DateTime.now().toUtc();
  final stamp = '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-01';
  final r1 = _rand.nextInt(900000) + 100000;
  final r2 = _rand.nextInt(900000000) + 100000000;
  final out = StringBuffer();
  const special = {1, 2, 13, 14, 17, 18, 21, 22, 25, 26, 29, 30, 33, 34, 37, 38};
  for (var i = 1; i <= 40; i++) {
    if (special.contains(i)) {
      out.write('k$i:$stamp$r1.$r2');
    } else if (i == 3) {
      out.write('k3:0000000000000000');
    } else if (i == 4) {
      out.write('k4:${_randStr(16, '123456789abcdef')}');
    } else {
      out.write('k$i:${_rand.nextInt(10000)}');
    }
    out.write(';');
  }
  return out.toString();
}

/// 设备指纹 JSON（一致的现代 vivo 档案 + 动态 oz/oo —— 旧版 12-28 修好后实测能注册）。
String payloadJson() {
  final androidId = _randStr(16, _hexChars);
  final oz = aesB64Iv(androidId, _deviceTokenKey, _deviceTokenIv);
  final oo = aesB64Iv('V2408A', _deviceTokenKey, _deviceTokenIv);
  final uptimes = DateTime.now()
      .subtract(Duration(seconds: _rand.nextInt(14400)))
      .toString()
      .substring(0, 19);
  final reserved = jsonEncode({
    'harmony': '0', 'clone': '0', 'containe': '',
    'oz': oz, 'oo': oo, 'kelong': '0', 'ip': '192.168.1.2',
    'uptimes': uptimes, 'multiUser': '0',
    'bod': 'sun', 'brd': 'vivo', 'dv': 'PD2408', 'firstLevel': '35',
    'manufact': 'vivo', 'name': 'V2408A', 'host': 'comdg01150014',
    'kernel': 'Linux localhost 6.6.89-android15-8-g1f71897ac249-abogki467805059-4k #1 SMP PREEMPT Thu Dec 11 01:56:00 UTC 2025 aarch64',
    'pre': '0', 'av': kQimeiAppVersion, 'ch': '',
  });
  return jsonEncode({
    'androidId': androidId, 'platformId': 1, 'appKey': kQimeiAppKey,
    'appVersion': kQimeiAppVersion, 'beaconIdSrc': randomBeacon(),
    'brand': 'vivo', 'channelId': '10003505', 'cid': '',
    'imei': randomImei(), 'imsi': '', 'mac': '',
    'model': 'V2408A', 'networkType': 'wifi', 'oaid': '',
    'osVersion': 'Android 15,level 35', 'qimei': '', 'qimei36': '',
    'sdkVersion': kQimeiSdkVersion, 'targetSdkVersion': '30',
    'audit': '', 'userId': '{}', 'packageId': 'com.tencent.qqmusic',
    'deviceType': 'Phone', 'sdkName': '',
    'reserved': reserved,
  });
}

/// 返回 QIMEI36；失败返回 ''（调用方回落 kQimeiFallback）。
Future<String> registerQimei(HttpSession c) async {
  final cryptkey = _randStr(16, _hexChars);
  final nonce = _randStr(16, _hexChars);
  final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000; // 墙钟秒（不是单调毫秒）
  final rsah = rsaPkcs1(cryptkey);
  if (rsah == null) return '';
  // key = base64(hex 解码后的原始 128 字节)（旧版 from_bytes(hex_to_bytes(rsah)) 口径）
  final keyBytes = <int>[];
  for (var i = 0; i + 1 < rsah.length; i += 2) {
    keyBytes.add(int.parse(rsah.substring(i, i + 2), radix: 16));
  }
  final key = base64.encode(keyBytes);
  final params = aesB64(payloadJson(), cryptkey);
  final extra = '{"appKey":"$kQimeiAppKey"}';
  final sign = md5hex('$key$params${ts * 1000}$nonce$kQimeiSecret$extra');
  final hsign = md5hex('$kQimeiSignSalt$ts');
  try {
    final resp = await c.post(_proxy,
        '{"app":0,"os":1,"qimeiParams":{"key":"$key","params":"$params",'
        '"time":"$ts","nonce":"$nonce","sign":"$sign","extra":${jsonEncode(extra)}}}',
        headers: {
          'Host': 'api.tencentmusic.com',
          'method': 'GetQimei',
          'service': 'trpc.tme_datasvr.qimeiproxy.QimeiProxy',
          'appid': kQimeiProxyAppid,
          'sign': hsign,
          'User-Agent': 'QQMusic',
          'timestamp': '$ts',
          'Content-Type': 'application/json',
        },
        timeout: const Duration(seconds: 20));
    if (!resp.ok) return '';
    final root = jsonDecode(resp.body);
    if (root is! Map) return '';
    // 外层 data 是字符串，再解析一次才有 q16/q36
    final inner = asStr(root['data']);
    if (inner.isEmpty) return '';
    final mid = jsonDecode(inner);
    if (mid is! Map) return '';
    final d = mid['data'];
    if (d is Map) return asStr(d['q36']);
    return asStr(mid['q36']);
  } catch (_) {
    return '';
  }
}

String md5hex(String s) => md5.convert(utf8.encode(s)).toString();
