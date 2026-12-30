/// 酷我官方接口的 DES 变体（encryptquery）—— 旧版 kuwo_des.leno 的逐位移植。
///
/// 这不是标准 DES —— 是酷我用的"小端位序"变体，两点与标准 DES 不同：
///   ① 密钥按小端解释（little-endian 合成 64 位），位序整体镜像；
///   ② E 与 PC2 两张表的 -1 位恰好落在每个字节的高 2 位 ⇒ 中间值 R 的每个字节
///      都 ≤ 0x3F，sbox 可直接用"字节值"当下标（行数只有 64 也不会越界）。
///
/// 金标向量（改实现后必须逐字节一致，见 test/crypto/kuwo_des_test.dart）：
///   "A"               → lRB6F4cFq24=
///   "ABCDEFG"         → c728gu5BkTk=
///   "ABCDEFGH"        → oPA67H8m9vRqY0iIU+Qd0Q==
///   "0123456789abcdef" → dH2+2xud1kpIPHpNmEyB+2pjSIhT5B3R
library;

import 'dart:convert';
import 'dart:typed_data';

const String kKuwoDesKey = 'ylzsxkwm';

final BigInt _mask32 = BigInt.from(0xFFFFFFFF);
final BigInt _mask64 = BigInt.from(0xFFFFFFFFFFFFFFFF);

// 每轮循环左移位数
const List<int> _rotls = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1];
// _rotmask[1] / _rotmask[2]（下标 0 不用）
const List<int> _rotmask = [0, 0x100001, 0x300003];

// 32 位半块扩展到 48 位（-1 = 该位丢弃）
const List<int> _e = [
  31, 0, 1, 2, 3, 4, -1, -1, 3, 4, 5, 6, 7, 8, -1, -1, //
  7, 8, 9, 10, 11, 12, -1, -1, 11, 12, 13, 14, 15, 16, -1, -1,
  15, 16, 17, 18, 19, 20, -1, -1, 19, 20, 21, 22, 23, 24, -1, -1,
  23, 24, 25, 26, 27, 28, -1, -1, 27, 28, 29, 30, 31, 30, -1, -1,
];

const List<int> _ip1 = [
  39, 7, 47, 15, 55, 23, 63, 31, 38, 6, 46, 14, 54, 22, 62, 30, //
  37, 5, 45, 13, 53, 21, 61, 29, 36, 4, 44, 12, 52, 20, 60, 28,
  35, 3, 43, 11, 51, 19, 59, 27, 34, 2, 42, 10, 50, 18, 58, 26,
  33, 1, 41, 9, 49, 17, 57, 25, 32, 0, 40, 8, 48, 16, 56, 24,
];

const List<int> _ip2 = [
  57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3, //
  61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7,
  56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2,
  60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14, 6,
];

const List<int> _pbox = [
  15, 6, 19, 20, 28, 11, 27, 16, 0, 14, 22, 25, 4, 17, 30, 9, //
  1, 7, 23, 13, 31, 26, 2, 8, 18, 12, 29, 5, 21, 10, 3, 24,
];

const List<int> _pc1 = [
  56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1, //
  58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35, 62, 54, 46, 38,
  30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 60, 52, 44, 36,
  28, 20, 12, 4, 27, 19, 11, 3,
];

const List<int> _pc2 = [
  13, 16, 10, 23, 0, 4, -1, -1, 2, 27, 14, 5, 20, 9, -1, -1, //
  22, 18, 11, 3, 25, 7, -1, -1, 15, 6, 26, 19, 12, 1, -1, -1,
  40, 51, 30, 36, 46, 54, -1, -1, 29, 39, 50, 44, 32, 47, -1, -1,
  43, 48, 38, 55, 33, 52, -1, -1, 45, 41, 49, 35, 28, 31, -1, -1,
];

const List<List<int>> _sbox = [
  [14,4,3,15,2,13,5,3,13,14,6,9,11,2,0,5,4,1,10,12,15,6,9,10,1,8,12,7,8,11,7,0,0,15,10,5,14,4,9,10,7,8,12,3,13,1,3,6,15,12,6,11,2,9,5,0,4,2,11,14,1,7,8,13],
  [15,0,9,5,6,10,12,9,8,7,2,12,3,13,5,2,1,14,7,8,11,4,0,3,14,11,13,6,4,1,10,15,3,13,12,11,15,3,6,0,4,10,1,7,8,4,11,14,13,8,0,6,2,15,9,5,7,1,10,12,14,2,5,9],
  [10,13,1,11,6,8,11,5,9,4,12,2,15,3,2,14,0,6,13,1,3,15,4,10,14,9,7,12,5,0,8,7,13,1,2,4,3,6,12,11,0,13,5,14,6,8,15,2,7,10,8,15,4,9,11,5,9,0,14,3,10,7,1,12],
  [7,10,1,15,0,12,11,5,14,9,8,3,9,7,4,8,13,6,2,1,6,11,12,2,3,0,5,14,10,13,15,4,13,3,4,9,6,10,1,12,11,0,2,5,0,13,14,2,8,15,7,4,15,1,10,7,5,6,12,11,3,8,9,14],
  [2,4,8,15,7,10,13,6,4,1,3,12,11,7,14,0,12,2,5,9,10,13,0,3,1,11,15,5,6,8,9,14,14,11,5,6,4,1,3,10,2,12,15,0,13,2,8,5,11,8,0,15,7,14,9,4,12,7,10,9,1,13,6,3],
  [12,9,0,7,9,2,14,1,10,15,3,4,6,12,5,11,1,14,13,0,2,8,7,13,15,5,4,10,8,3,11,6,10,4,6,11,7,9,0,6,4,2,13,1,9,15,3,8,15,3,1,14,12,5,11,0,2,12,14,7,5,10,8,13],
  [4,1,3,10,15,12,5,0,2,11,9,6,8,7,6,9,11,4,12,15,0,3,10,5,14,13,7,8,13,14,1,2,13,6,14,9,4,1,2,14,11,13,5,0,1,10,8,3,0,11,3,5,9,4,15,2,7,8,12,15,10,7,6,12],
  [13,7,10,0,6,9,5,15,8,4,3,10,11,14,12,5,2,11,9,6,15,12,0,3,4,1,14,13,1,2,7,8,1,2,12,15,10,4,0,3,13,14,6,9,7,8,9,6,15,1,5,12,3,10,14,5,8,7,11,0,4,13,2,11],
];

/// 位变换：表里第 p 位取自 value 的第 table[p] 位；负数 = 丢弃。
BigInt _shuffle(List<int> table, int bits, BigInt value) {
  var out = BigInt.zero;
  final one = BigInt.one;
  for (var p = 0; p < bits; p++) {
    final src = table[p];
    if (src >= 0) {
      final bit = (value >> src) & one;
      if (bit != BigInt.zero) {
        out |= one << p;
      }
    }
  }
  return out & _mask64;
}

/// 子密钥（mode=0 加密 / 1 解密倒序）。
List<BigInt> _makeSubkeys(BigInt keyint, int mode) {
  final keys = <BigInt>[];
  var cv = _shuffle(_pc1, 56, keyint);
  for (var i = 0; i < 16; i++) {
    final amt = _rotls[i];
    final mask = BigInt.from(_rotmask[amt]);
    // 等价于 u64((cv & mask) << (28-amt)) | ((cv & u64(~mask)) >> amt)
    cv = (((cv & mask) << (28 - amt)) | ((cv & (_mask64 - mask)) >> amt)) & _mask64;
    keys.add(_shuffle(_pc2, 64, cv));
  }
  if (mode == 1) {
    return keys.reversed.toList();
  }
  return keys;
}

BigInt _des64(List<BigInt> keys, BigInt block) {
  final permuted = _shuffle(_ip2, 64, block);
  var halves = [permuted & _mask32, (permuted >> 32) & _mask32];
  for (var i = 0; i < 16; i++) {
    final mixed = _shuffle(_e, 64, halves[1]) ^ keys[i];
    // 8 个字节各查一次 sbox：字节值必然 ≤ 0x3F（文件头注释 ②）
    var bits = 0;
    for (var b = 7; b >= 0; b--) {
      final idx = ((mixed >> (b * 8)) & BigInt.from(0xFF)).toInt();
      bits = (bits << 4) | (_sbox[b][idx] & 15);
    }
    halves = [halves[1], (halves[0] ^ _shuffle(_pbox, 32, BigInt.from(bits))) & _mask32];
  }
  // 对应 Python 的 p_source.reverse() 后 out = (p_source[1] << 32) | p_source[0]
  final pre = (halves[0] << 32) | halves[1];
  return _shuffle(_ip1, 64, pre) & _mask64;
}

/// 主体：mode=0 加密（尾部恒补一块）/ mode=1 解密。
Uint8List cryptBytes(List<int> msg, int mode) {
  final keys = _makeSubkeys(_keyFromString(kKuwoDesKey), mode);
  final out = <int>[];
  final total = msg.length;
  final fullBlocks = total ~/ 8;
  BigInt blockAt(int start, int len) {
    var block = BigInt.zero;
    for (var i = 0; i < len; i++) {
      block |= BigInt.from(msg[start + i] & 0xFF) << (i * 8);
    }
    return block;
  }

  void append(BigInt value) {
    for (var k = 0; k < 8; k++) {
      out.add(((value >> (k * 8)) & BigInt.from(0xFF)).toInt());
    }
  }

  for (var m = 0; m < fullBlocks; m++) {
    append(_des64(keys, blockAt(m * 8, 8)));
  }
  // 尾块：mode=0 时恒补一块；mode=1 只有真有余数才补
  final rem = total % 8;
  if (rem != 0 || mode == 0) {
    append(_des64(keys, blockAt(fullBlocks * 8, rem)));
  }
  return Uint8List.fromList(out);
}

/// 8 字节小端合成密钥（对应 int.from_bytes(key, 'little')）。
BigInt _keyFromString(String key) {
  final bs = utf8.encode(key);
  var value = BigInt.zero;
  for (var i = 0; i < 8 && i < bs.length; i++) {
    value |= BigInt.from(bs[i] & 0xFF) << (i * 8);
  }
  return value & _mask64;
}

/// 对外入口：encryptquery(query) = base64( crypt(utf8(query), mode=0) )。
String encryptQuery(String query) {
  return base64.encode(cryptBytes(utf8.encode(query), 0));
}
