import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/crypto/netease_weapi.dart';

void main() {
  group('netease_weapi 金标向量（旧版 netease_crypto.leno 逐字节校验）', () {
    const json = '{"a":1}';
    test('单轮 AES（KEY_ONE）→ U7nqija8yGUt9t6SPGXNjQ==', () {
      expect(aesOnce(json, kWeapiKeyOne), 'U7nqija8yGUt9t6SPGXNjQ==');
    });
    test('两轮 → params YAwRl+G2bY1p+OPVaNP5X8s9Uhpi3XTuYj7MQLpJqic=', () {
      expect(weapiParams(json), 'YAwRl+G2bY1p+OPVaNP5X8s9Uhpi3XTuYj7MQLpJqic=');
    });
    test('encSecKey 为 256 位十六进制且与旧版一致（前缀锁定）', () {
      final key = rsaEncrypt(kWeapiKeyTwo);
      expect(key.length, 256);
      expect(key.startsWith('140045a002b91307e676d6ffa2aeb6db'), isTrue);
    });
    test('form 体转义 + / =', () {
      final body = weapiBody(json);
      expect(body.startsWith('params='), isTrue);
      expect(body.contains('+'), isFalse);
      expect(body.contains('%2B'), isTrue);
      expect(body.contains('&encSecKey='), isTrue);
    });
  });
}
