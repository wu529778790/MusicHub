import 'dart:convert';
import 'dart:io';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/sources/kuwo_lyric.dart';
import 'package:musichub/core/sources/netease_lyric.dart';

void main() {
  group('kuwo_lyric 纯函数', () {
    test('encryptParams：异或 + base64 + %2B 转义', () {
      final params = encryptParams('user=12345,web,web,web&requester=localhost&req=1&rid=MUSIC_1');
      // 异或密钥 yeelion 循环，base64 后 '+' 被转义
      expect(params.contains('+'), isFalse);
      final bin = base64.decode(params.replaceAll('%2B', '+'));
      final key = utf8.encode('yeelion');
      final plain = utf8.decode([for (var i = 0; i < bin.length; i++) bin[i] ^ key[i % key.length]]);
      expect(plain, 'user=12345,web,web,web&requester=localhost&req=1&rid=MUSIC_1');
    });
    test('decodeLrcxInner：base64 → 异或 → gb18030，不像歌词返回空', () {
      const text = '[00:01.00]你好<0,0>world';
      final raw = gbk.encode(text);
      final key = utf8.encode('yeelion');
      final List<int> mixed = [for (var i = 0; i < raw.length; i++) raw[i] ^ key[i % key.length]];
      expect(decodeLrcxInner(base64.encode(mixed)), text);
      // 无逐字标签 ⇒ 不像歌词 ⇒ 空（退回标准版）
      final plain = gbk.encode('[00:01.00]hello');
      final List<int> mixed2 = [for (var i = 0; i < plain.length; i++) plain[i] ^ key[i % key.length]];
      expect(decodeLrcxInner(base64.encode(mixed2)), '');
    });
    test('filterLrcx 三种模式', () {
      const text = '[00:01.00]原文一\r\n/[00:01.00]<0,0>译文一\r\n[00:02.00]原文二';
      expect(filterLrcx(text, 'both'), text);
      expect(filterLrcx(text, 'orig'), '[00:01.00]原文一\r\n[00:02.00]原文二\r\n');
      // trans 只留译文并剥逐字标签（保留 / 前缀与时间戳，与旧版 strip_angle 口径一致）；
      // 没有译文行 ⇒ 原样返回
      expect(filterLrcx(text, 'trans'), '/[00:01.00]译文一\r\n');
      expect(filterLrcx('[00:01.00]abc', 'trans'), '[00:01.00]abc');
    });
    test('stripTagsText 落盘 .lrc 剥逐字标签', () {
      expect(stripTagsText('[00:12.34]<00:12.34>你<00:12.80>好'),
          '[00:12.34]你好\r\n');
    });
    test('decodeLyricBody：zlib 外皮 + gb18030 正文（离线造样）', () {
      const lrc = '[00:01.00]晴天\n[00:02.00]故事的小黄花';
      final compressed = ZLibEncoder().convert(gbk.encode(lrc));
      final raw = <int>[
        ...utf8.encode('tp=content\r\npath=x\r\nscore=100\r\n\r\n'),
        0x78, 0x9C,
        ...compressed.sublist(2), // 手工还原 78 9C zlib 头
      ];
      expect(decodeLyricBody(raw), lrc);
    });
  });

  group('netease_lyric 纯函数', () {
    test('tagOf 只认时间戳', () {
      expect(tagOf('[00:12.345]你好'), '[00:12.345]');
      expect(tagOf('[ti:晴天]'), '');
      expect(tagOf('你好'), '');
    });
    test('mergeTranslation 译文紧跟原文行', () {
      const lrc = '[00:01.00]原文\n[00:02.00]第二行';
      const trans = '[00:01.00]译文一';
      expect(mergeTranslation(lrc, trans),
          '[00:01.00]原文\r\n[00:01.00]译文一\r\n[00:02.00]第二行\r\n');
    });
    test('composeLrc 模式', () {
      expect(composeLrc('[00:01.00]a', '[00:01.00]b', 'orig'), '[00:01.00]a\r\n');
      expect(composeLrc('[00:01.00]a', '[00:01.00]b', 'trans'), '[00:01.00]b\r\n');
      // trans 但没有译文 ⇒ 退回原文
      expect(composeLrc('[00:01.00]a', '', 'trans'), '[00:01.00]a\r\n');
    });
  });
}

