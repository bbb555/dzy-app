import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 首页「当前真实网络」胶囊徽章（v1.6.9）
///
/// 文案定稿（顺序不可改）：
///   检测当前真实网络为：中国🇨🇳电信
///
/// - [carrier] 取 '电信' / '联通' / '移动' / '其他'；null 或空串 = 未识别
/// - 国家前缀统一「中国」，🇨🇳 放在运营商名之前
/// - 未识别 → 「检测当前真实网络为：未识别」（灰态，不用品牌色）
/// - 未连接时也能显示已识别运营商，只是降为半透明灰态；连接后转全彩发光
///
/// emoji 兜底：少数渲染环境（部分 golden 截图器、个别 ROM 字体）会把 🇨🇳 画成
/// 方块。此时把 [_useFlagEmoji] 改为 false，退化为「中国 · 电信」，
/// 品牌色圆点仍然在，信息不丢失。
class CarrierBadge extends StatelessWidget {
  /// 已识别运营商：'电信' / '联通' / '移动' / '其他'；null = 未识别
  final String? carrier;

  /// 已连接 → 品牌色全彩 + 轻微外发光；未连接 → 降低饱和度的灰态
  final bool lit;

  /// 紧凑模式（小屏高度）：更紧的内边距与字号
  final bool compact;

  /// 轻触徽章重新检测运营商（可选，null 则纯展示）
  final VoidCallback? onTap;

  const CarrierBadge({
    super.key,
    this.carrier,
    this.lit = false,
    this.compact = false,
    this.onTap,
  });

  /// false = 不开 emoji，走「中国 · 电信」兜底文案
  static const bool _useFlagEmoji = true;

  static const String _prefix = '检测当前真实网络为：';
  static const String _country = '中国';
  static const String _unknown = '未识别';

  @override
  Widget build(BuildContext context) {
    final name = carrier;
    final known = name != null && name.isNotEmpty;
    final brand = known ? AppColors.carrier(name) : AppColors.carrierOther;

    // 「中国🇨🇳电信」/「中国 · 电信」/「未识别」
    final String value;
    if (!known) {
      value = _unknown;
    } else if (_useFlagEmoji) {
      value = '${_country}🇨🇳$name';
    } else {
      value = '$_country · $name';
    }

    final valueColor = known
        ? (lit ? brand : Color.lerp(brand, AppColors.textSecondary, 0.45)!)
        : AppColors.textTertiary;
    final dotColor = known ? brand : AppColors.textTertiary;
    final borderColor = known
        ? brand.withValues(alpha: lit ? 0.50 : 0.24)
        : AppColors.border;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: DzMotion.base,
        curve: DzMotion.ease,
        padding: EdgeInsets.fromLTRB(
          compact ? 9 : 11,
          compact ? 4 : 5,
          compact ? 11 : 13,
          compact ? 4 : 5,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(100),
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              dotColor.withValues(alpha: known ? (lit ? 0.18 : 0.09) : 0.05),
              Colors.white.withValues(alpha: 0.015),
            ],
          ),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: lit && known
              ? [
                  BoxShadow(
                    color: brand.withValues(alpha: 0.20),
                    blurRadius: 16,
                    spreadRadius: -2,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 品牌色圆点（带一圈同色柔光）
            Container(
              width: compact ? 6 : 7,
              height: compact ? 6 : 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
                boxShadow: [
                  BoxShadow(
                    color: dotColor.withValues(alpha: known ? 0.55 : 0.20),
                    blurRadius: 6,
                    spreadRadius: 0.5,
                  ),
                ],
              ),
            ),
            SizedBox(width: compact ? 6 : 7),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: _prefix,
                      style: DzText.caption.copyWith(
                        fontSize: compact ? 10 : 10.5,
                        height: 1.25,
                        letterSpacing: 0.1,
                        fontWeight: FontWeight.w500,
                        color: AppColors.textTertiary,
                      ),
                    ),
                    TextSpan(
                      text: value,
                      style: DzText.caption.copyWith(
                        fontSize: compact ? 11 : 11.5,
                        height: 1.25,
                        letterSpacing: 0.2,
                        fontWeight: FontWeight.w700,
                        color: valueColor,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
