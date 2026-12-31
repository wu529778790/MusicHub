import 'package:flutter_test/flutter_test.dart';
import 'package:musichub/core/play_error.dart';

void main() {
  test('底层报错翻成人话，不把技术细节甩给用户', () {
    expect(friendlyPlayError('缓冲超时（20s 内前缀没就位）'), contains('20 秒'));
    expect(friendlyPlayError('拿不到直链（付费或已失效）'), contains('拿不到可播放'));
    expect(friendlyPlayError('SocketException: Failed host lookup'),
        contains('网络连接失败'));
    expect(friendlyPlayError('播放失败：HTTP 403'), contains('失效'));
    expect(friendlyPlayError('播放失败：HTTP 403'), isNot(contains('403')));
    expect(friendlyPlayError('某个未知异常 xyz'), contains('点重试'));
    expect(friendlyPlayError('   '), isEmpty);
  });
}
