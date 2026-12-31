/// 搜索引擎 —— 旧版 dl_engine 阶段 A/B（搜索 → 探测 → 过滤）的 Dart 移植。
///
/// 口径：
///   · 阶段 A 并发跑全部源，每源独立超时（searchTimeoutMs）；异常按源收集成错误块，
///     不影响别的源（旧版"一个源挂了整批空"的教训）。
///   · 阶段 B 只对 canProbe 的源、缺直链/缺体积（或 probeAlways）的行探测；
///     8 路并发，单行超时取 min(probeTimeoutMs, 剩余总预算) 逐行夹紧；
///     同一源连续疑似超时达到阈值即熔断本批剩余同源行（probe_policy 口径）。
///   · 逐行就绪（2026-12-31 起）：源搜索一回来就把已可播的行放进 [SourceBlock.readyRows]
///     并通知 UI；探测每完成一行、可播就立刻追加。不再等整批探测预算结束才整块吐结果。
///     阶段 B 与阶段 A 流水线化：某源搜索完立即入队探测，不等最慢的源。
///   · 收尾 keepDownloadable 过滤：没体积（= 拿不到直链）与试听片段不入表。
library;

import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'heuristics.dart';
import 'probe_policy.dart';
import 'song.dart';
import 'sources/http_session.dart';
import 'sources/registry.dart';

/// 一个源的搜索结果块（UI 按块渲染：就绪行 + 未定稿行的骨架占位）。
class SourceBlock {
  final MusicSource source;
  String phase; // searching | probing | done | error
  String error;

  /// 搜索返回的全部行（探测原地更新；query 结束后只剩 keepDownloadable 的行）。
  List<Song> rows;

  /// 已就绪可播的行（先到先出，只增不减；query 结束后与 [rows] 内容一致）。
  final List<Song> readyRows = [];

  /// 还没定稿的行数（界面骨架占位用；query 结束后恒为 0）。
  int pending = 0;

  /// 搜索接口原始返回条数（空态用来区分"没搜到"和"搜到了但都不可播"）。
  int rawCount = 0;

  int probed = 0; // 阶段 B 已探完条数（进度显示用）

  SourceBlock(this.source)
      : phase = 'searching',
        error = '',
        rows = const [];

  bool get isDone => phase == 'done' || phase == 'error';
}

/// 搜索收尾后的整批状态（空态文案用）。
enum SearchOutcome { loading, results, empty, partialFailure, allFailed }

SearchOutcome classifySearchOutcome(
  List<SourceBlock> blocks, {
  required bool searching,
  required bool hasResults,
}) {
  if (hasResults) return SearchOutcome.results;
  if (searching) return SearchOutcome.loading;
  if (blocks.isNotEmpty && blocks.every((b) => b.phase == 'error')) {
    return SearchOutcome.allFailed;
  }
  if (blocks.any((b) => b.phase == 'error')) {
    return SearchOutcome.partialFailure;
  }
  return SearchOutcome.empty;
}

class _ProbeTask {
  final SourceBlock block;
  final int index;
  _ProbeTask(this.block, this.index);
}

class SearchEngine extends ChangeNotifier {
  SearchEngine(
      {HttpSession? session,
      List<MusicSource>? sources,
      this.offlineProbe})
      : session = session ?? HttpSession(),
        sources = sources ?? allSources();

  final HttpSession session;
  final List<MusicSource> sources;

  /// 网络可达性探测（可注入单测）；默认请求网易首页，失败/超时即视为离线。
  final Future<bool> Function()? offlineProbe;

  /// 阶段 B 并发度（legacy probe_policy 同款 8 路）。
  int probeConcurrency = 8;

  /// 同一源连续疑似超时多少次即熔断（本批跳过该源）。
  int probeMaxSlowStreak = 3;

  /// 阶段 B 总预算；单行超时被夹紧到"剩余预算"，保证整批有界。
  Duration probeBudget = const Duration(seconds: 15);

  List<SourceBlock> blocks = [];

  /// 逐行就绪的全局流（按就绪先后追加，UI 按这个顺序展示，不再受源顺序影响）。
  final List<Song> allReady = [];

  bool searching = false;
  String keyword = '';

  /// 收尾判定：所有源都正常返回了但一条结果都没有，且探测确认网络不可达。
  bool offline = false;
  int _runId = 0;

  /// 新一轮搜索会作废上一轮（旧轮 worker 看到 runId 不匹配即退出）。
  Future<void> query(String kw, {int limit = 20}) async {
    final run = ++_runId;
    keyword = kw;
    searching = true;
    offline = false;
    allReady.clear();
    blocks = [for (final s in sources) SourceBlock(s)..pending = 2];
    notifyListeners();

    final deadline = DateTime.now().add(probeBudget);
    final state = ProbeState();
    final queue = Queue<_ProbeTask>();
    var sourcesSettled = false;
    Completer<void>? wake;

    Completer<void> getWake() => wake ??= Completer<void>();
    void signal() {
      final w = wake;
      wake = null;
      if (w != null && !w.isCompleted) w.complete();
    }

    void push(_ProbeTask t) {
      queue.add(t);
      signal();
    }

    void emit(SourceBlock b, Song row) {
      b.readyRows.add(row);
      allReady.add(row);
    }

    void enqueue(int index, Song row, SourceBlock b) {
      if (b.source.canProbe &&
          (!row.hasUrl || !row.hasSize || b.source.probeAlways)) {
        b.pending += 1;
        push(_ProbeTask(b, index));
      } else if (isPlayableRow(row)) {
        emit(b, row);
      }
    }

    Future<void> worker() async {
      while (run == _runId) {
        if (queue.isEmpty) {
          if (sourcesSettled || DateTime.now().isAfter(deadline)) return;
          await getWake().future;
          continue;
        }
        final t = queue.removeFirst();
        final b = t.block;
        final src = b.source;
        void settleUnready() {
          if (b.pending > 0) b.pending -= 1;
          if (b.pending == 0 && b.phase == 'probing') b.phase = 'done';
        }

        // 熔断：本批跳过该源；原行若本来就可播（probeAlways 兜底）仍放行。
        if (shouldSkipSource(state, src.id)) {
          settleUnready();
          if (isPlayableRow(b.rows[t.index])) emit(b, b.rows[t.index]);
          notifyListeners();
          continue;
        }
        var remainMs = deadline.difference(DateTime.now()).inMilliseconds;
        if (remainMs <= 0) {
          // 预算耗尽：本行保持原样（收尾统一过滤/兜底放行）。
          settleUnready();
          notifyListeners();
          continue;
        }
        if (src.probeTimeoutMs < remainMs) remainMs = src.probeTimeoutMs;

        final sw = Stopwatch()..start();
        var ok = false;
        try {
          final out = await src
              .probe(session, b.rows[t.index])
              .timeout(Duration(milliseconds: remainMs < 1 ? 1 : remainMs));
          sw.stop();
          if (run != _runId) return;
          b.rows[t.index] = out;
          ok = true;
          if (isPlayableRow(out)) emit(b, out);
        } catch (_) {
          sw.stop();
        }
        if (run != _runId) return;
        if (!ok && isPlayableRow(b.rows[t.index])) {
          // 探测失败但原行自带可播信息（网易 320k 兜底）：别把能播的行弄丢。
          emit(b, b.rows[t.index]);
        }
        noteSlow(state, src.id, sw.elapsedMilliseconds, remainMs,
            probeMaxSlowStreak);
        b.probed += 1;
        settleUnready();
        notifyListeners();
      }
    }

    final workers = [for (var i = 0; i < probeConcurrency; i++) worker()];

    // ===== 阶段 A：并发搜索，每源独立超时；完成的源立刻入队探测 =====
    await Future.wait(blocks.map((b) async {
      try {
        final rows = await b.source
            .search(session, kw, limit)
            .timeout(Duration(milliseconds: b.source.searchTimeoutMs));
        if (run != _runId) return;
        b.rows = rows;
        b.rawCount = rows.length;
        b.pending = 0;
        for (var i = 0; i < rows.length; i++) {
          enqueue(i, rows[i], b);
        }
        b.phase = b.pending > 0 ? 'probing' : 'done';
      } catch (e) {
        if (run != _runId) return;
        b.phase = 'error';
        b.error = _errMsg(e);
        b.rows = const [];
        b.pending = 0;
      }
      if (run == _runId) {
        notifyListeners();
        signal();
      }
    }));

    // 所有源都回来了：唤醒等待新任务的 worker，等它们把队列吃完/预算耗尽。
    sourcesSettled = true;
    signal();
    await Future.wait(workers);
    if (run != _runId) return;

    // ===== 收尾：统一过滤，未定稿行兜底放行/丢弃 =====
    for (final b in blocks) {
      final emitted = {for (final r in b.readyRows) '${r.src}/${r.id}'};
      for (final r in b.rows) {
        if (isPlayableRow(r) && emitted.add('${r.src}/${r.id}')) {
          emit(b, r);
        }
      }
      b.rows = keepDownloadable(b.rows);
      b.pending = 0;
      if (b.phase == 'searching' || b.phase == 'probing') b.phase = 'done';
    }
    // 一条都没搜到且没有源报错：大概率是断网（部分源把网络异常吞成空结果）。
    // 做一次轻量可达性探测，确认离线才标记，避免把"真没这首歌"误报成断网。
    final rawTotal = blocks.fold<int>(0, (sum, b) => sum + b.rawCount);
    final noError = blocks.every((b) => b.phase != 'error');
    if (rawTotal == 0 && noError && blocks.isNotEmpty) {
      offline = await _probeOffline();
      if (run != _runId) return;
    }
    searching = false;
    notifyListeners();
  }

  Future<bool> _probeOffline() async {
    try {
      final probe = offlineProbe;
      if (probe != null) return await probe();
      final r = await session.get('https://music.163.com',
          timeout: const Duration(seconds: 3));
      return !r.ok && r.statusCode <= 0;
    } catch (_) {
      return true;
    }
  }

  static String _errMsg(Object e) {
    var s = e.toString();
    if (s.startsWith('Exception: ')) s = s.substring('Exception: '.length);
    return s.isEmpty ? '未知错误' : s;
  }
}
