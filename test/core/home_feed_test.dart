import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/home_feed.dart';

void main() {
  group('formatPlayCount', () {
    test('亿/万/原值', () {
      expect(formatPlayCount(101871016), '1 亿');
      expect(formatPlayCount(150000000), '1.5 亿');
      expect(formatPlayCount(41427972), '4143 万');
      expect(formatPlayCount(999), '999');
      expect(formatPlayCount(0), '');
      expect(formatPlayCount(''), '');
    });
  });

  group('parseRecommendedPlaylists', () {
    test('解析真实结构并补封面尺寸参数；脏条目剔除', () {
      final root = {
        'result': [
          {
            'id': 893126993,
            'name': '粤语女声：永远心仪',
            'picUrl': 'http://p1.music.126.net/abc.jpg',
            'trackCount': 98,
            'playCount': 101871016.0,
          },
          {'id': 1, 'name': '', 'picUrl': ''}, // 无标题
          'junk',
        ],
      };
      final cards = parseRecommendedPlaylists(root);
      expect(cards.length, 1);
      final c = cards.first;
      expect(c.id, '893126993');
      expect(c.cover, 'http://p1.music.126.net/abc.jpg?param=400y400');
      expect(c.metaText, '98 首 · 1 亿 播放');
    });

    test('非 Map/缺 result 返回空', () {
      expect(parseRecommendedPlaylists(null), isEmpty);
      expect(parseRecommendedPlaylists({'result': 'x'}), isEmpty);
    });
  });

  group('parsePlaylistTrackIds', () {
    test('playlist 与 result 两种包裹都认，按 limit 截断', () {
      final root = {
        'playlist': {
          'trackIds': [
            {'id': 1},
            {'id': 2},
            {'id': 3},
            'junk',
          ],
        },
      };
      expect(parsePlaylistTrackIds(root), ['1', '2', '3']);
      expect(parsePlaylistTrackIds(root, limit: 2), ['1', '2']);
      expect(parsePlaylistTrackIds({'result': {'trackIds': [{'id': 9}]}}),
          ['9']);
      expect(parsePlaylistTrackIds({'playlist': {}}), isEmpty);
    });
  });

  group('parseSongDetailMap', () {
    test('新 schema（ar/al/dt）映射为 Song 并带封面', () {
      final root = {
        'songs': [
          {
            'id': 3371456241,
            'name': 'Chivalrous',
            'ar': [
              {'name': 'LINA'},
            ],
            'al': {
              'name': 'Chivalrous',
              'picUrl': 'https://p2.music.126.net/a.jpg',
            },
            'dt': 137206,
          },
        ],
      };
      final map = parseSongDetailMap(root);
      final s = map['3371456241']!;
      expect(s.name, 'Chivalrous');
      expect(s.artist, 'LINA');
      expect(s.album, 'Chivalrous');
      expect(s.duration, '137');
      expect(s.src, 'netease');
      expect(s.cover, 'https://p2.music.126.net/a.jpg?param=500y500');
    });
  });

  group('parseSingerAvatar', () {
    test('取 picUrl 并补 200 档尺寸参数', () {
      final root = {
        'result': {
          'artists': [
            {
              'name': '周杰伦',
              'picUrl': 'https://p1.music.126.net/a.jpg',
            },
          ],
        },
      };
      expect(parseSingerAvatar(root),
          'https://p1.music.126.net/a.jpg?param=200y200');
    });

    test('picUrl 缺失回退 img1v1Url；无结果返回空串', () {
      final root = {
        'result': {
          'artists': [
            {'img1v1Url': 'https://p1.music.126.net/b.jpg'},
          ],
        },
      };
      expect(parseSingerAvatar(root),
          'https://p1.music.126.net/b.jpg?param=200y200');
      expect(parseSingerAvatar({'result': {'artists': []}}), '');
      expect(parseSingerAvatar(null), '');
    });
  });

  group('parseNewsongSongs', () {
    test('取 song 字段 + 外层 picUrl 封面', () {
      final root = {
        'result': [
          {
            'picUrl': 'http://p1.music.126.net/n.jpg',
            'song': {
              'id': 3677572827,
              'name': '慢性病 (Live)',
              'artists': [
                {'name': '周深'},
                {'name': '薛之谦'},
              ],
              'album': {'name': '音乐缘计划3'},
              'duration': 263473,
            },
          },
        ],
      };
      final rows = parseNewsongSongs(root);
      expect(rows.length, 1);
      expect(rows.first.name, '慢性病 (Live)');
      expect(rows.first.artist, '周深/薛之谦');
      expect(rows.first.duration, '263');
      expect(rows.first.cover, 'http://p1.music.126.net/n.jpg?param=300y300');
    });
  });

  test('parseToplist：解析榜单 id/名字/封面尺寸/更新频率，脏条目剔除', () {
    final root = {
      'list': [
        {
          'id': 19723756,
          'name': '飙升榜',
          'coverImgUrl': 'http://p1.music.126.net/a.jpg',
          'trackCount': 99,
          'updateFrequency': '刚刚更新',
        },
        {'id': 1, 'name': '', 'coverImgUrl': 'https://x/y.jpg'},
        'junk',
        {'id': 3778678, 'name': '热歌榜', 'coverImgUrl': 'https://x/hot.jpg'},
      ],
    };
    final list = parseToplist(root);
    expect(list.map((e) => e.id), ['19723756', '3778678']);
    expect(list.first.title, '飙升榜');
    expect(list.first.note, '刚刚更新');
    expect(list.first.cover, contains('param=300y300'));
    expect(list.last.trackCount, 0);
    expect(parseToplist(root, limit: 1), hasLength(1));
    expect(parseToplist(null), isEmpty);
  });
}
