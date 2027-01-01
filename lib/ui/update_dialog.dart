/// 启动更新弹窗 —— App 启动自动检查，发现新版本直接弹窗；
/// 「立即升级」一键完成 下载 → 下载完成自动唤起系统安装器（不用点两次）。
/// macOS 下下载完成会自动退出、原位替换为新版并重新打开。
library;

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/updater.dart';
import 'theme.dart';

/// 发现新版本时弹出；下载完成后自动 pop 并唤起安装器。
Future<void> showUpdateDialog(BuildContext context, Updater updater) {
  return showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) => _UpdateDialog(updater: updater),
  );
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.updater});

  final Updater updater;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        final u = updater;
        // 下载完成：关弹窗 + 直接唤起安装器（安装器内的「安装」由系统确认）。
        if (u.phase == UpdatePhase.ready) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) Navigator.of(context).pop();
            u.install();
          });
        }
        return AlertDialog(
          title: Text('发现新版本 v${u.latestVersion}',
              style: const TextStyle(
                  fontSize: HubFont.page,
                  fontWeight: FontWeight.w800,
                  color: HubColors.txt)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_content(u),
                  style: const TextStyle(
                      fontSize: HubFont.body, color: HubColors.txtDim)),
              if (u.phase == UpdatePhase.downloading && u.progress != null) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: u.progress,
                    minHeight: 3,
                    backgroundColor: HubColors.barTrack,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            // 下载中不给按钮（暂无取消下载的公开入口），锁死等它完成。
            if (u.phase != UpdatePhase.downloading) ...[
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('以后再说',
                    style:
                        TextStyle(fontSize: HubFont.body, color: HubColors.txtDim)),
              ),
              if (u.phase == UpdatePhase.available)
                TextButton(
                  onPressed: () => u.download(),
                  child: const Text('立即升级',
                      style: TextStyle(
                          fontSize: HubFont.body,
                          fontWeight: FontWeight.w700,
                          color: HubColors.barDone)),
                ),
            ],
          ],
        );
      },
    );
  }

  String _content(Updater u) {
    return switch (u.phase) {
      UpdatePhase.available =>
        '当前 v${u.currentVersion}，升级到 v${u.latestVersion}（约几十 MB）',
      UpdatePhase.downloading => u.progress == null
          ? '正在准备下载…'
          : '正在下载 ${(u.progress! * 100).toStringAsFixed(0)}%',
      UpdatePhase.ready => Platform.isMacOS
          ? '下载完成，即将退出并替换为新版本，然后重新打开…'
          : '下载完成，正在准备安装…',
      UpdatePhase.error => '${u.error}（点「以后再说」关闭，可到设置里重试）',
      _ => '',
    };
  }
}
