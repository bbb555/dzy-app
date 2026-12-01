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
  /// v1.8.2：连接成功金光爆点（一次性 900ms）
  late final AnimationController _burst = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  /// v1.8.2：城市名打散转场（连接→满天星，断开→收拢回球，1250ms）
  late final AnimationController _scatter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _syncSpin();
    // v1.8.2：初始即已连接（如页面恢复）时，城市名直接处于打散满天星态
    if (widget.state == OrbState.connected) {
      _scatter.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant ConnectOrb old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) {
      _syncSpin();
      if (widget.state == OrbState.connected) {
        HapticFeedback.mediumImpact();
        // v1.8.2：连上即触发金光爆点 + 城市名打散成满天星
        _burst.forward(from: 0);
        _scatter.forward(from: 0);
      } else if (widget.state == OrbState.error) {
        HapticFeedback.heavyImpact();
        _scatter.reverse();
      } else {
        // 空闲/连接中：城市名收拢回球面
        _scatter.reverse();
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
    _burst.dispose();
    _scatter.dispose();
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
                animation: Listenable.merge(
                    [_spin, _ripple, _breathe, _slow, _burst, _scatter]),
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
                          burst: _burst.value,
                          lit: lit,
                          // v1.8.2：城市名打散进度（0=球面 1=满天星）
                          scatter: _scatter.value,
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
  final double spin, ripple, breathe, slow, burst, lit;
  /// v1.8.2：城市名打散进度（0=聚在球面，1=散成满天星）
  final double scatter;

  _CityGlobePainter({
    required this.orbSize,
    required this.state,
    required this.spin,
    required this.ripple,
    required this.breathe,
    required this.slow,
    required this.burst,
    required this.lit,
    required this.scatter,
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

  /// v1.8.2：打散后的星位——在城市画布内用黄金角螺旋均匀铺布
  /// （16 个城市名铺满整块夜空，中心一圈留给能量核）
  Offset _starPos(int i, Size size) {
    final n = _kNames.length;
    final ctr = size.center(Offset.zero);
    final maxR = math.min(size.width, size.height) * 0.47;
    final y = 1 - (i / (n - 1)) * 2; // -1..1
    final r = maxR * math.sqrt(math.max(0.05, 1 - y * y));
    final theta = i * 2.39996323;
    return Offset(
        ctr.dx + r * math.cos(theta) * 0.98, ctr.dy + r * 0.9 * math.sin(theta));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final R = orbSize * 0.52;
    final busy = state == OrbState.connecting;
    final err = state == OrbState.error;
    // v1.8.2：打散进度（缓动后 0..1）
    final sc = Curves.easeOutCubic.transform(scatter.clamp(0.0, 1.0));
    // 打散后球体整体淡出
    final ballFade = 1 - Curves.easeInCubic.transform(sc);
    // 全局星闪（驱动旋臂连线与拖尾呼吸）
    final twinkleGlobal = 0.6 + 0.4 * math.sin(slow * 6 * math.pi);

    // ── 玻璃球体：深蓝径向渐变，透明底 + 高光 ──
    canvas.drawCircle(
      c,
      R * (1 - 0.25 * sc),
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.3, -0.4),
          radius: 1.1,
          colors: [
            Color.lerp(const Color(0xFF182A5E), const Color(0xFF3A5FA8), lit)!
                .withValues(alpha: ballFade),
            Color.lerp(const Color(0xFF0A1030), const Color(0xFF12305E), lit)!
                .withValues(alpha: ballFade),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: R * 1.1)),
    );
    // 玻璃描边：未连接冷蓝、已连接金
    canvas.drawCircle(
      c,
      R * (1 - 0.25 * sc),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Color.lerp(
                const Color(0x3D8296FF), const Color(0x99E8C987), lit)!
            .withValues(alpha: (0.35 + 0.35 * breathe) * ballFade),
    );
    // 顶部玻璃高光
    if (ballFade > 0.02) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: R * 0.86 * (1 - 0.2 * sc)),
        -math.pi * 0.85,
        math.pi * 0.7,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3
          ..color = Colors.white
              .withValues(alpha: (0.08 + 0.12 * lit) * ballFade),
      );
    }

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
    // v1.8.2：修复深度渐变——旧代码把整圈装在一条 path 里，
    // drawPath 用的是循环最后一次设的颜色 → 整条线同色、立体感全无。
    // 改成逐段画线，每段按两端平均深度设置透明度，背面弱正面亮。
    void drawGridSegment(double la1, double lo1, double la2, double lo2) {
      final p1 = project(la1, lo1);
      final p2 = project(la2, lo2);
      final zAvg = (p1.$3 + p2.$3) / 2;
      final alpha = ((0.75 - 0.6 * ((zAvg + 1) / 2)) * 0.55) * ballFade;
      canvas.drawLine(
        Offset(c.dx + p1.$1 * R, c.dy + p1.$2 * R * 0.94),
        Offset(c.dx + p2.$1 * R, c.dy + p2.$2 * R * 0.94),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7
          ..color = Color.lerp(
                  const Color(0x248296FF), const Color(0x3DE8C987), lit)!
              .withValues(alpha: alpha),
      );
    }

    // 纬线（-60..60，步长 30）
    for (var la = -60.0; la <= 60.0; la += 30) {
      for (var lo = 0.0; lo < 360.0; lo += 6) {
        drawGridSegment(la, lo, la, lo + 6);
      }
    }
    // 经线（0..300，步长 60）
    for (var loN = 0; loN < 6; loN++) {
      final lo = loN * 60.0;
      for (var la = -90.0; la < 90.0; la += 6) {
        drawGridSegment(la, lo, la + 6, lo);
      }
    }

    // ── v1.8.2：星系旋臂连线（打散近完成时浮现，把满天星连成银河旋涡）──
    final armT = Curves.easeOutCubic
        .transform(((scatter - 0.5) / 0.5).clamp(0.0, 1.0));
    if (armT > 0.02) {
      final armPath = Path();
      for (var k = 0; k < _kNames.length; k++) {
        final sp = _starPos(k, size);
        if (k == 0) {
          armPath.moveTo(sp.dx, sp.dy);
        } else {
          armPath.lineTo(sp.dx, sp.dy);
        }
      }
      canvas.drawPath(
        armPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8
          ..color = AppColors.goldMid
              .withValues(alpha: 0.16 * armT * twinkleGlobal)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
      );
      // 旋臂星点（沿连线的小光点，像银河）
      for (var k = 0; k < _kNames.length; k++) {
        final sp = _starPos(k, size);
        canvas.drawCircle(
          sp,
          1.4,
          Paint()
            ..color = AppColors.goldLight
                .withValues(alpha: 0.5 * armT)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
        );
      }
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
      // v1.8.2：打散目标——城市名下落到夜空星位（满天星）
      final sfx = i.toInt() % _kNames.length;
      final starPos = _starPos(sfx, size);
      final scT = Curves.easeOutCubic.transform(
          ((scatter * 1.35 - sfx * 0.045).clamp(0.0, 1.0)));
      final scatterPos = Offset.lerp(pos, starPos, scT)!;
      final isStar = scT > 0.03;

      // 背面半球（含侧面）：球面态只画一颗数据光点，不画文字；打散态同样成星
      if (z < 0.2 && !isStar) {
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
      // v1.8.2：真 3D 面宽压缩——文字横向按深度压窄（正面 1.0、侧面 0.35），
      // 配合字号变化形成「缠绕在球面上」的透视感，而不是贴纸
      final widthFactor = 0.35 + 0.65 * depth;
      final font = 9.0 + 7.5 * depth * scale; // 9..16px
      final gold = Color.lerp(AppColors.goldDeep, AppColors.goldLight, depth)!;
      final ink = Color.lerp(
          const Color(0xFF8FA0E0), const Color(0xFFE6ECFF), depth)!;
      final color = Color.lerp(ink, gold, lit)!;
      final alpha = 0.55 + 0.45 * depth;
      // v1.8.2：打散成星后的字——小字 + 星光色 + 微微闪烁
      final starFont = 6.2 + 2.0 * (((i * 0.618) % 1.0)); // 6.2..8.2px
      final starAlpha = 0.65 + 0.3 * ((i * 0.317) % 1.0);
      final twinkle =
          0.75 + 0.25 * math.cos(slow * 4 * math.pi + i * 2.2);
      final ts = isStar
          ? Color.lerp(const Color(0xFFEDE6D2), AppColors.goldLight,
              ((i * 0.437) % 1.0))!
          : color;
      // 连接成功后额外加一道金色流光
      final shimmer = state == OrbState.connected
          ? 0.5 + 0.5 * math.cos(slow * 2 * math.pi - depth * 3)
          : 0.0;
      // v1.8.2：金光爆点扫过时文字瞬时增亮（先近后远，波浪式点亮）
      final burstBoost = burst > 0
          ? math.max(0.0, 1 - (depth - burst * 1.15).abs() * 2.2)
          : 0.0;
      // 打散态：爆点光波优先点亮刚散开的星
      final starBurst = burst > 0
          ? math.max(
              0.0, 1 - (scT * 1.4 - burst * 1.3).abs() * 3.2)
          : 0.0;
      final tp = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(
            fontFamily: 'NotoSansSC',
            fontFamilyFallback: const ['NotoColorEmoji', 'NotoSansSC'],
            fontSize: isStar ? starFont : font,
            fontWeight: FontWeight.w600,
            letterSpacing: (isStar ? starFont : font) * 0.06,
            color: Color.lerp(
                    Color.lerp(ts, AppColors.goldLight,
                        (shimmer + burstBoost + starBurst).clamp(0.0, 1.0))!,
                    Colors.white,
                    starBurst)!
                .withValues(
                    alpha: ((isStar ? starAlpha * twinkle : alpha) +
                            (isStar ? starBurst * 0.5 : burstBoost * 0.45))
                        .clamp(0.0, 1.0)),
            shadows: [
              Shadow(
                color: Color.lerp(
                        const Color(0xAA05070F), AppColors.goldMid, lit)!
                    .withValues(alpha: (isStar ? 0.75 : alpha) * 0.9),
                blurRadius: isStar ? 3.5 : 7 + 10 * depth,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      // 打散态：先画星芒光点，再画小字；收拢态（scatterPos≈pos）画球面字
      if (isStar) {
        // v1.8.2：飞出拖尾光带——从球心沿城市名轨迹拉一条渐隐的金线
        if (scT < 0.98 && scT > 0.05) {
          final tailAlpha = (1 - scT) * 0.55 * twinkleGlobal;
          canvas.drawLine(
            c,
            scatterPos,
            Paint()
              ..strokeWidth = 1.2 * (1 - scT * 0.6)
              ..strokeCap = StrokeCap.round
              ..color = AppColors.goldLight.withValues(alpha: tailAlpha)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
          );
        }
        final starR = 1.1 + 0.9 * ((i * 0.573) % 1.0);
        canvas.drawCircle(
          scatterPos,
          starR,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.28 * twinkle)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
        );
        canvas.save();
        canvas.translate(
            scatterPos.dx - tp.width / 2, scatterPos.dy - tp.height / 2);
        tp.paint(canvas, Offset.zero);
        canvas.restore();
      } else {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.scale(widthFactor, 1.0);
        canvas.translate(-tp.width / 2, -tp.height / 2);
        tp.paint(canvas, Offset.zero);
        canvas.restore();
      }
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

    // ── 金光爆点（v1.8.2：连接成功的瞬间绽放）──
    if (burst > 0 && burst < 1) {
      final t = Curves.easeOutCubic.transform(burst);
      // 1. 扩散光环：从球心冲出，渐宽渐淡
      final ringR = R * (0.4 + 1.5 * t);
      final ringAlpha = (1 - t) * 0.85;
      canvas.drawCircle(
        c,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * (1 - t * 0.7)
          ..color = AppColors.goldLight.withValues(alpha: ringAlpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      // 2. 第二圈柔和外晕
      canvas.drawCircle(
        c,
        R * (0.3 + 1.8 * t),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6 * (1 - t)
          ..color = AppColors.gold.withValues(alpha: ringAlpha * 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
      // 3. 中心金光球心（先爆亮再收敛）
      final coreBoost = (1 - t);
      canvas.drawCircle(
        c,
        R * 0.14 * (1 + 0.9 * coreBoost),
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withValues(alpha: coreBoost * 0.95),
              AppColors.goldLight.withValues(alpha: coreBoost * 0.6),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: c, radius: R * 0.7)),
      );
      // 4. 八道金芒星爆（绕球心辐射）
      for (var k = 0; k < 8; k++) {
        final ang = k * math.pi / 4 + spin * 0.5;
        final dir = Offset(math.cos(ang), math.sin(ang));
        final inner = c + dir * (R * 0.25);
        final outer = c + dir * (R * (0.45 + 1.05 * t));
        canvas.drawLine(
          inner,
          outer,
          Paint()
            ..strokeWidth = 1.6 * (1 - t * 0.6)
            ..strokeCap = StrokeCap.round
            ..color = AppColors.goldLight.withValues(alpha: ringAlpha * 0.8),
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