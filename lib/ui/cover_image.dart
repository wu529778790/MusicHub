/// 封面图 —— 走应用自己的 HttpSession 取字节再 Image.memory 渲染。
///
/// 不能直接用 Image.network：它的 headers 走 HttpHeaders.add，会与 dart:io
/// 默认 UA 并存成「多个 User-Agent 值」，网易 CDN 直接 403（实测 p2.music.126.net
/// 对 Dart 默认 UA / 重复 UA 回 403，浏览器 UA 回 200）。同时顺带统一了 http
/// 封面升级 https 与失败占位的口径。
library;

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/app_services.dart';

class CoverImage extends StatelessWidget {
  const CoverImage({
    super.key,
    required this.services,
    required this.url,
    required this.placeholder,
    this.fit = BoxFit.cover,
  });

  final AppServices services;
  final String url;
  final Widget placeholder;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return placeholder;
    return FutureBuilder<Uint8List?>(
      future: services.covers.bytesOf(url),
      builder: (context, snap) {
        final bytes = snap.data;
        if (bytes == null || bytes.isEmpty) return placeholder;
        return Image.memory(
          bytes,
          fit: fit,
          gaplessPlayback: true,
          // 首次解码完成淡入（180ms），避免整屏封面同时"啪"地弹出来。
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (wasSynchronouslyLoaded) return child;
            return AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              child: child,
            );
          },
          errorBuilder: (_, _, _) => placeholder,
        );
      },
    );
  }
}
