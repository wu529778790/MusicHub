import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/heuristics.dart';
import 'package:musichub/core/song.dart';

void main() {
  group('parseDurationSeconds', () {
    test('秒数字符串', () {
      expect(parseDurationSeconds('225'), 225);
    });
    test('mm:ss', () {
      expect(parseDurationSeconds('03:45'), 225);
    });
    test('h:mm:ss', () {
      expect(parseDurationSeconds('1:03:45'), 3825);
    });
    test('空/坏值返回 0（不判）', () {
      expect(parseDurationSeconds(''), 0);
      expect(parseDurationSeconds('abc'), 0);
    });
  });

  group('isTrialClip 试听片段判据', () {
    test('码率过低的 mp3 判为试听', () {
      // 60s * 5500 = 330000，329999 < 阈值
      expect(
        isTrialClip(durationSeconds: 200, bytes: 500000, ext: 'mp3'),
        isTrue,
      );
    });
    test('正常 mp3 不误伤', () {
      // 200s * 128kbps ≈ 3.2MB
      expect(
        isTrialClip(durationSeconds: 200, bytes: 3200000, ext: 'mp3'),
        isFalse,
      );
    });
    test('无损阈值更高：低码率 flac 也判', () {
      expect(
        isTrialClip(durationSeconds: 200, bytes: 3000000, ext: 'flac'),
        isTrue, // 15000 B/s < 20000
      );
      expect(
        isTrialClip(durationSeconds: 200, bytes: 5000000, ext: 'flac'),
        isFalse, // 25000 B/s ≥ 20000
      );
    });
    test('短歌不判（宁可不杀）', () {
      expect(
        isTrialClip(durationSeconds: 59, bytes: 1000, ext: 'mp3'),
        isFalse,
      );
    });
    test('体积未知不判', () {
      expect(
        isTrialClip(durationSeconds: 200, bytes: 0, ext: 'mp3'),
        isFalse,
      );
    });
  });

  group('keepDownloadable', () {
    test('无体积与试听片段不入表', () {
      final rows = [
        const Song(id: '1', bytes: 3200000, duration: '03:45', ext: 'mp3'),
        const Song(id: '2'), // 无体积
        const Song(id: '3', bytes: 500000, duration: '03:45', ext: 'mp3'), // 试听
      ];
      final kept = keepDownloadable(rows);
      expect(kept.map((s) => s.id), ['1']);
    });
  });

  group('isCompleteFileSize', () {
    test('声明体积与实测差几百字节（四舍五入误差）视为完整', () {
      expect(isCompleteFileSize(55397039, 55396270), isTrue);
      expect(isCompleteFileSize(1048576 + 16384, 1048576), isTrue);
    });
    test('半成品/明显不符不算完整；声明未知则非空即可', () {
      expect(isCompleteFileSize(200000, 1048576), isFalse);
      expect(isCompleteFileSize(0, 1048576), isFalse);
      expect(isCompleteFileSize(123, 0), isTrue);
    });
  });

  group('formatDurationText', () {
    test('纯秒数格式化为 m:ss', () {
      expect(formatDurationText('228'), '3:48');
      expect(formatDurationText('269'), '4:29');
      expect(formatDurationText('59'), '0:59');
      expect(formatDurationText('600'), '10:00');
    });
    test('已是 mm:ss / 空串 / 无法解析原样返回', () {
      expect(formatDurationText('03:45'), '03:45');
      expect(formatDurationText(''), '');
      expect(formatDurationText('--'), '--');
    });
  });
}
