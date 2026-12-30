import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/sources/http_session.dart';
import 'package:musichub/core/sources/kugou_source.dart';
import 'package:musichub/core/sources/kuwo_source.dart';
import 'package:musichub/core/sources/qq_source.dart';
import 'package:musichub/core/sources/thirdparty.dart';

void main() {
  group('http_session 工具', () {
    test('fmtSize 与旧版口径一致', () {
      expect(fmtSize(0), '');
      expect(fmtSize(1536), '1 KB');
      expect(fmtSize(33659290), '32.10 MB'); // 3365929000 ~/ 1048576 = 3210
    });
    test('parseCellSize 容忍脏值（酷我 MINFO 四种形态）', () {
      expect(parseCellSize('43.64Mb') > 0, isTrue);
      expect(parseCellSize('999.06Kb') > 0, isTrue); // 千字节，别一律当兆算
      expect(parseCellSize('zpMb'), -1); // 臻品假尺寸
      expect(parseCellSize(''), -1);
    });
    test('extFromUrl', () {
      expect(extFromUrl('http://a/x.flac?bitrate\$2000'), 'flac');
      expect(extFromUrl('http://a/x.mflac'), '');
    });
  });

  group('酷我 MINFO', () {
    // 档位顺序不固定（实测同一首歌两种顺序都出现过）⇒ 只有按 size 比大小才稳
    const minfo = 'level:ex,format:flac,size:43.64Mb;level:h,format:mp3,size:7.73Mb';
    const minfoReversed =
        'level:h,format:mp3,size:7.73Mb;level:ex,format:flac,size:43.64Mb';
    test('bestField 取体积最大档（顺序无关）', () {
      expect(bestField(minfo, 'format'), 'flac');
      expect(bestField(minfoReversed, 'format'), 'flac');
    });
    test('bestSizeBytes', () {
      expect(bestSizeBytes(minfo), parseCellSize('43.64Mb'));
    });
    test('normalizeSize 保留单位', () {
      expect(normalizeSize('7.73Mb'), '7.73 MB');
      expect(normalizeSize('999.06Kb'), '999.06 KB');
    });
    test('coverFromShort 120 → 500 档', () {
      expect(coverFromShort('120/s3s94/93/211513640.jpg'),
          'https://img2.kuwo.cn/star/albumcover/500/s3s94/93/211513640.jpg');
    });
    test('audioHeadOk 魔数', () {
      expect(audioHeadOk('fLaCxxx'.codeUnits, true), isTrue);
      expect(audioHeadOk('ID3xxx'.codeUnits, true), isFalse); // 要 flac 时 mp3 不收
      expect(audioHeadOk('ID3xxx'.codeUnits, false), isTrue);
      expect(audioHeadOk('OggSxxx'.codeUnits, false), isTrue);
      expect([0xFF, 0xFB, 0x00, 0x00], isNotNull);
      expect(audioHeadOk([0xFF, 0xFB, 0x00, 0x00], false), isTrue); // mp3 帧同步
    });
    test('rangeTotal', () {
      expect(rangeTotal('bytes 0-63/55397039'), 55397039);
      expect(rangeTotal('bytes 0-63/*'), -1);
    });
    test('extractUrlFromMobi 截断到 \$ 与空格', () {
      const body = 'format=flac\n bitrate=2000\n url=http://kw-er.kuwo.cn/x.flac?bitrate\$2000&format\$flac\n';
      // 旧版闭区间 slice(0, cut-1) = Dart substring(0, cut) ⇒ 保留到 \$ 前（含 '?bitrate'）
      expect(extractUrlFromMobi(body), 'http://kw-er.kuwo.cn/x.flac?bitrate');
    });
    test('playableFormat 挡加密容器', () {
      expect(playableFormat('flac'), isTrue);
      expect(playableFormat('mflac'), isFalse);
    });
  });

  group('酷狗', () {
    const webBody = '{"data":{"lists":['
        '{"FileHash":"AAA111","HQFileHash":"BBB222","SQFileHash":"CCC333",'
        '"ResFileHash":"DDD444","ResFileSize":34200000,'
        '"Image":"http://imge.kugou.com/stdmusic/{size}/20150701/123.jpg"},'
        '{"FileHash":"EEE555","Image":"http://imge.kugou.com/singerhead/x.jpg"}]}}';
    test('parseWebRes：三档 hash 全建索引', () {
      final m = parseWebRes(webBody);
      expect(m['AAA111']?.$1, 'DDD444');
      expect(m['BBB222']?.$2, 34200000);
      expect(m['CCC333']?.$1, 'DDD444');
      expect(m.containsKey('EEE555'), isFalse); // 无 Res 档不进表
    });
    test('parseWebImages：只收 stdmusic 专辑图', () {
      final m = parseWebImages(webBody);
      expect(m['AAA111'], contains('480'));
      expect(m.containsKey('EEE555'), isFalse); // 歌手头像不收
    });
    test('tierOk 档位可下判据', () {
      final s = {'sqhash': 'x', 'sqfilesize': 100, 'pay_type_sq': 0, 'price_sq': 0, 'sqprivilege': 0};
      expect(tierOk(s, 'sqhash', 'sqfilesize', 'pay_type_sq', 'price_sq', 'sqprivilege'), isTrue);
      final paid = {'sqhash': 'x', 'sqfilesize': 100, 'pay_type_sq': 1, 'price_sq': 0, 'sqprivilege': 0};
      expect(tierOk(paid, 'sqhash', 'sqfilesize', 'pay_type_sq', 'price_sq', 'sqprivilege'), isFalse);
    });
  });

  group('QQ', () {
    test('parseId 复合 id', () {
      expect(parseId('0039MnYb0qxYhV#F000'), ('0039MnYb0qxYhV', 'F000'));
      expect(parseId('0039MnYb0qxYhV'), ('0039MnYb0qxYhV', 'M500'));
      expect(parseId('0039MnYb0qxYhV#'), ('0039MnYb0qxYhV', 'M500'));
    });
    test('coverFromAlbum', () {
      expect(coverFromAlbum('002eKUF23aK0Mq'),
          'https://y.gtimg.cn/music/photo_new/T002R500x500M000002eKUF23aK0Mq.jpg');
      expect(coverFromAlbum(''), '');
    });
    test('parseVkeysSearch：免费给 M800、付费留空档', () {
      const body = '{"code":200,"data":['
          '{"mid":"AAA","song":"晴天","singer":"周杰伦","album":"叶惠美",'
          '"interval":"4分29秒","pay":"免费","cover":"http://c/1.jpg"},'
          '{"mid":"BBB","song":"付费歌","singer":"x","album":"y","interval":"3:20","pay":"vip"}]}';
      final rows = parseVkeysSearch(body);
      expect(rows.length, 2);
      expect(rows[0].id, 'AAA#M800');
      expect(rows[0].duration, '${4 * 60 + 29}');
      expect(rows[0].ext, 'mp3');
      expect(rows[1].id, 'BBB#');
      expect(rows[1].ext, '');
    });
  });

  group('第三方聚合解析', () {
    test('sizeTextToBytes 十进制单位', () {
      expect(sizeTextToBytes('52.83MB'), (52.83 * 1048576).round());
      expect(sizeTextToBytes('0'), 0);
    });
    test('parseHaitangw：None 占位不收', () {
      expect(parseHaitangw('{"data":{"url":"http://a/x.mp3"}}'), 'http://a/x.mp3');
      expect(parseHaitangw('{"data":{"url":"None"}}'), '');
    });
    test('parseQqDirect 只收 flac', () {
      const body = '{"data":['
          '{"url":"http://isure6.stream.qqmusic.qq.com/F000.flac?x=1","size":"52.83MB","type":"flac"},'
          '{"url":"http://a/M800.mp3","size":"8.7MB","type":"mp3"}]}';
      final p = parseQqDirect(body);
      expect(p, isNotNull);
      expect(p!.$1, contains('F000.flac'));
      expect(parseQqDirect('{"data":[{"url":"http://a.mp3","type":"mp3"}]}'), isNull);
    });
    test('parseHyw', () {
      const body = '{"code":200,"actualQuality":"320k","data":{"url":"https://fs.kugou.com/x.mp3","size":"10.79MB"}}';
      final p = parseHyw(body);
      expect(p, isNotNull);
      expect(p!.$1, 'https://fs.kugou.com/x.mp3');
      expect(parseHyw('{"code":404}'), isNull);
    });
    test('parseJfjt', () {
      const body = '{"status":200,"data":{"level":"jyeffect","size":"75.62MB","url":"http://m801.music.126.net/x.flac?y=1"}}';
      final p = parseJfjt(body);
      expect(p, isNotNull);
      expect(p!.$3, 'jyeffect');
    });
  });
}
