import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';

enum OrbState { idle, connecting, connected, error }

/// 首页核心：城市名构成的 3D 文字地球（连接球）
/// - 空闲：深蓝玻璃球 + 冷白城市名，缓慢自转
/// - 连接中：旋转加速 + 金色彗星弧 + 涟漪扩散
/// - 已连接：城市名逐一点亮为金色，球体镀金辉光
class ConnectOrb extends StatefulWidget {
  final OrbState state;
  final VoidCallback? onTap;

  /// 连接中也可点击（用于「取消连接」）
  final bool tapWhileBusy;
  final double size;
  const ConnectOrb(
      {super.key,
      required this.state,
      this.onTap,
      this.size = 236,
      this.tapWhileBusy = false});

  @override
  State<ConnectOrb> createState() => _ConnectOrbState();
}

class _ConnectOrbState extends State<ConnectOrb> with TickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();
  late final AnimationController _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  )..repeat(reverse: true);
  late final AnimationController _slow = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  )..repeat();
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _syncSpin();
  }

  @override
  void didUpdateWidget(covariant ConnectOrb old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) {
      _syncSpin();
      if (widget.state == OrbState.connected) {
        HapticFeedback.mediumImpact();
      } else if (widget.state == OrbState.error) {
        HapticFeedback.heavyImpact();
      }
    }
  }

  void _syncSpin() {
    if (widget.state == OrbState.connecting) {
      _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _ripple.dispose();
    _breathe.dispose();
    _slow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final st = widget.state;
    final connected = st == OrbState.connected;
    final busy = st == OrbState.connecting;
    final canTap = widget.onTap != null && (!busy || widget.tapWhileBusy);

    return GestureDetector(
      onTapDown: canTap ? (_) => setState(() => _pressed = true) : null,
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: canTap
          ? () {
              HapticFeedback.lightImpact();
              widget.onTap!();
            }
          : null,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1,
        duration: DzMotion.fast,
        curve: DzMotion.ease,
        child: SizedBox(
          width: s * 1.35,
          height: s * 1.35,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: connected ? 1 : 0),
            duration: const Duration(milliseconds: 1100),
            curve: DzMotion.emphasized,
            builder: (context, lit, _) {
              return AnimatedBuilder(
                animation: Listenable.merge([_spin, _ripple, _breathe, _slow]),
                builder: (context, _) {
                  final b = Curves.easeInOutSine.transform(_breathe.value);
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      // 1. 环境光晕
                      Container(
                        width: s * 1.32,
                        height: s * 1.32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              (st == OrbState.error
                                      ? AppColors.danger
                                      : AppColors.goldMid)
                                  .withValues(
                                alpha: connected
                                    ? 0.22 + 0.08 * b
                                    : busy
                                        ? 0.14 + 0.1 * b
                                        : 0.05 + 0.04 * b,
                              ),
                              Colors.transparent,
                            ],
                            stops: const [0.25, 1.0],
                          ),
                        ),
                      ),
                      // 2. 城市名文字地球 + 玻璃球体 + 彗星弧 + 涟漪
                      CustomPaint(
                        size: Size.square(s * 1.35),
                        painter: _CityGlobePainter(
                          orbSize: s,
                          state: st,
                          spin: _spin.value,
                          ripple: _ripple.value,
                          breathe: b,
                          slow: _slow.value,
                          lit: lit,
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 3D 文字地球：城市名按真实经纬度落在球面上，绕竖直轴自转，
/// 透视投影——正面字大且亮、背面字小且淡，贴在玻璃球上。
class _CityGlobePainter extends CustomPainter {
  final double orbSize;
  final OrbState state;
  final double spin, ripple, breathe, slow, lit;

  _CityGlobePainter({
    required this.orbSize,
    required this.state,
    required this.spin,
    required this.ripple,
    required this.breathe,
    required this.slow,
    required this.lit,
  });

  /// 城市名→经纬度（度）。为视觉均匀起见按斐波那契球面分布
  /// （真实经纬度会让欧亚城市在投影中扎堆重叠），名字仍取真实枢纽城市。
  static const List<String> _kNames = [
    '北京', '上海', '香港', '东京', '首尔', '新加坡', '曼谷', '迪拜',
    '伦敦', '巴黎', '莫斯科', '纽约', '洛杉矶', '悉尼', '孟买', '法兰克福',
  ];

  /// 第 i 个城市在单位球上的经纬度（斐波那契球面均匀分布）
  static (double, double) _fibLatLon(int i, int n) {
    final y = 1 - (i / (n - 1)) * 2; // -1..1
    final r = math.sqrt(math.max(0, 1 - y * y));
    final theta = i * 2.39996323; // 黄金角
    final lat = math.asin(y) * 180 / math.pi;
    final lon = theta * 180 / math.pi;
    return (lat, lon);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final R = orbSize * 0.52;
    final busy = state == OrbState.connecting;
    final err = state == OrbState.error;

    // ── 玻璃球体：深蓝径向渐变，透明底 + 高光 ──
    final sphere = Rect.fromCircle(center: c, radius: R);
    canvas.drawCircle(
      c,
      R,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          radius: 1.1,
          colors: [
            Color.lerp(const Color(0xFF182A5E), const Color(0xFF3A5FA8), lit)!,
            Color.lerp(const Color(0xFF0A1030), const Color(0xFF12305E), lit)!,
          ],
        ).createShader(sphere),
    );
    // 玻璃描边：未连接冷蓝、已连接金
    canvas.drawCircle(
      c,
      R,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Color.lerp(
                const Color(0x3D8296FF), const Color(0x99E8C987), lit)!
            .withValues(alpha: 0.35 + 0.35 * breathe),
    );
    // 顶部玻璃高光
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: R * 0.86),
      -math.pi * 0.85,
      math.pi * 0.7,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = Colors.white.withValues(alpha: 0.08 + 0.12 * lit),
    );

    // ── 3D 投影：绕竖直轴自转 + 固定倾角 + 透视 ──
    final spinY = slow * 2 * math.pi * (busy ? 2.2 : 1.0) + spin * 2 * math.pi;
    final tilt = -0.38;
    final cosY = math.cos(spinY), sinY = math.sin(spinY);
    final cosT = math.cos(tilt), sinT = math.sin(tilt);

    // 3D 点 → 屏幕坐标（正交透视，f 越大越平）
    (double, double, double) project(double lat, double lon) {
      final la = lat * math.pi / 180, lo = lon * math.pi / 180;
      var x = math.cos(la) * math.cos(lo);
      var y = math.sin(la);
      var z = math.cos(la) * math.sin(lo);
      // 绕 Y 自转
      final x1 = x * cosY + z * sinY;
      final z1 = -x * sinY + z * cosY;
      // 绕 X 固定倾斜
      final y2 = y * cosT - z1 * sinT;
      final z2 = y * sinT + z1 * cosT;
      return (x1, y2, z2);
    }

    // ── 经纬网（淡蓝线，增强球体立体感）──
    final gridPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..color = Color.lerp(
          const Color(0x248296FF), const Color(0x3DE8C987), lit)!;
    for (var la = -60.0; la <= 60.0; la += 30) {
      final path = Path();
      for (var lo = 0.0; lo <= 360.0; lo += 6) {
        final p = project(la, lo);
        // 背面（z<0）变淡
        final a = (0.35 + 0.65 * (1 - (p.$3 + 1) / 2)) * 0.55;
        gridPaint.color = Color.lerp(
            const Color(0x248296FF), const Color(0x3DE8C987), lit)!
            .withValues(alpha: a);
        final sx = c.dx + p.$1 * R, sy = c.dy + p.$2 * R * 0.94;
        if (lo == 0) {
          path.moveTo(sx, sy);
        } else {
          path.lineTo(sx, sy);
        }
      }
      canvas.drawPath(path, gridPaint);
    }
    for (var loN = 0; loN < 6; loN++) {
      final lo = loN * 60.0;
      final path = Path();
      for (var la = -90.0; la <= 90.0; la += 6) {
        final p = project(la, lo);
        final a =
            (0.35 + 0.65 * (1 - (p.$3 + 1) / 2)) * 0.45;
        gridPaint.color = Color.lerp(
            const Color(0x208296FF), const Color(0x35E8C987), lit)!
            .withValues(alpha: a);
        final sx = c.dx + p.$1 * R, sy = c.dy + p.$2 * R * 0.94;
        if (la == -90) {
          path.moveTo(sx, sy);
        } else {
          path.lineTo(sx, sy);
        }
      }
      canvas.drawPath(path, gridPaint);
    }

    // ── 城市名：按 z 升序（背面先画、正面后画）。
    // 只有正对屏幕的半球显示名字，背面半球收敛成数据光点，
    // 避免真实经纬度下亚洲城市扎堆重叠；同区城市再加伪随机错位。
    final pts = <(String, double, double, double, double)>[];
    for (var i = 0; i < _kNames.length; i++) {
      final (la, lo) = _fibLatLon(i, _kNames.length);
      final p = project(la, lo);
      // 伪随机错位：比字的一半小，仅轻微破开同纬度邻居
      final jx = ((i * 0.7549) % 1.0 - 0.5) * 0.045;
      final jy = ((i * 0.4127) % 1.0 - 0.5) * 0.035;
      pts.add((_kNames[i], p.$1 + jx, p.$2 + jy, p.$3, i.toDouble()));
    }
    pts.sort((a, b) => a.$4.compareTo(b.$4));

    for (final (name, x, y, z, i) in pts) {
      final depth = (z + 1) / 2; // 0=正背面 … 1=正面对屏幕
      final pos = Offset(c.dx + x * R, c.dy + y * R * 0.94);
      // 背面半球（含侧面）：只画一颗数据光点，不画文字
      if (z < 0.2) {
        final d2 = (z + 1) / 2;
        canvas.drawCircle(
          pos,
          1.3 + 0.8 * d2,
          Paint()
            ..color = Color.lerp(
                    const Color(0xFF5F74B8), const Color(0xFF9DAAE8), d2)!
                .withValues(alpha: 0.16 + 0.3 * d2),
        );
        continue;
      }
      final scale = 0.62 + 0.5 * depth; // 正面大、侧面小
      final font = 9.0 + 7.5 * depth * scale; // 9..16px
      final gold = Color.lerp(AppColors.goldDeep, AppColors.goldLight, depth)!;
      final ink = Color.lerp(
          const Color(0xFF8FA0E0), const Color(0xFFE6ECFF), depth)!;
      final color = Color.lerp(ink, gold, lit)!;
      final alpha = 0.55 + 0.45 * depth;
      // 连接成功后额外加一道金色流光
      final shimmer = state == OrbState.connected
          ? 0.5 + 0.5 * math.cos(slow * 2 * math.pi - depth * 3)
          : 0.0;
      final tp = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontFamilyFallback: const ['NotoColorEmoji', 'NotoSansSC'],
            fontSize: font,
            fontWeight: FontWeight.w600,
            letterSpacing: font * 0.06,
            color: Color.lerp(color, AppColors.goldLight, shimmer * 0.6)!
                .withValues(alpha: alpha),
            shadows: [
              Shadow(
                color: Color.lerp(
                        const Color(0xAA05070F), AppColors.goldMid, lit)!
                    .withValues(alpha: alpha * 0.9),
                blurRadius: 7 + 10 * depth,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      canvas.save();
      canvas.translate(pos.dx - tp.width / 2, pos.dy - tp.height / 2);
      tp.paint(canvas, Offset.zero);
      canvas.restore();
    }

    // ── 球心微光点：运转的数据核心 ──
    final coreR = R * 0.12 * (0.8 + 0.2 * breathe);
    canvas.drawCircle(
      c,
      coreR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.lerp(const Color(0x668296FF), AppColors.goldLight, lit)!
                .withValues(alpha: 0.9),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: coreR * 2.4)),
    );

    // ── 涟漪（连接中/已连接）──
    if (busy || state == OrbState.connected) {
      final n = busy ? 3 : 1;
      for (var i = 0; i < n; i++) {
        final t = (ripple + i / n) % 1.0;
        final rr = R * (0.86 + 0.55 * t);
        final a = (busy ? 0.45 : 0.16) * (1 - t);
        canvas.drawCircle(
          c,
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = busy ? 1.6 : 1.2
            ..color = AppColors.gold.withValues(alpha: a),
        );
      }
    }

    // ── 彗星弧（连接中）──
    if (busy) {
      final start = spin * 2 * math.pi;
      final ringRect = Rect.fromCircle(center: c, radius: R * 1.06);
      final shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * math.pi,
        colors: [
          AppColors.goldDeep.withValues(alpha: 0),
          AppColors.goldDeep.withValues(alpha: 0.6),
          AppColors.goldLight,
        ],
        stops: const [0.0, 0.6, 1.0],
        transform: GradientRotation(start - math.pi * 1.3),
      ).createShader(ringRect);
      canvas.drawArc(
        ringRect,
        start - math.pi * 1.3,
        math.pi * 1.3,
        false,
        Paint()
          ..shader = shader
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.2,
      );
      final head =
          c + Offset(math.cos(start), math.sin(start)) * (R * 1.06);
      canvas.drawCircle(head, 4.5, Paint()..color = AppColors.goldLight);
      canvas.drawCircle(
        head,
        11,
        Paint()
          ..color = AppColors.goldLight.withValues(alpha: 0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
  }

  @override
  bool shouldRepaint(_CityGlobePainter old) => true;
}