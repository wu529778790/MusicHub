/// 搜索骨架行 —— 源块还没返回结果时占位（封面块 + 两行灰条，脉冲呼吸）。
/// 布局与 SongTile 同构，真行到达后无缝替换、不跳版。
library;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

class SkeletonRow extends StatefulWidget {
  const SkeletonRow({super.key});

  @override
  State<SkeletonRow> createState() => _SkeletonRowState();
}

class _SkeletonRowState extends State<SkeletonRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1.0).animate(
        CurvedAnimation(parent: _c, curve: Curves.easeInOut),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: HubSpace.s4, vertical: HubSpace.s3),
        child: Row(
          children: [
            _box(46, 46, HubRadius.s),
            const SizedBox(width: HubSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.55,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _box(160, 13, 6),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: 0.32,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _box(90, 10, 5),
                    ),
                  ),
                ],
              ),
            ),
            _box(24, 24, 12),
            const SizedBox(width: HubSpace.s2),
            _box(28, 28, 14),
          ],
        ),
      ),
    );
  }

  Widget _box(double w, double h, double r) {
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: HubColors.bgHover,
        borderRadius: BorderRadius.circular(r),
      ),
    );
  }
}
