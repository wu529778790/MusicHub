import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/probe_policy.dart';

void main() {
  group('probe_policy（legacy probe_policy.leno 口径）', () {
    test('单次耗时 ≥ 90% 超时 ⇒ 计入连续慢', () {
      final st = ProbeState();
      noteSlow(st, 'tp', 900, 1000, 3);
      expect(st.slowSrc, 'tp');
      expect(st.slowStreak, 1);
      expect(shouldSkipSource(st, 'tp'), isFalse);
    });

    test('同一源连续达到 maxStreak ⇒ 熔断跳过该源', () {
      final st = ProbeState();
      noteSlow(st, 'tp', 950, 1000, 3);
      noteSlow(st, 'tp', 990, 1000, 3);
      expect(shouldSkipSource(st, 'tp'), isFalse);
      noteSlow(st, 'tp', 990, 1000, 3);
      expect(st.skipSrc, 'tp');
      expect(shouldSkipSource(st, 'tp'), isTrue);
    });

    test('快探测清零连续计数，并解除同源熔断', () {
      final st = ProbeState();
      noteSlow(st, 'tp', 990, 1000, 2);
      noteSlow(st, 'tp', 990, 1000, 2);
      expect(shouldSkipSource(st, 'tp'), isTrue);
      noteSlow(st, 'tp', 10, 1000, 2); // 快 ⇒ 清零 + 解除
      expect(st.slowStreak, 0);
      expect(shouldSkipSource(st, 'tp'), isFalse);
    });

    test('换源重置连续计数', () {
      final st = ProbeState();
      noteSlow(st, 'a', 990, 1000, 3);
      noteSlow(st, 'b', 990, 1000, 3);
      expect(st.slowSrc, 'b');
      expect(st.slowStreak, 1);
    });

    test('阈值 0（超时 0）不判慢', () {
      final st = ProbeState();
      noteSlow(st, 'tp', 5000, 0, 3);
      expect(st.slowStreak, 0);
      expect(shouldSkipSource(st, 'tp'), isFalse);
    });
  });
}
