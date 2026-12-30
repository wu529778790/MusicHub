/// 设置页 —— 输出目录 / 命名 / 音源 / 内置行为的只读展示。
///
/// 输出目录与命名顺序由 DownloadManager/naming 层决定，此处先如实展示；
/// 后续接配置项（P5）时把行尾换成可点控件。
library;

import 'package:flutter/material.dart';

import '../core/app_services.dart';
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final sources =
        [for (final s in services.engine.sources) s.name].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text('设置',
              style: TextStyle(
                  fontSize: HubFont.page,
                  fontWeight: FontWeight.w800,
                  color: HubColors.txt)),
        ),
        Expanded(
          child: ListView(
            children: [
              _section('下载'),
              _row('输出目录', '系统下载目录（Android 回落 MusicHub/）'),
              _row('文件命名', '歌名 - 歌手'),
              _section('音源'),
              _row('已启用', sources),
              _row('试听片段过滤', '内置：按码率判据过滤，不入结果表'),
              _section('播放'),
              _row('边下边播', '文件前缀 ≥512KB 即开播，下载播放共用同一份落盘'),
              _row('队列', '来自触发播放的那批搜索结果/收藏列表'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Text(title,
          style: TextStyle(
              fontSize: HubFont.body,
              fontWeight: FontWeight.w700,
              color: HubColors.txtHeader)),
    );
  }

  Widget _row(String title, String desc) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: HubColors.sep)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: HubFont.song, color: HubColors.txt)),
          const SizedBox(height: 3),
          Text(desc,
              style: TextStyle(
                  fontSize: HubFont.cap, color: HubColors.txtDim)),
        ],
      ),
    );
  }
}
