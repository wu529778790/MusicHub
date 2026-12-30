/// 网易云 weapi 参数加密 —— 旧版 netease_crypto.leno 的移植。
///
/// 算法（两轮 AES-128-CBC + 一轮教科书 RSA）：
///   明文 JSON
///     → ① base64( AES128CBC(json, KEY_ONE) )
///     → ② base64( AES128CBC(①的结果字符串, KEY_TWO) )   = params
///   密钥：
///     → RSA(KEY_TWO) = 1024 位模幂（e=65537）→ 256 个十六进制字符 = encSecKey
///
/// 要点（旧版实测沉淀，别丢）：
///   ① KEY_TWO 固定成常量也成立 —— 服务端只要求 encSecKey 能解出你实际用的密钥；
///   ② form 体里 base64 必须转义 '+' '/' '='，否则 '+' 被当空格读 ⇒ 解密失败
///      （响应 0 字节、不报错，最容易被误判成"接口挂了"）。
///
/// 金标向量（test/crypto/netease_weapi_test.dart 逐字节校验）：
///   json = {"a":1}
///   ①        = U7nqija8yGUt9t6SPGXNjQ==
///   params   = YAwRl+G2bY1p+OPVaNP5X8s9Uhpi3XTuYj7MQLpJqic=
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show md5;
import 'package:pointycastle/export.dart';

import 'crypto_math.dart';

const String kWeapiIv = '0102030405060708';
const String kWeapiKeyOne = '0CoJUm6Qyw8W8jud';
const String kWeapiKeyTwo = 'xYz9Kq2LmN8pR4sT';
const int kWeapiPubExp = 65537;

/// 网易客户端内置的 1024 位 RSA 模数（公开值，官方客户端里就是明文常量）。
const String kWeapiModulusHex =
    'e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7';

/// 一轮 AES-128-CBC（PKCS7）+ base64。key/iv 均为 ASCII 字符串。
String aesOnce(String text, String key, {String iv = kWeapiIv}) {
  final cipher = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()));
  cipher.init(
    true,
    PaddedBlockCipherParameters(
      ParametersWithIV<KeyParameter>(
        KeyParameter(Uint8List.fromList(utf8.encode(key))),
        Uint8List.fromList(utf8.encode(iv)),
      ),
      null,
    ),
  );
  final plain = Uint8List.fromList(utf8.encode(text));
  return base64.encode(cipher.process(plain));
}

/// 明文 JSON → params（两轮 AES）。
String weapiParams(String json) =>
    aesOnce(aesOnce(json, kWeapiKeyOne), kWeapiKeyTwo);

String reverse(String s) => String.fromCharCodes(s.codeUnits.reversed);

/// 密钥 → encSecKey：先整体反转字符串，再当大整数做教科书 RSA（对齐官方语义）。
String rsaEncrypt(String key) {
  final m = hex2int(bytes2hex(utf8.encode(reverse(key))));
  final c = powMod(m, BigInt.from(kWeapiPubExp), hex2int(kWeapiModulusHex));
  return int2hex(c).padLeft(256, '0');
}

/// form 体里 base64 转义：'+' → %2B、'/' → %2F、'=' → %3D。
String urlsafeB64Form(String s) => s
    .replaceAll('+', '%2B')
    .replaceAll('/', '%2F')
    .replaceAll('=', '%3D');

/// 明文 JSON → POST form 体（"params=...&encSecKey=..."）。
String weapiBody(String json) {
  return 'params=${urlsafeB64Form(weapiParams(json))}'
      '&encSecKey=${rsaEncrypt(kWeapiKeyTwo)}';
}

/// MD5 十六进制（酷我歌词 / QIMEI 签名共用）。
String md5hex(String s) => md5.convert(utf8.encode(s)).toString();
