import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// 首页深空背景：三处氛围光晕 + 90 颗固定星点。
///
/// - 光晕：左上靛蓝、右下紫罗兰，连接态（lit=true）时底部浮起一层金色微光
/// - 星点：固定随机种子（42），位置/大小/深浅每次构建一致；
///   [phase] 为 0..1 呼吸相位（真机可接入慢速动画循环，测试传 0 即静态）
/// - 不使用 Timer / Ticker，安全用于 golden 测试
///
/// v1.6.9 起首页改用 [GlobeNetworkBackground]，本组件保留给其它页面/旧截图使用。
class DeepSpaceBackground extends StatelessWidget {
  final double phase;
  final bool lit;
  const DeepSpaceBackground({super.key, this.phase = 0, this.lit = false});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _DeepSpacePainter(phase: phase, lit: lit),
      ),
    );
  }
}

class _Star {
  final double x, y, r, base, amp, freq, ph;
  _Star(math.Random rnd)
      : x = rnd.nextDouble(),
        y = rnd.nextDouble(),
        r = 0.4 + rnd.nextDouble() * 1.1,
        base = 0.10 + rnd.nextDouble() * 0.35,
        amp = 0.06 + rnd.nextDouble() * 0.22,
        freq = 0.35 + rnd.nextDouble() * 1.1,
        ph = rnd.nextDouble() * math.pi * 2;
}

class _DeepSpacePainter extends CustomPainter {
  final double phase;
  final bool lit;
  final math.Random _rnd = math.Random(42);
  late final List<_Star> _stars = List.generate(90, (_) => _Star(_rnd));

  _DeepSpacePainter({required this.phase, required this.lit});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;

    // 1) 氛围光晕：靛蓝（左上）+ 紫罗兰（右下）
    _glow(canvas, Offset(w * 0.12, h * 0.06), w * 0.85,
        const Color(0x4D2A4BD7)); // 1E3A8A 提亮一点
    _glow(canvas, Offset(w * 0.92, h * 0.72), w * 0.9,
        const Color(0x3D6D28D9));
    _glow(canvas, Offset(w * 0.50, h * 0.98), w * 0.8,
        lit ? const Color(0x337C4A1A) : const Color(0x1A7C4A1A)); // 底部金微光

    // 2) 星点
    final t = phase * math.pi * 2;
    for (final s in _stars) {
      final tw = s.base + s.amp * (0.5 + 0.5 * math.sin(t * s.freq + s.ph));
      final p = Paint()..color = const Color(0xFFDDE6FF).withValues(alpha: tw);
      canvas.drawCircle(Offset(s.x * w, s.y * h), s.r, p);
    }
  }

  void _glow(Canvas canvas, Offset center, double radius, Color color) {
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0)],
        stops: const [0.0, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, paint);
  }

  @override
  bool shouldRepaint(_DeepSpacePainter old) =>
      old.phase != phase || old.lit != lit;
}

// ═══════════════════════════════════════════════════════════════════
// v1.6.9 「全球数据在运转」背景
// ═══════════════════════════════════════════════════════════════════

/// 首页背景：深空光晕 + 点阵世界地图 + 城市节点 + 洲际数据弧线（流动粒子）。
///
/// 设计要点（低端机友好）：
/// - 只有 **一个** [AnimationController]（默认 26s 一圈），无 Timer；
/// - 辉光全部用径向渐变/多层圆模拟，逐帧不做高斯模糊；
///   光晕 shader 由 [_GlowCache] 按尺寸缓存，动画期间不重复创建；
/// - 地图点/城市/弧线都是常量，逐帧只做位置计算与 drawCircle；
/// - [phase] 语义保留：静态相位偏移（0..1）。截图/golden 需要完全静止时
///   传 `animate: false`，此时画面固定为 `phase` 这一帧。
/// - 连接态 [lit] = true：弧线与城市转金色、粒子流速加快、亮度提升；
///   未连接：冷白/淡蓝，缓慢流动。
class GlobeNetworkBackground extends StatefulWidget {
  /// 静态相位偏移（0..1）
  final double phase;

  /// 已连接：金色 + 更快
  final bool lit;

  /// 是否播放动画；false 时固定为 [phase] 静帧（测试/截图用）
  final bool animate;

  /// 一个完整循环的时长（22~30s，低端机也够省电）
  final Duration period;

  const GlobeNetworkBackground({
    super.key,
    this.phase = 0,
    this.lit = false,
    this.animate = true,
    this.period = const Duration(seconds: 26),
  });

  @override
  State<GlobeNetworkBackground> createState() => _GlobeNetworkBackgroundState();
}

class _GlobeNetworkBackgroundState extends State<GlobeNetworkBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: widget.period,
  );
  final _GlowCache _glows = _GlowCache();

  @override
  void initState() {
    super.initState();
    if (widget.animate) _clock.repeat();
  }

  @override
  void didUpdateWidget(covariant GlobeNetworkBackground old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period) _clock.duration = widget.period;
    if (old.animate != widget.animate) {
      if (widget.animate) {
        _clock.repeat();
      } else {
        _clock.stop();
        _clock.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _clock,
          builder: (context, _) => CustomPaint(
            size: Size.infinite,
            isComplex: true,
            willChange: true,
            painter: _GlobeNetworkPainter(
              spin: _clock.value,
              phase: widget.phase,
              lit: widget.lit,
              glows: _glows,
            ),
          ),
        ),
      ),
    );
  }
}

/// 一次缓存的氛围光晕（shader 与位置一起缓存，避免逐帧创建）
class _Glow {
  final Offset center;
  final double radius;
  final Paint paint;
  const _Glow(this.center, this.radius, this.paint);
}

class _GlowCache {
  String? _key;
  List<_Glow> _glows = const <_Glow>[];

  List<_Glow> resolve(Size size, bool lit) {
    final key = '${size.width.round()}x${size.height.round()}:$lit';
    if (key == _key) return _glows;
    _key = key;
    final w = size.width, h = size.height;
    _glows = <_Glow>[
      _make(Offset(w * 0.12, h * 0.06), w * 0.85, const Color(0x4D2A4BD7)),
      _make(Offset(w * 0.92, h * 0.72), w * 0.90, const Color(0x3D6D28D9)),
      // 底部金微光：连接态更亮
      _make(Offset(w * 0.50, h * 0.98), w * 0.80,
          lit ? const Color(0x337C4A1A) : const Color(0x1A7C4A1A)),
      // 连接后地图中心浮起一层极淡的金色雾，让「数据在运转」更暖
      if (lit)
        _make(Offset(w * 0.50, h * 0.34), w * 0.60, const Color(0x1AE8C987)),
    ];
    return _glows;
  }

  static _Glow _make(Offset center, double radius, Color color) => _Glow(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0.0, 1.0],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
}

class _GlobeNetworkPainter extends CustomPainter {
  final double spin;
  final double phase;
  final bool lit;
  final _GlowCache glows;

  _GlobeNetworkPainter({
    required this.spin,
    required this.phase,
    required this.lit,
    required this.glows,
  });

  // 冷色调：未连接的星点 / 地图点 / 弧线
  static const Color _ink = Color(0xFFCBD9FF);
  static const Color _goldSoft = Color(0xFFF2D9A0);

  /// 当前动画相位 0..1
  double get _t => (spin + phase) % 1.0;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final t = _t;

    canvas.save();
    canvas.clipRect(Offset.zero & size);

    // 1) 氛围光晕
    for (final g in glows.resolve(size, lit)) {
      canvas.drawCircle(g.center, g.radius, g.paint);
    }

    // 2) 星点（先画，压在地图下面）
    _paintStars(canvas, size, t);

    // 3) 断扫光带（v1.8.2：斜向扫描的金色光带，缓缓扫过大屏，科技感）
    _paintScanBand(canvas, size, t);

    // 4) 流星（v1.8.2：偶发划过，短促拖尾，点亮深空）
    _paintMeteors(canvas, size, t);

    // 5) 点阵世界地图 + 数据弧线 + 城市节点
    final mapW = math.min(w * 1.04, 780.0);
    final mapH = mapW * 0.5;
    final mapRect = Rect.fromLTWH(
      w * 0.5 - mapW / 2,
      h * 0.33 - mapH / 2,
      mapW,
      mapH,
    );
    final visible = mapRect.overlaps(Offset.zero & size);
    if (visible) {
      // v1.6.9：整张星图缓慢「自转」= 横向循环滚动（连接态更快）
      final roll = (t * (lit ? 0.30 : 0.16)) % 1.0;
      canvas.save();
      canvas.clipRect(mapRect);
      // 主份：整体左移 roll 个屏宽；补份：右侧拼接一份实现无缝循环
      canvas.translate(-roll * mapRect.width, 0);
      _paintMapDots(canvas, mapRect, t, 0);
      _paintArcs(canvas, mapRect, t, 0);
      _paintCities(canvas, mapRect, t, 0, label: !lit);
      canvas.translate(mapRect.width, 0);
      _paintMapDots(canvas, mapRect, t, 1);
      _paintCities(canvas, mapRect, t, 1, label: !lit);
      canvas.restore();
    }

    // 6) 暗角（v1.8.2：四周压暗，聚焦中央舞台，画面更「透」）
    final vg = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          Colors.transparent,
          const Color(0x66000000),
          const Color(0xB3000000),
        ],
        stops: const [0.0, 0.55, 0.85, 1.0],
      ).createShader(Rect.fromCircle(
          center: Offset(w * 0.5, h * 0.42), radius: math.max(w, h) * 0.72));
    canvas.drawRect(Offset.zero & size, vg);

    canvas.restore();
  }

  // ── 星点 ───────────────────────────────────────────────
  void _paintStars(Canvas canvas, Size size, double t) {
    final paint = Paint();
    final cycle = t * math.pi * 2;
    for (final s in _kStars) {
      final tw = s.base + s.amp * (0.5 + 0.5 * math.sin(cycle * s.freq + s.ph));
      paint.color = const Color(0xFFDDE6FF).withValues(alpha: tw);
      canvas.drawCircle(Offset(s.x * size.width, s.y * size.height), s.r, paint);
    }
  }

  // ── 断扫光带（v1.8.2）────────────────────────────────
  void _paintScanBand(Canvas canvas, Size size, double t) {
    final w = size.width;
    // 一圈扫过 1.2 个屏宽，连接态更快更亮
    final phase = (t * (lit ? 1.3 : 0.9)) % 1.0;
    final bandW = w * 0.42;
    final centerX = -bandW + phase * (w + bandW * 2);
    // 斜 24°，三根渐隐渐显的金色光带组成「断扫」效果
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.transparent,
          AppColors.goldLight.withValues(alpha: lit ? 0.16 : 0.08),
          AppColors.goldLight.withValues(alpha: lit ? 0.26 : 0.13),
          AppColors.goldLight.withValues(alpha: lit ? 0.10 : 0.05),
          Colors.transparent,
          AppColors.goldLight.withValues(alpha: lit ? 0.20 : 0.10),
          Colors.transparent,
          AppColors.goldLight.withValues(alpha: lit ? 0.14 : 0.07),
          Colors.transparent,
        ],
        stops: const [
          0.00, 0.10, 0.22, 0.34, 0.44, 0.56, 0.68, 0.82, 1.00
        ],
      ).createShader(Rect.fromLTWH(centerX - bandW, 0, bandW * 3.4, size.height));
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(0.42); // 斜向
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.drawRect(
        Rect.fromLTWH(centerX, -size.height * 0.6, bandW * 2.2,
            size.height * 2.2),
        paint);
    canvas.restore();
  }

  // ── 流星（v1.8.2）────────────────────────────────────
  void _paintMeteors(Canvas canvas, Size size, double t) {
    // 一个周期内 3 颗、错峰划过（u 从 0→1 全程约 0.35 个周期 + 消隐等待）
    for (var i = 0; i < 3; i++) {
      final start = (i * 0.31 + (lit ? 0.12 : 0.0)) % 1.0;
      var u = (t - start) % 1.0;
      if (u < 0) u += 1;
      if (u >= 0.24) continue; // 只在 0..0.24 窗口内可见
      final k = u / 0.24; // 0→1
      final x = size.width * (0.72 - 0.62 * k) + i * 7.0;
      final y = size.height * (0.06 + 0.34 * k);
      final len = size.width * 0.13;
      final tailAlpha = (1 - k) * (lit ? 0.55 : 0.38);
      final head = Offset(x, y);
      final tail = Offset(x - len, y - len * 0.42);
      canvas.drawLine(
        tail,
        head,
        Paint()
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFF5EFD9).withValues(alpha: tailAlpha),
      );
      // 头部亮点
      canvas.drawCircle(
        head,
        1.5,
        Paint()
          ..color = const Color(0xFFFFFDF2)
              .withValues(alpha: (1 - k) * 0.9),
      );
    }
  }

  // ── 地图点阵 ───────────────────────────────────────────
  void _paintMapDots(Canvas canvas, Rect rect, double t, double shift) {
    final paint = Paint();
    final base = lit ? _goldSoft : _ink;
    final cycle = t * math.pi * 2;
    // v1.8.2：改用加密点阵（~470 点），大陆轮廓更密实
    final dots = _kMapDotsDense;
    for (var i = 0; i < dots.length; i++) {
      final d = dots[i];
      // shift=0 主份；shift=1 为右侧无缝补份（画在 mapRect 右外侧，被 clip 收边）
      final x = d.dx + shift;
      final pos = Offset(
        rect.left + x * rect.width,
        rect.top + d.dy * rect.height,
      );
      // 越靠地图中心越实，边缘淡出（避免边缘散点显得杂乱）
      final edge = 1.0 -
          ((x - 0.5).abs() * 0.9 + (d.dy - 0.5).abs() * 0.7)
              .clamp(0.0, 0.9);
      final tw = 0.5 + 0.5 * math.sin(cycle * 0.6 + i * 1.7);
      final a = (lit ? 0.30 : 0.19) * edge + 0.12 * tw * edge;
      paint.color = base.withValues(alpha: a.clamp(0.03, 0.55));
      // 噪点比海岸主点略小
      final isCore = i % 5 == 0;
      canvas.drawCircle(
          pos, (isCore ? 1.15 : 0.85) + (i % 3) * 0.22, paint);
    }
  }

  // ── 洲际数据弧线 + 流动粒子 ─────────────────────────────
  void _paintArcs(Canvas canvas, Rect rect, double t, double shift) {
    final lineColor = lit ? _goldSoft : _ink;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = lit ? 1.15 : 0.95
      ..strokeCap = StrokeCap.round
      ..color = lineColor.withValues(alpha: lit ? 0.20 : 0.12);
    final halo = Paint();
    final core = Paint();
    // 连接态粒子跑得更快（每循环 0.62 趟 vs 0.26 趟）
    final speed = lit ? 0.62 : 0.26;

    for (var i = 0; i < _kArcs.length; i++) {
      final a = _cityAt(_kArcs[i][0], rect, shift);
      final b = _cityAt(_kArcs[i][1], rect, shift);
      final ctrl = _arcControl(a, b, rect);
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, b.dx, b.dy);
      canvas.drawPath(path, stroke);

      for (var j = 0; j < 3; j++) {
        final u = (t * speed + j / 3 + i * 0.137) % 1.0;
        final p = _pointOnQuad(a, ctrl, b, u);
        final fade = math.sin(math.pi * u); // 两端淡入淡出
        if (fade <= 0.02) continue;
        // v1.6.9：粒子拖尾（身后 3 段渐隐，数据流动更有方向感）
        for (var k = 1; k <= 3; k++) {
          final trailU = (u - k * 0.018 + 1.0) % 1.0;
          final tp = _pointOnQuad(a, ctrl, b, trailU);
          final tf = fade * (1.0 - k * 0.28);
          if (tf <= 0.02) continue;
          halo.color = lineColor.withValues(alpha: 0.10 * tf);
          canvas.drawCircle(tp, (lit ? 4.2 : 3.4) * (1.0 - k * 0.22), halo);
        }
        halo.color = lineColor.withValues(alpha: 0.16 * fade);
        canvas.drawCircle(p, lit ? 5.6 : 4.4, halo);
        core.color = lineColor.withValues(alpha: (lit ? 0.95 : 0.80) * fade);
        canvas.drawCircle(p, lit ? 1.7 : 1.35, core);
      }
    }
  }

  // ── 城市节点 ───────────────────────────────────────────
  void _paintCities(Canvas canvas, Rect rect, double t, double shift,
      {bool label = true}) {
    final color = lit ? _goldSoft : _ink;
    final glow = Paint();
    final ring = Paint()..style = PaintingStyle.stroke;
    final core = Paint();
    final cycle = t * math.pi * 2;

    for (var i = 0; i < _kCities.length; i++) {
      final p = _cityAt(i, rect, shift);
      final pulse = 0.5 + 0.5 * math.sin(cycle + i * 1.3);
      glow.color = color.withValues(alpha: (lit ? 0.06 : 0.035) + 0.05 * pulse);
      canvas.drawCircle(p, lit ? 12.0 : 9.0, glow);
      ring
        ..strokeWidth = lit ? 1.1 : 0.9
        ..color = color.withValues(
            alpha: (lit ? 0.30 : 0.16) + (lit ? 0.26 : 0.12) * pulse);
      canvas.drawCircle(p, 3.0 + 2.6 * pulse, ring);
      core.color = color.withValues(alpha: lit ? 0.95 : 0.78);
      canvas.drawCircle(p, lit ? 2.4 : 2.0, core);

      // 城市名标签：节点右下角，细字 + 微光，连接态金色 / 断开冷白（补份不画标签）
      final name = _kCities[i].$1;
      if (name.isEmpty || !label) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(
            // 显式指定中文字体：TextPainter 不继承主题字体，测试/真机均需兜底
            fontFamily: 'NotoSansSC',
            fontFamilyFallback: const ['NotoColorEmoji', 'NotoSansSC'],
            color: color.withValues(alpha: lit ? 0.88 : 0.62),
            fontSize: 8.5,
            letterSpacing: 0.5,
            shadows: [
              Shadow(color: const Color(0x66000000), blurRadius: 4),
              Shadow(
                color: color.withValues(alpha: lit ? 0.35 : 0.16),
                blurRadius: 6),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      // 靠右/靠下边缘的城市（东京/悉尼）标签左对齐防出界
      final leftAlign = p.dx > rect.width * 0.8 || p.dy > rect.height * 0.78;
      final tx = leftAlign ? p.dx - tp.width - 4 : p.dx + 5;
      tp.paint(canvas, Offset(tx, p.dy + 4));
    }
  }

  // ── 几何辅助 ───────────────────────────────────────────
  Offset _cityAt(int index, Rect rect, double shift) {
    final c = _kCities[index].$2;
    final x = c.dx + shift;
    return Offset(rect.left + x * rect.width, rect.top + c.dy * rect.height);
  }

  /// 二次贝塞尔控制点：统一向上拱起，弧长越远拱得越高
  Offset _arcControl(Offset a, Offset b, Rect rect) {
    final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    final d = b - a;
    final span = (d.distance / rect.width).clamp(0.0, 1.0);
    final lift = rect.height * (0.14 + 0.34 * span);
    return Offset(mid.dx + d.dy * 0.08, mid.dy - lift);
  }

  static Offset _pointOnQuad(Offset a, Offset c, Offset b, double u) {
    final v = 1.0 - u;
    return Offset(
      v * v * a.dx + 2 * v * u * c.dx + u * u * b.dx,
      v * v * a.dy + 2 * v * u * c.dy + u * u * b.dy,
    );
  }

  @override
  bool shouldRepaint(_GlobeNetworkPainter old) =>
      old.spin != spin || old.phase != phase || old.lit != lit;
}

// ── 静态数据（构建期常量，逐帧零分配）──────────────────────

final List<_Star> _kStars = () {
  final rnd = math.Random(42);
  return List<_Star>.generate(90, (_) => _Star(rnd));
}();

/// 世界地图点阵：真实海岸线（Natural Earth 110m）等距采样 94 点，
/// 归一化到 0..1（x = 经度，y = 纬度，等比赤道投影）。
/// 密度：北美 22 / 南美 11 / 欧洲 10 / 非洲 14 / 亚洲 23 / 东南亚+南亚 9 / 大洋洲 9。
const List<Offset> _kMapDots = [
  Offset(0.0556, 0.1076),
  Offset(0.1042, 0.1114),
  Offset(0.1418, 0.1120),
  Offset(0.2184, 0.1105),
  Offset(0.2562, 0.1092),
  Offset(0.3556, 0.1075),
  Offset(0.4372, 0.1077),
  Offset(0.5837, 0.1072),
  Offset(0.7053, 0.1061),
  Offset(0.8626, 0.1056),
  Offset(0.9260, 0.1066),
  Offset(0.9659, 0.1134),
  Offset(0.0037, 0.1190),
  Offset(0.1801, 0.1173),
  Offset(0.5463, 0.1183),
  Offset(0.6263, 0.1205),
  Offset(0.6670, 0.1200),
  Offset(0.3958, 0.1343),
  Offset(0.3090, 0.1457),
  Offset(0.9981, 0.1533),
  Offset(0.0886, 0.1649),
  Offset(0.3681, 0.1617),
  Offset(0.2397, 0.1732),
  Offset(0.5806, 0.1668),
  Offset(0.9189, 0.1691),
  Offset(0.0559, 0.1911),
  Offset(0.1331, 0.1900),
  Offset(0.3287, 0.1875),
  Offset(0.5236, 0.1947),
  Offset(0.5533, 0.1978),
  Offset(0.9490, 0.1958),
  Offset(0.2758, 0.2125),
  Offset(0.8926, 0.2105),
  Offset(0.4948, 0.2236),
  Offset(0.3338, 0.2449),
  Offset(0.5386, 0.2614),
  Offset(0.5773, 0.2617),
  Offset(0.8712, 0.2619),
  Offset(0.1549, 0.2728),
  Offset(0.3021, 0.2696),
  Offset(0.6135, 0.2712),
  Offset(0.8370, 0.2730),
  Offset(0.5010, 0.2758),
  Offset(0.1752, 0.3215),
  Offset(0.2790, 0.3169),
  Offset(0.5552, 0.3244),
  Offset(0.5892, 0.3271),
  Offset(0.2356, 0.3386),
  Offset(0.4670, 0.3440),
  Offset(0.8382, 0.3425),
  Offset(0.6529, 0.3518),
  Offset(0.1943, 0.3728),
  Offset(0.6033, 0.3834),
  Offset(0.7549, 0.3762),
  Offset(0.8079, 0.3811),
  Offset(0.7021, 0.3859),
  Offset(0.7298, 0.4035),
  Offset(0.2249, 0.4077),
  Offset(0.6374, 0.4189),
  Offset(0.2567, 0.4289),
  Offset(0.4539, 0.4321),
  Offset(0.7801, 0.4291),
  Offset(0.3130, 0.4417),
  Offset(0.7160, 0.4549),
  Offset(0.4971, 0.4721),
  Offset(0.6262, 0.4895),
  Offset(0.7882, 0.4931),
  Offset(0.2763, 0.5040),
  Offset(0.3602, 0.5006),
  Offset(0.8858, 0.5105),
  Offset(0.5324, 0.5260),
  Offset(0.4030, 0.5368),
  Offset(0.6077, 0.5355),
  Offset(0.9184, 0.5589),
  Offset(0.2888, 0.5813),
  Offset(0.8485, 0.5811),
  Offset(0.0001, 0.5920),
  Offset(0.6073, 0.5947),
  Offset(0.9968, 0.5917),
  Offset(0.8867, 0.5959),
  Offset(0.3865, 0.6187),
  Offset(0.5374, 0.6173),
  Offset(0.8168, 0.6217),
  Offset(0.9253, 0.6450),
  Offset(0.5912, 0.6473),
  Offset(0.3015, 0.6635),
  Offset(0.3614, 0.6650),
  Offset(0.8728, 0.6816),
  Offset(0.5709, 0.6884),
  Offset(0.8269, 0.6948),
  Offset(0.3368, 0.7141),
  Offset(0.9092, 0.7126),
  Offset(0.2957, 0.7207),
  Offset(0.2911, 0.7856),
];

/// v1.8.2：加密点阵——以真实海岸线 94 点为基础，每点周围生成 4 个固定噪点，
/// 总 ~470 点，大陆轮廓更密实、更「高级」（构建期一次生成，逐帧零分配）。
final List<Offset> _kMapDotsDense = () {
  final rnd = math.Random(7);
  final out = <Offset>[];
  for (final d in _kMapDots) {
    out.add(d);
    for (var i = 0; i < 4; i++) {
      out.add(Offset(
        (d.dx + (rnd.nextDouble() - 0.5) * 0.03).clamp(0.0, 1.0),
        (d.dy + (rnd.nextDouble() - 0.5) * 0.024).clamp(0.0, 1.0),
      ));
    }
  }
  return out;
}();

/// 重点城市节点（10 城：洲际枢纽 + 区域中心，含名称标签）
const List<(String, Offset)> _kCities = [
  ('上海', Offset(0.8374, 0.3265)),
  ('东京', Offset(0.8880, 0.3017)),
  ('香港', Offset(0.8050, 0.3750)),
  ('新加坡', Offset(0.7884, 0.4925)),
  ('法兰克福', Offset(0.5241, 0.2216)),
  ('纽约', Offset(0.2944, 0.2738)),
  ('洛杉矶', Offset(0.1716, 0.3108)),
  ('悉尼', Offset(0.9200, 0.6882)),
  ('迪拜', Offset(0.6535, 0.3600)),
  ('孟买', Offset(0.6860, 0.4200)),
];

/// 洲际数据链路（城市索引对）：纽约↔法兰克福↔迪拜↔孟买↔新加坡↔香港↔上海↔东京、新加坡↔悉尼…
const List<List<int>> _kArcs = [
  [5, 4],
  [4, 8],
  [8, 9],
  [9, 3],
  [3, 2],
  [2, 0],
  [0, 1],
  [3, 7],
  [5, 6],
  [0, 7],
];
