/// 启动期播放内核加载失败提示 —— 初始化失败不能让 App 起不来（Windows 上
/// main() 在 runApp 前抛异常 = 首帧不渲染 = 窗口永远不出现，用户看到的就是
/// 「双击没反应」），所以失败也照常进界面，只是启动先弹一次说明。
library;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 每次启动最多弹一次（由 main.dart 保证只在初始化失败时调用）。
Future<void> showStartupErrorDialog(BuildContext context, String error) {
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('播放暂不可用',
          style: const TextStyle(
              fontSize: HubFont.page,
              fontWeight: FontWeight.w800,
              color: HubColors.txt)),
      content: Text(
        '$error\n\n'
        '搜索和下载不受影响。Windows 请确认压缩包已完整解压：musichub.exe 要和 '
        'data 文件夹、所有 dll 放在同一目录；文件齐全仍失败，请重新下载最新版本。',
        style: const TextStyle(fontSize: HubFont.body, color: HubColors.txtDim),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('知道了',
              style: TextStyle(
                  fontSize: HubFont.body,
                  fontWeight: FontWeight.w700,
                  color: HubColors.txt)),
        ),
      ],
    ),
  );
}
