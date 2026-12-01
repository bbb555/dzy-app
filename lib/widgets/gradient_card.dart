import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 亚克力卡片（v1.8.2 视觉 C：发丝金边 + 顶部高光 + 底色分层）
/// 去掉 BackdropFilter（低端机掉帧），改为半透明深色底 + 渐变细描边，
/// 视觉层级由「模糊毛玻璃」转为「深空下的金属镜面」。
class GradientCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  /// 金色调（true = 强调卡，发丝边更亮、带金晕）
  final bool gold;

  const GradientCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.borderRadius = 20.0,
    this.gold = false,
  });

  @override
  Widget build(BuildContext context) {
    // 1px 发丝金边：外层容器用渐变作「边框」，内层同圆角深色底
    final hairline = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: gold
          ? [
              Colors.white.withValues(alpha: 0.35),
              AppColors.goldLight.withValues(alpha: 0.7),
              AppColors.goldDeep.withValues(alpha: 0.5),
              Colors.white.withValues(alpha: 0.12),
            ]
          : [
              Colors.white.withValues(alpha: 0.22),
              AppColors.goldLight.withValues(alpha: 0.28),
              Colors.white.withValues(alpha: 0.06),
              Colors.white.withValues(alpha: 0.10),
            ],
      stops: const [0.0, 0.42, 0.72, 1.0],
    );
    final r = BorderRadius.circular(borderRadius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: hairline,
        boxShadow: gold
            ? [
                BoxShadow(
                  color: AppColors.goldMid.withValues(alpha: 0.10),
                  blurRadius: 28,
                  spreadRadius: -8,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 22,
                  offset: const Offset(0, 12),
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      padding: const EdgeInsets.all(1.2),
      child: ClipRRect(
        borderRadius: r,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface.withValues(alpha: 0.66),
            borderRadius: r,
            gradient: LinearGradient(
              colors: [
                Colors.white.withValues(alpha: gold ? 0.075 : 0.05),
                Colors.transparent,
                const Color(0x09000000),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
          child: Padding(
            padding: padding,
            child: child,
          ),
        ),
      ),
    );
  }
}