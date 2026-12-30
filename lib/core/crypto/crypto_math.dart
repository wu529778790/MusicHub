/// 大整数工具 —— 旧版 crypto_math.leno 的移植（与 netease/qq 加密共用）。
///
/// Dart 的 BigInt 是任意精度，1024 位 RSA 模幂直接 `modPow` 即可。
library;

/// 十六进制串 → BigInt（空/坏串返回 0n）。
BigInt hex2int(String hex) {
  final s = hex.trim();
  if (s.isEmpty) return BigInt.zero;
  return BigInt.tryParse(s, radix: 16) ?? BigInt.zero;
}

/// BigInt → 小写十六进制（0 → "0"）。
String int2hex(BigInt v) {
  if (v == BigInt.zero) return '0';
  return v.toRadixString(16);
}

/// 模幂（教科书 RSA 用；负指数不支持）。
BigInt powMod(BigInt base, BigInt exp, BigInt mod) => base.modPow(exp, mod);

/// 字节列表 → 十六进制串。
String bytes2hex(List<int> bytes) {
  final b = StringBuffer();
  for (final x in bytes) {
    b.write(x.toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}
