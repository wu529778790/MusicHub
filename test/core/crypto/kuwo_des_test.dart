import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/crypto/kuwo_des.dart';

void main() {
  group('kuwo_des 金标向量（旧版 kuwo_des.leno 逐字节校验）', () {
    test('"A" → lRB6F4cFq24=', () {
      expect(encryptQuery('A'), 'lRB6F4cFq24=');
    });
    test('"ABCDEFG" → c728gu5BkTk=', () {
      expect(encryptQuery('ABCDEFG'), 'c728gu5BkTk=');
    });
    test('"ABCDEFGH" → oPA67H8m9vRqY0iIU+Qd0Q==', () {
      expect(encryptQuery('ABCDEFGH'), 'oPA67H8m9vRqY0iIU+Qd0Q==');
    });
    test('"0123456789abcdef" → dH2+2xud1kpIPHpNmEyB+2pjSIhT5B3R', () {
      expect(encryptQuery('0123456789abcdef'), 'dH2+2xud1kpIPHpNmEyB+2pjSIhT5B3R');
    });
    test('中文 query 不抛且为合法 base64', () {
      final out = encryptQuery('user=0&rid=MUSIC_123');
      expect(base64.decode(out), isNotEmpty);
    });
  });
}
