import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/search_engine.dart';
import 'package:musichub/core/song.dart';
import 'package:musichub/core/sources/http_session.dart';
import 'package:musichub/core/sources/registry.dart';

/// 离线假源：search/probe 全部走注入的闭包，不联网。
class FakeSource extends MusicSource {
  @override
  final String id;
  @override
  final String name;
  @override
  final String desc;
  @override
  final bool canProbe;
  @override
  final bool probeAlways;
  @override
  final int searchTimeoutMs;
  @override
  final int probeTimeoutMs;

  final Future<List<Song>> Function(String kw, int limit) onSearch;
  final Future<Song> Function(HttpSession c, Song row)? onProbe;

  FakeSource({
    required this.id,
    this.canProbe = false,
    this.probeAlways = false,
    this.searchTimeoutMs = 5000,
    this.probeTimeoutMs = 5000,
    Future<List<Song>> Function(String, int)? search,
    Future<Song> Function(HttpSession, Song)? probe,
  })  : name = '源$id',
        desc = '',
        onSearch = search ?? ((kw, limit) async => <Song>[]),
        onProbe = probe;

  @override
  Future<List<Song>> search(HttpSession c, String keyword, int limit) =>
      onSearch(keyword, limit);

  @override
  Future<Song> probe(HttpSession c, Song row) =>
      onProbe?.call(c, row) ?? Future.value(row);

  @override
  Future<String> direct(HttpSession c, String songId) async => '';

  @override
  Future<String> cover(HttpSession c, Song job) async => '';

  @override
  Future<String> lyric(HttpSession c, Song job, String mode) async => '';
}

Song row(String id, {String url = '', int bytes = 0}) => Song(
      id: id,
      name: '歌$id',
      artist: '手',
      ext: 'mp3',
      url: url,
      bytes: bytes,
    );

void main() {
  test('阶段 A + B 正常流：probe 补体积后入表', () async {
    final full = FakeSource(
      id: 'full',
      search: (kw, limit) async => [row('1', url: 'https://x/1.mp3', bytes: 100)],
    );
    final needProbe = FakeSource(
      id: 'np',
      canProbe: true,
      search: (kw, limit) async => [row('2')],
      probe: (c, r) async => r.copyWith(url: 'https://x/2.mp3', bytes: 200),
    );
    final eng = SearchEngine(
      session: HttpSession(),
      sources: [full, needProbe],
    );
    await eng.query('晴天');

    expect(eng.searching, isFalse);
    final fullBlock = eng.blocks.firstWhere((b) => b.source.id == 'full');
    expect(fullBlock.phase, 'done');
    expect(fullBlock.rows, hasLength(1)); // 自带直链+体积，不探

    final npBlock = eng.blocks.firstWhere((b) => b.source.id == 'np');
    expect(npBlock.phase, 'done');
    expect(npBlock.rows, hasLength(1));
    expect(npBlock.rows.first.bytes, 200);
    expect(npBlock.rows.first.url, 'https://x/2.mp3');
  });

  test('搜索超时/抛错的源只标记该块错误，别的源照常', () async {
    final slow = FakeSource(
      id: 'slow',
      searchTimeoutMs: 30,
      search: (kw, limit) async {
        await Future.delayed(const Duration(milliseconds: 200));
        return <Song>[];
      },
    );
    final broken = FakeSource(
      id: 'broken',
      search: (kw, limit) async => throw Exception('接口炸了'),
    );
    final ok = FakeSource(
      id: 'ok',
      search: (kw, limit) async => [row('9', url: 'https://x/9.mp3', bytes: 1)],
    );
    final eng = SearchEngine(
      session: HttpSession(),
      sources: [slow, broken, ok],
    );
    await eng.query('x');

    final slowBlock = eng.blocks.firstWhere((b) => b.source.id == 'slow');
    expect(slowBlock.phase, 'error');
    expect(slowBlock.rows, isEmpty);

    final brokenBlock = eng.blocks.firstWhere((b) => b.source.id == 'broken');
    expect(brokenBlock.phase, 'error');
    expect(brokenBlock.error, contains('接口炸了'));

    final okBlock = eng.blocks.firstWhere((b) => b.source.id == 'ok');
    expect(okBlock.phase, 'done');
    expect(okBlock.rows, hasLength(1));
  });

  test('probe 全慢 ⇒ 连续超时熔断，行被 keepDownloadable 过滤', () async {
    final src = FakeSource(
      id: 'hang',
      canProbe: true,
      probeTimeoutMs: 40,
      search: (kw, limit) async =>
          [for (var i = 0; i < 12; i++) row('$i')],
      probe: (c, r) async {
        await Future.delayed(const Duration(milliseconds: 80)); // > 90% 超时
        return r;
      },
    );
    final eng = SearchEngine(
      session: HttpSession(),
      sources: [src],
    );
    final watch = Stopwatch()..start();
    await eng.query('x');
    watch.stop();

    final b = eng.blocks.single;
    expect(b.phase, 'done');
    expect(b.rows, isEmpty); // 全没体积 ⇒ 过滤
    expect(watch.elapsedMilliseconds, lessThan(10000));
  });

  test('probe 预算夹紧：总耗时受 probeBudget 约束', () async {
    final src = FakeSource(
      id: 'hang2',
      canProbe: true,
      probeTimeoutMs: 10000, // 单行超时很大，靠预算夹紧
      search: (kw, limit) async =>
          [for (var i = 0; i < 24; i++) row('$i')],
      probe: (c, r) async {
        await Future.delayed(const Duration(seconds: 5));
        return r.copyWith(bytes: 1);
      },
    );
    final eng = SearchEngine(session: HttpSession(), sources: [src])
      ..probeBudget = const Duration(milliseconds: 300);
    final watch = Stopwatch()..start();
    await eng.query('x');
    watch.stop();

    expect(watch.elapsedMilliseconds, lessThan(3000));
    expect(eng.blocks.single.rows, isEmpty); // 预算耗尽 ⇒ 全部过滤
  });

  test('probeAlways：已有体积也再探（网易升无损语义）', () async {
    var probed = 0;
    final src = FakeSource(
      id: 'always',
      canProbe: true,
      probeAlways: true,
      search: (kw, limit) async =>
          [row('1', url: 'https://x/1.mp3', bytes: 100)],
      probe: (c, r) async {
        probed++;
        return r.copyWith(bytes: 999);
      },
    );
    final eng = SearchEngine(session: HttpSession(), sources: [src]);
    await eng.query('x');

    expect(probed, 1);
    expect(eng.blocks.single.rows.first.bytes, 999);
  });

  test('新一轮 query 作废上一轮（runId），结果以最后一轮为准', () async {
    final seen = <String>[];
    final src = FakeSource(
      id: 's',
      search: (kw, limit) async {
        seen.add(kw);
        await Future.delayed(const Duration(milliseconds: 30));
        return [row('1', url: 'https://x/1.mp3', bytes: 1)];
      },
    );
    final eng = SearchEngine(session: HttpSession(), sources: [src]);
    final first = eng.query('第一轮');
    await eng.query('第二轮');
    await first;

    expect(seen, ['第一轮', '第二轮']);
    expect(eng.keyword, '第二轮');
    expect(eng.searching, isFalse);
    expect(eng.blocks.single.rows, hasLength(1));
  });

  test('逐行就绪：慢探测不挡已就绪行，探测一行出一行', () async {
    final rows = [row('1'), row('2')];
    final eng1 = FakeSource(
      id: 'p',
      canProbe: true,
      search: (kw, limit) async => rows,
      probe: (c, r) async {
        if (r.id == '1') {
          return r.copyWith(url: 'https://x/1.mp3', bytes: 100);
        }
        await Future.delayed(const Duration(milliseconds: 200));
        return r.copyWith(url: 'https://x/2.mp3', bytes: 200);
      },
    );
    final eng = SearchEngine(session: HttpSession(), sources: [eng1])
      ..probeConcurrency = 2;
    final fut = eng.query('x');
    await Future.delayed(const Duration(milliseconds: 80));
    final b = eng.blocks.single;
    expect(eng.searching, isTrue);
    expect(b.phase, 'probing');
    expect(b.readyRows.map((e) => e.id), ['1']); // 先就绪的先出
    expect(b.rows, hasLength(2)); // 全量结果未定稿前仍保留
    await fut;
    expect(b.readyRows.map((e) => e.id).toSet(), {'1', '2'});
    expect(b.rows, hasLength(2));
    expect(b.pending, 0);
  });

  test('流水线：一个源搜索很慢，不阻塞另一个源的探测与就绪', () async {
    final slow = FakeSource(
      id: 'slow-search',
      search: (kw, limit) async {
        await Future.delayed(const Duration(milliseconds: 300));
        return <Song>[];
      },
    );
    final fast = FakeSource(
      id: 'fast',
      canProbe: true,
      search: (kw, limit) async => [row('fast1')],
      probe: (c, r) async =>
          r.copyWith(url: 'https://x/f.mp3', bytes: 100),
    );
    final eng = SearchEngine(session: HttpSession(), sources: [slow, fast]);
    final fut = eng.query('x');
    await Future.delayed(const Duration(milliseconds: 120));
    final fastBlock = eng.blocks.firstWhere((b) => b.source.id == 'fast');
    expect(fastBlock.readyRows, hasLength(1));
    expect(fastBlock.phase, 'done');
    expect(eng.searching, isTrue); // 慢源还在搜
    await fut;
    expect(eng.searching, isFalse);
  });

  test('probeAlways 探测失败时保留原可播行（网易 320k 兜底）', () async {
    final src = FakeSource(
      id: 'n',
      canProbe: true,
      probeAlways: true,
      search: (kw, limit) async =>
          [row('1', url: 'https://x/1.mp3', bytes: 100)],
      probe: (c, r) async {
        await Future.delayed(const Duration(milliseconds: 150));
        throw Exception('第三方挂了');
      },
    );
    final eng = SearchEngine(session: HttpSession(), sources: [src]);
    final fut = eng.query('x');
    await Future.delayed(const Duration(milliseconds: 60));
    // 探测还没结束前先不出（避免一会儿 MP3 一会儿 FLAC 的跳变）
    expect(eng.blocks.single.readyRows, isEmpty);
    await fut;
    expect(eng.blocks.single.phase, 'done');
    expect(eng.blocks.single.rows, hasLength(1));
    expect(eng.blocks.single.readyRows, hasLength(1));
  });

  test('空态分类：无结果 / 部分失败 / 全失败', () {
    SourceBlock b(String id, String phase) =>
        SourceBlock(FakeSource(id: id))..phase = phase;

    expect(
      classifySearchOutcome([b('a', 'done'), b('b', 'done')],
          searching: false, hasResults: false),
      SearchOutcome.empty,
    );
    expect(
      classifySearchOutcome([b('a', 'done'), b('b', 'error')],
          searching: false, hasResults: false),
      SearchOutcome.partialFailure,
    );
    expect(
      classifySearchOutcome([b('a', 'error'), b('b', 'error')],
          searching: false, hasResults: false),
      SearchOutcome.allFailed,
    );
    expect(
      classifySearchOutcome([b('a', 'error')],
          searching: true, hasResults: false),
      SearchOutcome.loading,
    );
    expect(
      classifySearchOutcome([b('a', 'done')],
          searching: true, hasResults: true),
      SearchOutcome.results,
    );
  });

  test('allReady 按就绪先后发射：慢源不把快源结果压在下面', () async {
    final slow = FakeSource(
      id: 'slow',
      search: (kw, limit) async {
        await Future.delayed(const Duration(milliseconds: 250));
        return [row('slow1', url: 'https://x/s.mp3', bytes: 100)];
      },
    );
    final fast = FakeSource(
      id: 'fast',
      search: (kw, limit) async =>
          [row('fast1', url: 'https://x/f.mp3', bytes: 100)],
    );
    final eng = SearchEngine(session: HttpSession(), sources: [slow, fast]);
    final fut = eng.query('x');
    await Future.delayed(const Duration(milliseconds: 80));
    expect(eng.allReady.map((e) => e.id), ['fast1']);
    await fut;
    expect(eng.allReady.map((e) => e.id), ['fast1', 'slow1']);
  });

  test('零结果无报错 + 探测离线 ⇒ offline；在线或源报错 ⇒ 不算离线', () async {
    Future<bool> offline() async => true;
    Future<bool> online() async => false;
    final empty = FakeSource(id: 'e', search: (kw, limit) async => <Song>[]);

    final eng1 = SearchEngine(session: HttpSession(),
        sources: [empty], offlineProbe: offline);
    await eng1.query('x');
    expect(eng1.offline, isTrue);

    final eng2 = SearchEngine(session: HttpSession(),
        sources: [empty], offlineProbe: online);
    await eng2.query('x');
    expect(eng2.offline, isFalse);

    // 有源报错 + 零结果也要探测：断网时有的源抛错、有的源返回空
    var probed = 0;
    final broken = FakeSource(
        id: 'b', search: (kw, limit) async => throw Exception('接口炸了'));
    final eng3 = SearchEngine(
        session: HttpSession(),
        sources: [broken],
        offlineProbe: () async {
          probed++;
          return true;
        });
    await eng3.query('x');
    expect(eng3.offline, isTrue);
    expect(probed, 1);

    // 探测可达（在线）⇒ 保留源各自的报错/空结论，不误报断网
    final eng4 = SearchEngine(session: HttpSession(),
        sources: [broken], offlineProbe: online);
    await eng4.query('x');
    expect(eng4.offline, isFalse);
    expect(eng4.blocks.single.phase, 'error');
  });
}
