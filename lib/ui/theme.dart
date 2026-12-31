/// MusicHub 设计系统 —— 旧版 ui_theme.leno 令牌的原样移植。
///
/// 汽水音乐式中性深灰：纯白主操作、无彩色强调，让封面与歌词成为焦点。
/// 对比度已按 WCAG AA 校准（TXT on BG ≈ 14:1 · TXT_DIM on BG ≈ 5.6:1）。
/// UI 一律引用这里的令牌，别再各处硬编码颜色/半径/间距/字号。
library;

import 'package:flutter/material.dart';

abstract final class HubColors {
  // ---- 背景层次（中性深灰，从深到浅）----
  static const bgSide = Color(0xFF1A1A1C); // 侧栏（比主区更深，拉开纵深）
  static const bg = Color(0xFF242426); // 主区底色
  static const bgAlt = Color(0xFF2C2C2E); // 标题栏 / 表头
  static const bgCard = Color(0xFF2E2E30); // 次级按钮 / 内嵌卡片
  static const bgInput = Color(0xFF38383A); // 胶囊搜索框 / 输入框
  static const bgZebra = Color(0xFF29292B); // 列表斑马纹
  static const bgHover = Color(0xFF3A3A3C); // 悬停 / 导航选中底
  static const bgSel = Color(0xFF444447); // 选中行
  static const bgRaised = Color(0xFF343436); // 浮层内嵌块 / 徽章

  // ---- 文字 ----
  static const txt = Color(0xFFF5F5F7); // 主文字
  static const txtDim = Color(0xFF98989D); // 次要 / 提示
  static const txtHeader = Color(0xFFC7C7CC); // 表头文字
  static const onAccent = Color(0xFF1C1C1E); // 白底上的深色字

  // ---- 边界 / 语义 ----
  static const border = Color(0xFF3A3A3C);
  static const sep = Color(0xFF353538);
  static const danger = Color(0xFFFF453A);

  // ---- 进度条亮度分级（白色只给"正在发生"，完成态退到灰）----
  static const barTrack = Color(0xFF3A3A3C); // 未下载段
  static const barBuffered = Color(0xFF67676C); // 已下载未播放段（略亮）
  static const barFill = Color(0xFFF5F5F7); // 已播放段
  static const barDone = Color(0xFF555559);
}

abstract final class HubRadius {
  static const s = 8.0; // 按钮 / 小徽章
  static const m = 12.0; // 卡片 / 浮层
  static const l = 16.0; // 大卡片 / 弹层
}

abstract final class HubSpace {
  static const s1 = 4.0;
  static const s2 = 8.0;
  static const s3 = 12.0;
  static const s4 = 16.0;
}

abstract final class HubFont {
  static const cap = 11.0; // 说明 / 目录 / 辅助信息
  static const body = 13.0; // 正文 / 列表
  static const song = 14.5; // 歌曲行标题
  static const title = 15.0; // 区块标题
  static const player = 19.0; // 播放页歌名
  static const page = 24.0; // 页面大标题（收藏/下载/设置）
}

ThemeData buildHubTheme() {
  final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: HubColors.bg,
    colorScheme: base.colorScheme.copyWith(
      brightness: Brightness.dark,
      surface: HubColors.bg,
      surfaceContainerHighest: HubColors.bgCard,
      primary: HubColors.txt,
      onPrimary: HubColors.onAccent,
      secondary: HubColors.txt,
      onSecondary: HubColors.onAccent,
      error: HubColors.danger,
      outline: HubColors.border,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: HubColors.txt,
      displayColor: HubColors.txt,
    ),
    iconTheme: const IconThemeData(color: HubColors.txt),
    dividerTheme: const DividerThemeData(color: HubColors.sep, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: HubColors.bgInput,
      hintStyle: const TextStyle(color: HubColors.txtDim, fontSize: HubFont.body),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: HubSpace.s4, vertical: HubSpace.s3),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(HubRadius.l),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: HubColors.txt,
        foregroundColor: HubColors.onAccent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HubRadius.s),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: HubColors.txt,
        side: const BorderSide(color: HubColors.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HubRadius.s),
        ),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: HubColors.barFill,
      linearTrackColor: HubColors.barTrack,
    ),
  );
}
