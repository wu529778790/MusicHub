/// 搜索引擎 —— 旧版 dl_engine 阶段 A/B（搜索 → 探测 → 过滤）的 Dart 移植。
///
/// 口径：
///   · 阶段 A 并发跑全部源，每源独立超时（searchTimeoutMs）；异常按源收集成错误块，
///     不影响别的源（旧版"一个源挂了整批空"的教训）。
///   · 阶段 B 只对 canProbe 的源、缺直链/缺体积（或 probeAlways）的行探测；
///     8 路并发，单行超时取 min(probeTimeoutMs, 剩余总预算) 逐行夹紧；
///     同一源连续疑似超时达到阈值即熔断本批剩余同源行（probe_policy 口径）。
///   · 收尾 keepDownloadable 过滤：没体积（= 拿不到直链）与试听片段不入表。
library;

import 'package:flutter/foundation.dart';

import 'heuristics.dart';
import 'probe_policy.dart';
import 'song.dart';
import 'sources/http_session.dart';
import 'sources/registry.dart';

/// 一个源的搜索结果块（UI 按块分组渲染：源名 + 阶段/错误 + 行列表）。
class SourceBlock {
  final MusicSource source;
  String phase; // searching | probing | done | error
  String error;
  List<Song> rows;
  int probed = 0; // 阶段 B 已探完条数（进度显示用）

  SourceBlock(this.source)
      : phase = 'searching',
        error = '',
        rows = const [];

  bool get isDone => phase == 'done' || phase == 'error';
}

class _ProbeTask {
  final SourceBlock block;
  final int index;
  _ProbeTask(this.block, this.index);
}

class SearchEngine extends ChangeNotifier {
  SearchEngine({HttpSession? session, List<MusicSource>? sources})
      : session = session ?? HttpSession(),
        sources = sources ?? allSources();

  final HttpSession session;
  final List<MusicSource> sources;

  /// 阶段 B 并发度（legacy probe_policy 同款 8 路）。
  int probeConcurrency = 8;

  /// 同一源连续疑似超时多少次即熔断（本批跳过该源）。
  int probeMaxSlowStreak = 3;

  /// 阶段 B 总预算；单行超时被夹紧到"剩余预算"，保证整批有界。
  Duration probeBudget = const Duration(seconds: 15);

  List<SourceBlock> blocks = [];
  bool searching = false;
  String keyword = '';
  int _runId = 0;

  /// 新一轮搜索会作废上一轮（旧轮 worker 看到 runId 不匹配即退出）。
  Future<void> query(String kw, {int limit = 20}) async {
    final run = ++_runId;
    keyword = kw;
    searching = true;
    blocks = [for (final s in sources) SourceBlock(s)];
    notifyListeners();

    // ===== 阶段 A：并发搜索，每源独立超时 =====
    await Future.wait(blocks.map((b) async {
      try {
        final rows = await b.source
            .search(session, kw, limit)
            .timeout(Duration(milliseconds: b.source.searchTimeoutMs));
        if (run != _runId) return;
        b.rows = rows;
        b.phase = b.source.canProbe ? 'probing' : 'done';
      } catch (e) {
        if (run != _runId) return;
        b.phase = 'error';
        b.error = _errMsg(e);
        b.rows = const [];
      }
      if (run == _runId) notifyListeners();
    }));
    if (run != _runId) return;

    // ===== 阶段 B：并发探测（补直链/体积）=====
    await _probeAll(run);
    if (run != _runId) return;

    // ===== 收尾：只留可下载的行 =====
    for (final b in blocks) {
      if (b.phase == 'probing') b.phase = 'done';
      b.rows = keepDownloadable(b.rows);
    }
    searching = false;
    notifyListeners();
  }

  Future<void> _probeAll(int run) async {
    final tasks = <_ProbeTask>[];
    for (final b in blocks) {
      if (!b.source.canProbe) continue;
      for (var i = 0; i < b.rows.length; i++) {
        final r = b.rows[i];
        if (!r.hasUrl || !r.hasSize || b.source.probeAlways) {
          tasks.add(_ProbeTask(b, i));
        }
      }
    }
    if (tasks.isEmpty) return;

    final state = ProbeState();
    final deadline = DateTime.now().add(probeBudget);
    var next = 0;

    Future<void> worker() async {
      while (run == _runId) {
        final i = next++;
        if (i >= tasks.length) return;
        final t = tasks[i];
        final src = t.block.source;
        if (shouldSkipSource(state, src.id)) continue; // 熔断：本批跳过该源
        var remainMs = deadline.difference(DateTime.now()).inMilliseconds;
        if (remainMs <= 0) continue; // 预算耗尽：剩余行保持原样（收尾会被过滤）
        if (src.probeTimeoutMs < remainMs) remainMs = src.probeTimeoutMs;

        final sw = Stopwatch()..start();
        try {
          final out = await src
              .probe(session, t.block.rows[t.index])
              .timeout(Duration(milliseconds: remainMs < 1 ? 1 : remainMs));
          sw.stop();
          if (run != _runId) return;
          t.block.rows[t.index] = out;
        } catch (_) {
          sw.stop();
        }
        noteSlow(state, src.id, sw.elapsedMilliseconds, remainMs,
            probeMaxSlowStreak);
        t.block.probed += 1;
        notifyListeners();
      }
    }

    await Future.wait(
        [for (var i = 0; i < probeConcurrency; i++) worker()]);
  }

  static String _errMsg(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    return s.isEmpty ? '未知错误' : s;
  }
}
