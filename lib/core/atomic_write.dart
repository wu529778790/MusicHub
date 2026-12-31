import 'dart:io';

/// 原子写文本：先写同目录 .tmp 再 rename 覆盖。
///
/// 直接 writeAsString 截断原文件；进程在写入中途被杀（系统清后台/划掉）
/// 会留下 0 字节或半截 JSON，下次启动读失败就丢了整个本地状态。
/// 本地持久化（播放状态/下载记录/收藏/最近搜索）统一走这里。
Future<void> atomicWriteString(File target, String content) async {
  final tmp = File('${target.path}.tmp');
  await tmp.writeAsString(content, flush: true);
  await tmp.rename(target.path);
}
