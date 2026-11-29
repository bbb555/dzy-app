import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 首页深空背景：三处氛围光晕 + 90 颗固定星点 + 缓慢自转的「地球」。
///
/// - 光晕：左上靛蓝、右下紫罗兰，连接态（lit=true）时底部浮起一层金色微光
/// - 星点：固定随机种子（42），位置/大小/深浅每次构建一致；
///   [phase] 为 0..1 呼吸相位（真机可接入慢速动画循环，测试传 0 即静态）
/// - 地球：球体经纬网 + 大陆剪影光点，绕竖直轴缓慢自转（自转角 = phase * 2π，
///   测试传 0 即静止帧）；像地球一样🌐转动，连接态（lit=true）球心浮起金色微光
/// - 无 any Timer / Ticker，安全用于 golden 测试
class DeepSpaceBackground extends StatelessWidget {
  final double phase;
  final bool lit;
  /// 数据流相位 0..1（独立快速循环，让数据光点沿弧明显流动）
  final double dataFlow;
  const DeepSpaceBackground(
      {super.key, this.phase = 0, this.lit = false, this.dataFlow = 0});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        size: Size.infinite,
        painter: _DeepSpacePainter(phase: phase, lit: lit, dataFlow: dataFlow),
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

/// 地球「大陆」剪影：经度 -180..180、纬度 -90..90 上的锚点四边形色块，
/// 随自转角统一旋转后画在球体表面（透视投影：越靠边缘越窄）。
class _Continent {
  final List<(double, double)> pts; // (lon, lat)
  final Color color;
  const _Continent(this.pts, this.color);
}

class _DeepSpacePainter extends CustomPainter {
  final double phase;
  final bool lit;
  final double dataFlow;
  final math.Random _rnd = math.Random(42);
  late final List<_Star> _stars =
      List.generate(90, (_) => _Star(_rnd));

  _DeepSpacePainter(
      {required this.phase, required this.lit, this.dataFlow = 0});

  // 自转角（弧度），phase=0 时静止；phase 每 +1 转一整圈
  double get _rot => phase * math.pi * 2;

  // 全球枢纽城市 (lon, lat)
  static const List<(double, double)> _cities = [
    (121.5, 31.2), // 0 上海
    (114.1, 22.3), // 1 香港
    (139.7, 35.7), // 2 东京
    (103.8, 1.35), // 3 新加坡
    (72.9, 19.1), // 4 孟买
    (55.3, 25.3), // 5 迪拜
    (8.7, 50.1), // 6 法兰克福
    (-74.0, 40.7), // 7 纽约
    (-118.2, 34.0), // 8 洛杉矶
    (151.2, -33.9), // 9 悉尼
  ];

  // 数据传输弧线：全球节点间的「大圆航线」光弧 + 沿弧流动的数据光点
  static const List<(int, int)> _links = [
    (0, 1), (0, 2), (1, 3), (3, 6), (2, 8), (6, 7),
    (5, 3), (1, 6), (9, 0), (8, 6),
  ];

  // 大陆色块锚点（每块 4-5 个经纬点，组成简单轮廓）
  static final List<_Continent> _continents = [
    // 亚欧大陆
    const _Continent([
      (30, 45), (60, 55), (100, 50), (120, 35), (95, 20), (70, 25),
    ], Color(0x883FB25E)),
    // 非洲
    const _Continent([
      (-5, 35), (20, 35), (35, 15), (25, -5), (10, 10),
    ], Color(0x8877B55A)),
    // 北美洲
    const _Continent([
      (-130, 55), (-80, 60), (-60, 40), (-85, 25), (-110, 30),
    ], Color(0x8836A86B)),
    // 南美洲
    const _Continent([
      (-80, 10), (-50, 5), (-38, -20), (-60, -40), (-75, -15),
    ], Color(0x8842A95B)),
    // 澳洲
    const _Continent([
      (114, -20), (135, -12), (150, -30), (135, -40), (118, -35),
    ], Color(0x886FB65A)),
  ];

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

    // 3) 自转地球（右上角，深邃蓝色球体 + 经纬网 + 大陆/光点）
    _drawGlobe(canvas, size);
  }

  void _drawGlobe(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w * 0.80, cy = h * 0.20;
    final R = math.min(w, h) * 0.20;
    final rot = _rot;

    // 3.1) 球体大气微光（连接态更暖）
    final halo = Paint()
      ..shader = RadialGradient(
        colors: [
          lit ? const Color(0x6683542B) : const Color(0x3D3E7BD7),
          const Color(0x003E7BD7),
        ],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: R * 1.7));
    canvas.drawCircle(Offset(cx, cy), R * 1.7, halo);

    // 3.2) 球体
    final globeBody = Paint()
      ..shader = RadialGradient(
        colors: const [Color(0xFF0E2C5C), Color(0xFF0A1E3F), Color(0xFF060E1F)],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: R));
    canvas.drawCircle(Offset(cx, cy), R, globeBody);

    // 3.3) 保存并裁剪到球内，画经纬网 + 大陆
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: R)));

    // 球面高光：左上偏置白色柔光，让球体有立体玻璃感（v1.6.9）
    final highlight = Paint()
      ..shader = RadialGradient(
        colors: [
          lit ? const Color(0x38FFE9B8) : const Color(0x26BFE3FF),
          const Color(0x00BFE3FF),
        ],
        stops: const [0.0, 1.0],
      ).createShader(Rect.fromCircle(
          center: Offset(cx - R * 0.42, cy - R * 0.46), radius: R * 1.15));
    canvas.drawCircle(Offset(cx - R * 0.35, cy - R * 0.4), R * 1.1, highlight);

    // 纬线（每 30°，椭圆弧透视）
    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0x665FA8FF);
    for (var lat = -60; lat <= 60; lat += 30) {
      final latR = lat * math.pi / 180;
      final y = cy - R * math.sin(latR);
      final xr = R * math.cos(latR);
      canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, y), width: xr * 2, height: xr * 0.5),
          grid);
    }

    // 经线（每 30°，整体随 rot 旋转）
    for (var lon = 0; lon < 360; lon += 30) {
      final lonR = (lon + rot) % (2 * math.pi);
      final path = Path();
      for (var i = 0; i <= 40; i++) {
        final lat = -90 + i * 4.5;
        final latR = lat * math.pi / 180;
        final x = cx + R * math.cos(latR) * math.cos(lonR);
        final y = cy - R * math.sin(latR);
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, grid);
    }

    // 大陆剪影（随 rot 旋转的色块，透视窄化）
    for (final c in _continents) {
      final path = Path();
      var first = true;
      for (final (lon, lat) in c.pts) {
        final lonR = (lon + rot) * math.pi / 180;
        final latR = lat * math.pi / 180;
        final x = cx + R * math.cos(latR) * math.cos(lonR);
        final y = cy - R * math.sin(latR);
        if (first) {
          path.moveTo(x, y);
          first = false;
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = c.color);
    }

    // 3.4) 数据传输网络：城市间渐变光弧 + 沿弧飞驰的数据彗星
    final linkPaintSoft = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..color = lit
          ? const Color(0x1AFFB84D)
          : const Color(0x144FC3F7);
    for (var i = 0; i < _links.length; i++) {
      final c1 = _cities[_links[i].$1];
      final c2 = _cities[_links[i].$2];
      final (lon1, lat1) = c1;
      final (lon2, lat2) = c2;
      final deltaLon = ((lon2 - lon1 + 540) % 360) - 180;
      final path = Path();
      Offset? last;
      Offset p0 = Offset.zero, p1 = Offset.zero;
      for (var j = 0; j <= 24; j++) {
        final t = j / 24;
        final lon = lon1 + deltaLon * t;
        final lat = lat1 + (lat2 - lat1) * t;
        final p = _proj(cx, cy, R, lon, lat, rot);
        // 只画正面（x 落在球体范围内）
        if (p.dx < cx - R * 0.98 || p.dx > cx + R * 0.98) {
          last = null;
          continue;
        }
        if (j == 0) p0 = p;
        p1 = p;
        if (last == null) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
        last = p;
      }
      if (path.getBounds().width > 0) {
        // 渐变光弧：起点亮、终点稍暗，连接态金色
        final grad = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..shader = ui.Gradient.linear(
            p0,
            p1,
            lit
                ? [const Color(0x99FFE9B8), const Color(0x33FFB84D)]
                : [const Color(0x9E7FD0FF), const Color(0x334FC3F7)],
          );
        canvas.drawPath(path, linkPaintSoft);
        canvas.drawPath(path, grad);
        // 数据彗星：亮头 + 拖尾（沿弧方向 5 段递减），速度快于自转
        for (var k = 0; k < 5; k++) {
          final dt = (dataFlow - k * 0.028 + i * 0.13) % 1.0;
          final lon = lon1 + deltaLon * dt;
          final lat = lat1 + (lat2 - lat1) * dt;
          final q = _proj(cx, cy, R, lon, lat, rot);
          if (q.dx < cx - R * 0.98 || q.dx > cx + R * 0.98) continue;
          final fade = (5 - k) / 5;
          canvas.drawCircle(
              q,
              0.6 + 1.3 * fade,
              Paint()
                ..color = (lit
                        ? const Color(0xFFFFE9B8)
                        : const Color(0xFFCFE8FF))
                    .withValues(alpha: 0.85 * fade));
        }
      }
    }

    // 3.5) 枢纽城市光点（自转后若在正面则显示）
    for (final (lon, lat) in _cities) {
      _dot(canvas, cx, cy, R, lon, lat, rot, lit);
    }

    canvas.restore();

    // 3.6) 环绕轨道环：科技感斜椭圆光轨 + 绕行卫星（v1.6.9）
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = lit
          ? const Color(0x59FFD98A)
          : const Color(0x333E7BD7);
    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(-0.42); // 轨道倾角
    canvas.drawOval(Rect.fromCenter(
        center: Offset.zero, width: R * 2.42, height: R * 0.92), ring);
    // 轨道上两枚卫星：随 phase 沿椭圆轨道移动（快于自转）
    const glow = Color(0x80FFE9B8);
    final sa = phase * math.pi * 6; // 一圈自转 = 卫星绕 3 圈
    for (final ang in [sa, sa + math.pi]) {
      final px = math.cos(ang) * R * 1.21;
      final py = math.sin(ang) * R * 0.46;
      canvas.drawCircle(Offset(px, py), 2.2,
          Paint()..color = lit ? glow : const Color(0x66CFE8FF));
      canvas.drawCircle(Offset(px, py), 5.0,
          Paint()..color = (lit ? const Color(0x4DFFD98A) : const Color(0x263E7BD7)));
    }
    canvas.restore();
  }

  void _dot(Canvas canvas, double cx, double cy, double R, double lon,
      double lat, double rot, bool lit) {
    final p = _proj(cx, cy, R, lon, lat, rot);
    if (p.dx < cx - R || p.dx > cx + R) return; // 转到背面不画
    canvas.drawCircle(
        p,
        2.2,
        Paint()
          ..color = lit
              ? const Color(0xFFFFD98A)
              : const Color(0xFF7FB8FF));
    canvas.drawCircle(
        p,
        5.0,
        Paint()
          ..color = (lit ? const Color(0x73FFD98A) : const Color(0x3D7FB8FF))
              .withValues(alpha: 0.55));
  }

  // 经纬 → 球面透视投影（与经纬网/大陆同一投影）
  Offset _proj(double cx, double cy, double R, double lon, double lat, double rot) {
    final lonR = (lon + rot) * math.pi / 180;
    final latR = lat * math.pi / 180;
    return Offset(cx + R * math.cos(latR) * math.cos(lonR),
        cy - R * math.sin(latR));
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
      old.phase != phase || old.lit != lit || old.dataFlow != dataFlow;
}