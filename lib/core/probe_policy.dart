/// 探测熔断 —— 旧版 probe_policy.leno 的 Dart 移植（纯逻辑，不联网 ⇒ 可离线测）。
///
/// 背景：阶段 B 逐首补第三方直链时，若某个第三方接口挂起，每首都会吃满超时，
/// 直到预算耗尽才收手 ⇒ 整批搜索变慢且几乎无结果。策略按源统计"连续疑似超时"
/// （单次耗时 ≥ 该行超时的 90%），同一源连续达到阈值就跳过本批剩余的同源行；
/// 别的源照常探测。只作用于当前这一批，不持久化。
library;

class ProbeState {
  String slowSrc = '';
  int slowStreak = 0;
  String skipSrc = '';
}

/// 一次探测结束后登记耗时；同一源连续超时达到 [maxStreak] 次 ⇒ 本批跳过该源。
ProbeState noteSlow(ProbeState st, String src, int costMs, int timeoutMs,
    int maxStreak) {
  final threshold = (timeoutMs * 9) ~/ 10;
  if (threshold > 0 && costMs >= threshold) {
    if (st.slowSrc == src) {
      st.slowStreak += 1;
    } else {
      st.slowSrc = src;
      st.slowStreak = 1;
    }
    if (st.slowStreak >= maxStreak) {
      st.skipSrc = src;
    }
  } else {
    st.slowSrc = '';
    st.slowStreak = 0;
    if (st.skipSrc == src) {
      st.skipSrc = '';
    }
  }
  return st;
}

bool shouldSkipSource(ProbeState st, String src) {
  return st.skipSrc != '' && st.skipSrc == src;
}
