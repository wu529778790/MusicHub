/// 播放错误话术 —— 把底层报错翻成用户听得懂的一句话。
///
/// 底层错误仍保留在 HubPlayer.error 里供日志排查；UI 只展示本函数的输出。
library;

/// 原始错误 → 面向用户的可读文案。
String friendlyPlayError(String raw) {
  final e = raw.trim();
  if (e.isEmpty) return '';
  final low = e.toLowerCase();
  if (e.contains('缓冲超时')) {
    return '网络有点慢，没能在 20 秒内拿到音源';
  }
  if (e.contains('下载超时')) {
    return '下载中断了，播放已停止';
  }
  if (e.contains('拿不到直链') || e.contains('未知音源')) {
    return '这首歌暂时拿不到可播放的音源';
  }
  if (e.contains('已取消')) return '播放已取消';
  if (low.contains('socketexception') ||
      low.contains('failed host lookup') ||
      low.contains('connection') ||
      low.contains('network') ||
      low.contains('timed out') ||
      low.contains('timeoutexception') ||
      low.contains('handshake')) {
    return '网络连接失败，检查网络后再试';
  }
  if (low.contains('403') ||
      low.contains('404') ||
      low.contains('410') ||
      low.contains('http 4')) {
    return '音源地址已失效，点重试再拿一次';
  }
  return '播放出错了，点重试再试一次';
}
