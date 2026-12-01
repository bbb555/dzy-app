import 'dart:async';
import 'diag_screen.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/subscription_service.dart';
import '../utils/node_region.dart';
import '../models/notice.dart';
import '../services/carrier_service.dart';
import '../services/connection_supervisor.dart';
import '../services/traffic_speed_service.dart';
import '../services/usage_service.dart';
import '../services/user_data_service.dart';
import '../services/v2ray_service.dart';
import '../theme/app_colors.dart';
import '../widgets/carrier_badge.dart';
import '../widgets/connect_orb.dart';
import '../widgets/dz_ui.dart';
import '../widgets/starfield.dart';

/// 首页 · 连接
class HomeDashboard extends StatefulWidget {
  final VoidCallback onConnectPressed;
  final Future<void> Function()? onReconnectRequested;
  final VoidCallback? onOpenNodes;
  final VoidCallback? onOpenHistory;
  final bool isConnected;
  final bool isConnecting;
  final bool isError;
  final String statusMessage;
  final String? nodeName;
  final int? nodeLatency;
  final int? liveLatency;
  final int? nodeBandwidth;
  final String? nodeProtocol;
  final bool autoMode;

  /// v1.5.15：视频优先开关（自动选择时优先挑大带宽线路）
  final bool videoFirst;
  final ValueChanged<bool>? onVideoFirstChanged;

  /// v1.3.0 细分连接阶段（为 null 时按 isConnected/isConnecting/isError 推导，兼容旧调用）
  final ConnPhase? phase;

  /// v1.6.8：当前真实运营商（null = 启动时自动探测）——仅用于首页「累计用量」
  /// 卡 sub 展示；预览测试可注入固定值
  final String? carrier;

  /// 全部线路不可用时「刷新线路并重试」
  final Future<void> Function()? onRefreshAndRetry;

  const HomeDashboard({
    super.key,
    required this.onConnectPressed,
    this.onReconnectRequested,
    this.onOpenNodes,
    this.onOpenHistory,
    required this.isConnected,
    this.isConnecting = false,
    this.isError = false,
    this.statusMessage = '',
    this.nodeName,
    this.nodeLatency,
    this.liveLatency,
    this.nodeBandwidth,
    this.nodeProtocol,
    this.autoMode = true,
    this.videoFirst = false,
    this.onVideoFirstChanged,
    this.phase,
    this.onRefreshAndRetry,
    this.carrier,
  });

  @override
  State<HomeDashboard> createState() => _HomeDashboardState();
}

class _HomeDashboardState extends State<HomeDashboard> {
  final _usage = UsageService.instance;
  DateTime? _connectedAt;
  String? _carrier;

  @override
  void initState() {
    super.initState();
    if (widget.isConnected) _connectedAt = DateTime.now();
    Future.delayed(const Duration(milliseconds: 1200), _checkNotice);
    // v1.6.9：光球下方「当前真实网络」徽章（判定走物理网络，不受 VPN 影响）
    _carrier = widget.carrier;
    _detectCarrier();
  }

  /// 探测当前真实运营商；失败保留 widget.carrier 兜底
  void _detectCarrier() {
    unawaited(CarrierService.instance.current().then((c) {
      if (!mounted) return;
      final v = c ?? widget.carrier;
      if (v != null && _carrier != v) setState(() => _carrier = v);
    }));
  }

  @override
  void didUpdateWidget(covariant HomeDashboard old) {
    super.didUpdateWidget(old);
    if (!old.isConnected && widget.isConnected) {
      _connectedAt = DateTime.now();
      TrafficSpeedService.instance.resetSession();
    } else if (!widget.isConnected) {
      _connectedAt = null;
    }
  }

  ConnPhase get _phase {
    final p = widget.phase;
    if (p != null) return p;
    if (widget.isConnecting) {
      return widget.statusMessage.contains('断开')
          ? ConnPhase.disconnecting
          : ConnPhase.connecting;
    }
    if (widget.isConnected) return ConnPhase.connected;
    if (widget.isError) return ConnPhase.error;
    return ConnPhase.idle;
  }

  OrbState get _orbState {
    final p = _phase;
    if (p.busy) return OrbState.connecting;
    if (p.online) return OrbState.connected;
    if (p.failed) return OrbState.error;
    return OrbState.idle;
  }


  /// 界面展示用：把底层异常文本收敛成用户能看懂的提示
  String get _friendlyError {
    final m = widget.statusMessage.trim();
    if (m.isEmpty) return '轻触光球重试，或切换线路';
    if (m.contains('Exception') || m.contains('Error') || m.length > 60) {
      return '连接出错，请切换线路或稍后重试';
    }
    return m;
  }

  String get _headline {
    switch (_phase) {
      case ConnPhase.disconnecting:
        return '正在断开连接';
      case ConnPhase.connecting:
        return '正在建立安全连接';
      case ConnPhase.verifying:
        return '正在验证网络';
      case ConnPhase.switching:
        return '线路不可用，正在切换';
      case ConnPhase.connected:
        return '已安全连接';
      case ConnPhase.degraded:
        return '网络连接不稳定';
      case ConnPhase.allFailed:
        return '全部线路不可用';
      case ConnPhase.offline:
        return '手机网络不可用';
      case ConnPhase.vpnDenied:
        return '未获得 VPN 授权';
      case ConnPhase.error:
        return '连接未成功';
      case ConnPhase.idle:
        return '尚未连接';
    }
  }

  /// 连接 / 验证 / 切换中可以点光球取消
  bool get _cancellable =>
      _phase == ConnPhase.connecting ||
      _phase == ConnPhase.verifying ||
      _phase == ConnPhase.switching;

  String get _hint {
    switch (_phase) {
      case ConnPhase.connecting:
      case ConnPhase.verifying:
      case ConnPhase.switching:
        final m = widget.statusMessage.isNotEmpty ? widget.statusMessage : '请稍候…';
        // 授权弹窗提示等较长文案不追加
        return m.characters.length <= 18 ? '$m · 轻触可取消' : m;
      case ConnPhase.disconnecting:
        return widget.statusMessage.isNotEmpty ? widget.statusMessage : '请稍候…';
      case ConnPhase.connected:
        return '轻触光球即可断开';
      case ConnPhase.degraded:
        return widget.statusMessage.isNotEmpty
            ? widget.statusMessage
            : '正在自动检测，可手动切换线路';
      case ConnPhase.allFailed:
      case ConnPhase.offline:
      case ConnPhase.vpnDenied:
      case ConnPhase.error:
        return _friendlyError;
      case ConnPhase.idle:
        return '轻触光球，即刻畅连全球';
    }
  }

  /// 状态副标题（与官网 / App 下载页口径一致）
  String get _subline {
    switch (_phase) {
      case ConnPhase.disconnecting:
        return '正在安全关闭加密通道';
      case ConnPhase.connecting:
        return '全节点并发测速 · 自动锁定最快线路';
      case ConnPhase.verifying:
        return '实测能访问外网后才显示已连接';
      case ConnPhase.switching:
        return '自动为你换到下一条最快线路';
      case ConnPhase.degraded:
        return '后台持续检测 · 恢复后自动继续';
      case ConnPhase.allFailed:
        return '已自动同步最新线路';
      case ConnPhase.offline:
        return '请检查 Wi-Fi 或移动数据';
      case ConnPhase.vpnDenied:
        return '加速需要系统 VPN 权限';
      case ConnPhase.error:
        return '断线无感秒切 · 换条线路再出发';
      case ConnPhase.connected:
      case ConnPhase.idle:
        return '无需输入订阅 · 一键连接全球';
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final top = mq.padding.top;
    // 底部为悬浮导航（64 高 + 18 间距）与系统导航栏留出空间
    final bottomReserve = mq.padding.bottom + 64 + 18 + 20;
    final st = _orbState;
    return Stack(
      children: [
        // v1.6.9 背景：点阵世界地图 + 城市节点 + 洲际数据流
        // （未连接：冷白缓慢流动；已连接：转金、流速加快、光点更亮）
        Positioned.fill(
          child: GlobeNetworkBackground(lit: st == OrbState.connected),
        ),
        LayoutBuilder(
          builder: (context, box) {
        final compact = box.maxHeight < 850;
        final avail = box.maxHeight - top - 10 - bottomReserve;
        // 光球随宽度与可用高度自适应：一屏看全优先，光球不过大（队长要求）
        final orb = math
            .min(box.maxWidth * 0.40, avail * (compact ? 0.185 : 0.24))
            .clamp(compact ? 84.0 : 112.0, compact ? 108.0 : 122.0);
        final gap = compact ? 5.0 : 10.0;
        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
              DzSpace.page, top + 12, DzSpace.page, bottomReserve),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0, avail)),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // ── 顶栏 ──
                Entrance(
                  child: Row(
                    children: [
                      const BrandMark(height: 34),
                      const Spacer(),
                      GlassIconButton(
                        icon: Icons.tune_rounded,
                        tooltip: '路由模式',
                        onTap: () => _showModeSheet(context),
                      ),
                      const SizedBox(width: 10),
                      GlassIconButton(
                        icon: Icons.language_rounded,
                        tooltip: '切换线路',
                        onTap: widget.onOpenNodes,
                      ),
                    ],
                  ),
                ),
                Column(
                  children: [
                    SizedBox(height: gap),
                    // ── 状态标题 ──
                    Entrance(
                      delayMs: 80,
                      child: Column(
                        children: [
                          AnimatedSwitcher(
                            duration: DzMotion.base,
                            transitionBuilder: _fadeUp,
                            child: Row(
                              key: ValueKey(_phase.name),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                PulseDot(
                                  color: _phase == ConnPhase.degraded
                                      ? AppColors.gold
                                      : switch (st) {
                                    OrbState.connected => AppColors.success,
                                    OrbState.connecting => AppColors.gold,
                                    OrbState.error => AppColors.danger,
                                    OrbState.idle => AppColors.textTertiary,
                                  },
                                  active: st != OrbState.idle,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: ShaderMask(
                                    shaderCallback: (bounds) => LinearGradient(
                                      colors: [
                                        AppColors.goldLight,
                                        Colors.white,
                                        AppColors.goldDeep,
                                      ],
                                      stops: const [0.0, 0.5, 1.0],
                                    ).createShader(bounds),
                                    blendMode: BlendMode.srcATop,
                                    child: Text(
                                      _headline,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DzText.title.copyWith(
                                          fontSize: compact ? 18 : 24,
                                          color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 16),
                            child: AnimatedSwitcher(
                              duration: DzMotion.base,
                              child: _phase == ConnPhase.connected &&
                                      _connectedAt != null
                                  ? _SessionTimer(
                                      key: const ValueKey('timer'),
                                      since: _connectedAt!)
                                  : Text(
                                      _subline,
                                      key: ValueKey(_subline),
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: DzText.caption
                                          .copyWith(letterSpacing: 1),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: compact ? 0 : 4),
                    // ── 连接球 ──
                    Entrance(
                      delayMs: 160,
                      dy: 30,
                      child: _OrbHalo(
                        state: st,
                        size: orb,
                        compact: compact,
                        child: ConnectOrb(
                          state: st,
                          size: orb,
                          onTap: widget.onConnectPressed,
                          tapWhileBusy: _cancellable,
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 2 : 6),
                    // ── v1.5.8：线路质量行（地区 / 实时延迟 / 实测带宽）──
                    if (_phase == ConnPhase.connected &&
                        widget.nodeName != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Entrance(
                          delayMs: 240,
                          dy: 14,
                          child: _LineQualityRow(
                            name: widget.nodeName!,
                            lat: widget.liveLatency ?? widget.nodeLatency,
                            live: widget.liveLatency != null,
                            bw: widget.nodeBandwidth,
                            entry: widget.nodeLatency,
                          ),
                        ),
                      ),
                    SizedBox(height: compact ? 2 : 4),
                    AnimatedSwitcher(
                      duration: DzMotion.base,
                      transitionBuilder: _fadeUp,
                      child: _phase == ConnPhase.connected
                          ? SpeedMeter(
                              key: const ValueKey('speed'),
                              fallback: _hint,
                              compact: compact,
                              note: widget.statusMessage.contains('已自动切换')
                                  ? widget.statusMessage
                                  : null)
                          : Column(
                              key: ValueKey('hint$_hint'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _hint,
                                  textAlign: TextAlign.center,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: DzText.body.copyWith(
                                    color: st == OrbState.error
                                        ? AppColors.danger
                                        : _phase == ConnPhase.degraded
                                            ? AppColors.gold
                                            : AppColors.textSecondary,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                                if (_phase == ConnPhase.allFailed ||
                                    _phase == ConnPhase.error ||
                                    _phase == ConnPhase.vpnDenied) ...[
                                  const SizedBox(height: 6),
                                  _RetryChip(
                                    label: '连接诊断',
                                    onTap: () => Navigator.push(
                                        context, DiagScreen.route()),
                                  ),
                                ],
                                if (_phase == ConnPhase.allFailed &&
                                    widget.onRefreshAndRetry != null) ...[
                                  const SizedBox(height: 10),
                                  _RetryChip(
                                    label: '刷新线路并重试',
                                    onTap: () => widget.onRefreshAndRetry!(),
                                  ),
                                ],
                                if (_phase == ConnPhase.error &&
                                    SubscriptionService.isBlockingNotice(
                                        widget.statusMessage)) ...[
                                  const SizedBox(height: 10),
                                  _RetryChip(
                                    label: '前往官网续费',
                                    onTap: () =>
                                        openSite(SiteLinks.renew, context),
                                  ),
                                ],
                                if (_phase == ConnPhase.offline) ...[
                                  const SizedBox(height: 10),
                                  _RetryChip(
                                    label: '重新连接',
                                    onTap: widget.onConnectPressed,
                                  ),
                                ],
                                if (_phase == ConnPhase.degraded &&
                                    widget.onOpenNodes != null) ...[
                                  const SizedBox(height: 10),
                                  _RetryChip(
                                    label: '手动切换线路',
                                    onTap: widget.onOpenNodes!,
                                  ),
                                ],
                              ],
                            ),
                    ),
                    // ── v1.6.9：当前真实网络徽章（轻触光球文字下方）──
                    Padding(
                      padding: EdgeInsets.only(top: compact ? 8 : 12),
                      child: Entrance(
                        delayMs: 200,
                        dy: 10,
                        child: Center(
                          child: CarrierBadge(
                            carrier: _carrier,
                            lit: _phase == ConnPhase.connected,
                            compact: compact,
                            onTap: _detectCarrier,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: gap),
                  ],
                ),
                Column(
                  children: [
                    SizedBox(height: gap),
                    // ── 今日概览：用量 / 在线 / 线路 / 延迟 ──
                    Entrance(
                        delayMs: 230, dy: 16, child: _buildOverviewGrid()),
                    SizedBox(height: gap),
                    // ── 当前线路 ──
                    Entrance(delayMs: 260, child: _buildNodeCard(compact)),
                    const SizedBox(height: 6),
                    Entrance(delayMs: 340, child: _buildInfoRow()),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
      ],
    );
  }

  static Widget _fadeUp(Widget child, Animation<double> a) {
    final c = CurvedAnimation(parent: a, curve: DzMotion.ease);
    return FadeTransition(
      opacity: c,
      child: SlideTransition(
        position:
            Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(c),
        child: child,
      ),
    );
  }

  Widget _buildNodeCard(bool compact) {
    final name = widget.nodeName;
    final auto = widget.autoMode;
    final hasNode = name != null && name.isNotEmpty;
    // 去掉名称里随巡检变化的「实测速率」，首页只显示地区与线路编号
    final title =
        hasNode ? NodeLabel.stableKey(name) : (auto ? '毫秒级智能选线' : '未选择线路');
    // v1.5.8：实时出网探测延迟优先（健康检查周期刷新），否则用连接前测速值
    final lat = widget.liveLatency ?? widget.nodeLatency;
    final live = widget.liveLatency != null;
    final bw = widget.nodeBandwidth;
    return GlassCard(
      onTap: widget.onOpenNodes,
      gold: widget.isConnected,
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 8),
      child: Row(
        children: [
          _Monogram(text: hasNode ? name : '智', lit: widget.isConnected),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // v1.5.15：chip 行右侧加「视频优先」紧凑开关。
                // 自适应断点：极窄（<120dp）放不下时整体隐藏，开关仍可在节点弹窗里切换；
                // 窄屏（<230dp）开关退化为仅图标；宽屏（≥320dp）才显示「断线无感秒切」文字提示。
                LayoutBuilder(
                    builder: (context, c) {
                      final showToggle = c.maxWidth >= 120;
                      final compactToggle = c.maxWidth < 230;
                      final showHint = auto &&
                          hasNode &&
                          c.maxWidth >= 320;
                      // v1.5.15：极窄（<96dp，320dp 屏级别）连 chip 都放不下时只留开关，
                      // 否则 chip+开关一行会 RenderFlex 溢出；选择模式在节点弹窗仍可见。
                      final showChip = c.maxWidth >= 96;
                      return Row(
                        children: [
                          if (showChip)
                            _Chip(
                              label: auto ? '自动选择' : '手动选择',
                              icon: auto
                                  ? Icons.auto_awesome_rounded
                                  : Icons.touch_app_rounded,
                              gold: auto,
                            ),
                          if (showHint) ...[
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text('断线无感秒切',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      DzText.caption.copyWith(fontSize: 11)),
                            ),
                          ],
                          const Spacer(),
                          if (showToggle && widget.onOpenHistory != null) ...[
                            // v1.5.8：连接/切换记录入口（图标）
                            Pressable(
                              onTap: widget.onOpenHistory,
                              child: Icon(Icons.history_rounded,
                                  size: 13, color: AppColors.textSecondary),
                            ),
                            const SizedBox(width: 8),
                          ],
                          if (showToggle)
                            _VideoFirstToggle(
                              value: widget.videoFirst,
                              compact: compactToggle,
                              onChanged: widget.onVideoFirstChanged,
                            ),
                        ],
                      );
                    }),
                const SizedBox(height: 6),
                AnimatedSwitcher(
                  duration: DzMotion.base,
                  transitionBuilder: _fadeUp,
                  child: FittedBox(
                    key: ValueKey('t-$title'),
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      maxLines: 1,
                      style: DzText.headline.copyWith(
                        fontSize: compact ? 12.5 : 16,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (lat != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    CountUp(
                      value: lat.toDouble(),
                      format: (v) => v.round().toString(),
                      style: DzText.metric.copyWith(
                        color: AppColors.latency(lat),
                        fontSize: compact ? 15 : 22,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Text('ms',
                        style: DzText.caption
                            .copyWith(color: AppColors.latency(lat))),
                    // v1.5.8：实时探测徽标（健康检查周期刷新）
                    if (live) ...[
                      const SizedBox(width: 4),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: AppColors.success,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                )
              else
                Text('— ms',
                    style: DzText.metricSmall
                        .copyWith(color: AppColors.textTertiary)),
              // v1.5.9：入口延迟在概览网格已展示，此处不再重复
              const SizedBox(height: 4),
              // v1.5.8：实测带宽徽章（来自巡检实测，如 193M）
              if (bw != null) ...[
                Text('▲ ${bw}M',
                    style: DzText.caption.copyWith(
                        fontSize: 11, color: AppColors.success)),
                const SizedBox(height: 4),
              ],
              Row(
                children: [
                  Text('切换',
                      style: DzText.caption.copyWith(fontSize: 10.5)),
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right_rounded,
                      size: 14, color: AppColors.textTertiary),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow() {
    final mode = V2rayService().routingMode;
    final proto = (widget.nodeProtocol ?? 'vless').toUpperCase();
    return Row(
      children: [
        Expanded(
          child: _MiniTile(
            icon: mode == ProxyRoutingMode.rule
                ? Icons.alt_route_rounded
                : Icons.public_rounded,
            label: '路由模式',
            value: mode == ProxyRoutingMode.rule ? '智能分流' : '全局代理',
            onTap: () => _showModeSheet(context),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _MiniTile(
            icon: Icons.shield_moon_outlined,
            label: '$proto 加密',
            value: 'TLS 1.3',
          ),
        ),
      ],
    );
  }

  // ── 路由模式 ─────────────────────────────────────────
  void _showModeSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) {
        var mode = V2rayService().routingMode;
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            Widget option(
                ProxyRoutingMode m, IconData icon, String title, String desc) {
              final sel = mode == m;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  blur: false,
                  gold: sel,
                  padding: const EdgeInsets.all(16),
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (sel) return;
                    await V2rayService().setRoutingMode(m);
                    if (mounted) setState(() {});
                    await _requestReconnectIfNeeded();
                  },
                  child: Row(
                    children: [
                      Icon(icon,
                          color:
                              sel ? AppColors.gold : AppColors.textSecondary),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: DzText.headline),
                            const SizedBox(height: 2),
                            Text(desc, style: DzText.caption),
                          ],
                        ),
                      ),
                      AnimatedOpacity(
                        duration: DzMotion.fast,
                        opacity: sel ? 1 : 0,
                        child: const Icon(Icons.check_circle_rounded,
                            color: AppColors.gold),
                      ),
                    ],
                  ),
                ),
              );
            }

            return DzSheet(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SheetHandle(),
                      const SizedBox(height: 6),
                      const Text('路由模式', style: DzText.title),
                      const SizedBox(height: 4),
                      const Text('切换后自动重连生效，无需任何设置', style: DzText.caption),
                      const SizedBox(height: 16),
                      option(ProxyRoutingMode.rule, Icons.alt_route_rounded,
                          '智能分流（推荐）', '国内网站直连不绕路，海外流量走专线'),
                      option(ProxyRoutingMode.global, Icons.public_rounded,
                          '全局代理', '除局域网外，全部流量经加密专线'),
                      if (!Platform.isAndroid && !Platform.isIOS)
                        GlassCard(
                          blur: false,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          child: Row(
                            children: [
                              const Icon(Icons.router_rounded,
                                  color: AppColors.textSecondary),
                              const SizedBox(width: 14),
                              const Expanded(
                                  child:
                                      Text('TUN 模式', style: DzText.headline)),
                              Switch(
                                value: V2rayService().tunEnabled,
                                onChanged: (v) async {
                                  await V2rayService().setTunEnabled(v);
                                  setSheet(() {});
                                  await _requestReconnectIfNeeded();
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _requestReconnectIfNeeded() async {
    if (!widget.isConnected) return;
    if (widget.onReconnectRequested != null) {
      await widget.onReconnectRequested!();
      return;
    }
    widget.onConnectPressed();
    await Future.delayed(const Duration(milliseconds: 600));
    widget.onConnectPressed();
  }

  // ── 公告 ─────────────────────────────────────────────
  Future<void> _checkNotice() async {
    try {
      final data = await UserDataService().getNotices();
      if (data.isEmpty) return;
      final latest = Notice.fromJson(data.first);
      final prefs = await SharedPreferences.getInstance();
      final lastReadId = prefs.getInt('last_read_notice_id') ?? 0;
      if (latest.id > lastReadId && mounted) _showNotice(latest);
    } catch (e) {
      debugPrint('Fetching notice failed: $e');
    }
  }

  void _showNotice(Notice notice) {
    showDzDialog(
      context,
      builder: (ctx) => DzDialog(
        title: notice.title,
        icon: Container(
          width: 52,
          height: 52,
          decoration: const BoxDecoration(
              shape: BoxShape.circle, gradient: AppColors.goldGradient),
          child: const Icon(Icons.campaign_rounded, color: AppColors.onGold),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: SingleChildScrollView(
            child:
                Text(notice.content, style: DzText.body.copyWith(height: 1.7)),
          ),
        ),
        actions: [
          GoldButton(
            label: '我知道了',
            height: 48,
            onPressed: () async {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setInt('last_read_notice_id', notice.id);
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }
  // ── v1.5.9：今日概览（2×2 指标卡，始终可见）──
  Widget _buildOverviewGrid() {
    final st = _orbState;
    return ValueListenableBuilder<UsageStats?>(
      valueListenable: _usage.stats,
      builder: (context, us, _) {
        final u = us ?? const UsageStats();
        final total = u.totalUp + u.totalDown;
        final connected = st == OrbState.connected && _connectedAt != null;
        final dur = _connectedAt != null
            ? DateTime.now().difference(_connectedAt!)
            : Duration.zero;
        // v1.5.9：入口延迟（连接前巡检测速）与线路延迟（隧道内真实出网探测）分开展示
        final live = widget.liveLatency;
        final entry = widget.nodeLatency;
        final lat = live ?? entry;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // v1.8.2：首格跨列大卡（累计用量，高 84、数字 22）
            _OverviewTile(
              icon: Icons.data_usage_rounded,
              label: '累计用量',
              value: formatBytes(total),
              wide: true,
              sub: total > 0
                  ? '↑${formatBytes(u.totalUp)} ↓${formatBytes(u.totalDown)}'
                  : '隧道流量明细',
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                _OverviewTile(
                  icon: Icons.timer_outlined,
                  label: '本次在线',
                  value: connected ? _fmtDur(dur) : '--:--',
                ),
                const SizedBox(width: 8),
                _OverviewTile(
                  icon: Icons.router_outlined,
                  label: '当前线路',
                  value: widget.nodeName ?? '自动优选',
                ),
              ],
            ),
            const SizedBox(height: 4),
            // v1.8.2：线路延迟跨列宽条，副行展示入口/真实出网双源
            _OverviewTile(
              icon: Icons.speed_rounded,
              label: live != null ? '线路延迟' : '入口延迟',
              value: lat != null ? '$lat ms' : '--',
              wide: true,
              sub: live != null
                  ? (entry != null ? '入口 $entry ms · 真实出网' : '真实出网探测值')
                  : null,
            ),
          ],
        );
      },
    );
  }

  static String _fmtDur(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

}

class _SessionTimer extends StatefulWidget {
  final DateTime since;
  const _SessionTimer({super.key, required this.since});

  @override
  State<_SessionTimer> createState() => _SessionTimerState();
}

class _SessionTimerState extends State<_SessionTimer> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = DateTime.now().difference(widget.since);
    String two(int v) => v.toString().padLeft(2, '0');
    final s =
        '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
    return Text(
      '已守护 $s',
      style: DzText.metricSmall
          .copyWith(color: AppColors.gold, letterSpacing: 1.2),
    );
  }
}

class _Monogram extends StatelessWidget {
  final String text;
  final bool lit;
  const _Monogram({required this.text, required this.lit});

  @override
  Widget build(BuildContext context) {
    final ch = text.characters.isEmpty ? '云' : text.characters.first;
    return AnimatedContainer(
      duration: DzMotion.slow,
      curve: DzMotion.ease,
      width: 48,
      height: 48,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: lit
            ? AppColors.goldGradient
            : const LinearGradient(
                colors: [Color(0x26E8C987), Color(0x0DE8C987)]),
        border: Border.all(color: const Color(0x55E8C987)),
      ),
      child: Text(
        ch,
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: lit ? AppColors.onGold : AppColors.gold,
        ),
      ),
    );
  }
}

/// v1.5.15：「视频优先」紧凑开关（首页连接卡 chip 行）。
/// [compact] 为 true 时只显示状态图标（小屏 / 大字体下不挤压同行其他信息，颜色即状态）。
class _VideoFirstToggle extends StatelessWidget {
  final bool value;
  final bool compact;
  final ValueChanged<bool>? onChanged;

  const _VideoFirstToggle({
    required this.value,
    required this.compact,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final color = value ? AppColors.gold : AppColors.textSecondary;

    if (compact) {
      return Tooltip(
        message: '视频优先：${value ? '已开启' : '已关闭'}',
        child: Pressable(
          onTap: enabled ? () => onChanged!(!value) : null,
          child: Container(
            height: 28,
            width: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value
                  ? AppColors.gold.withValues(alpha: 0.14)
                  : Colors.white.withValues(alpha: 0.04),
              border: Border.all(
                color: value
                    ? AppColors.gold.withValues(alpha: 0.55)
                    : AppColors.border,
              ),
            ),
            child: Icon(
              value ? Icons.movie_filter_rounded : Icons.movie_filter_outlined,
              size: 15,
              color: color,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.movie_filter_rounded, size: 13, color: color),
        const SizedBox(width: 4),
        Text('视频优先',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DzText.caption.copyWith(
                fontSize: 11.5,
                color: color,
                fontWeight: value ? FontWeight.w600 : FontWeight.w500)),
        // 压缩原生开关尺寸，避免撑高 chip 行（shrinkWrap 去掉多余点按留白）
        Switch(
          value: value,
          onChanged: enabled ? onChanged : null,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool gold;
  const _Chip({required this.label, required this.icon, required this.gold});

  @override
  Widget build(BuildContext context) {
    final c = gold ? AppColors.gold : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: c.withValues(alpha: 0.1),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: c),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  fontSize: 11,
                  color: c,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5)),
        ],
      ),
    );
  }
}

class _MiniTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
  const _MiniTile(
      {required this.icon,
      required this.label,
      required this.value,
      this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
      radius: DzRadius.md,
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: AppColors.gold.withValues(alpha: 0.1),
            ),
            child: Icon(icon, size: 14, color: AppColors.gold),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: DzText.caption.copyWith(fontSize: 10.5)),
                const SizedBox(height: 1),
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DzText.headline.copyWith(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 首页实时网速（仅连接时显示）：↓ 下行 / ↑ 上行，数字平滑滚动；下方小字为本次连接累计。
/// 只在自身可见（所在 Tab 激活 + App 在前台）时轮询，离开即停止。
class SpeedMeter extends StatefulWidget {
  /// 原生侧不支持网速（桌面端等）时显示的文字
  final String fallback;
  final bool compact;

  /// 额外提示（例如「所选线路不可用，已自动切换到 …」）
  final String? note;
  const SpeedMeter(
      {super.key, required this.fallback, this.compact = false, this.note});

  @override
  State<SpeedMeter> createState() => _SpeedMeterState();
}

class _SpeedMeterState extends State<SpeedMeter> with WidgetsBindingObserver {
  final _svc = TrafficSpeedService.instance;
  final _usage = UsageService.instance;
  bool _holding = false;
  bool _tickerOn = true;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final ls = WidgetsBinding.instance.lifecycleState;
    _resumed = ls == null || ls == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerOn = TickerMode.of(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final want = mounted && _tickerOn && _resumed;
    if (want && !_holding) {
      _holding = true;
      _svc.acquire();
      _usage.acquire();
    } else if (!want && _holding) {
      _holding = false;
      _svc.release();
      _usage.release();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_holding) {
      _svc.release();
      _usage.release();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _svc.supported,
      builder: (context, ok, _) {
        if (!ok) {
          return Text(widget.fallback,
              textAlign: TextAlign.center,
              style: DzText.body.copyWith(
                  color: AppColors.textSecondary, letterSpacing: 1.2));
        }
        return ValueListenableBuilder<TrafficSample?>(
          valueListenable: _svc.sample,
          builder: (context, s, _) {
            final v = s ?? TrafficSample.zero;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: 6, vertical: widget.compact ? 2 : 5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: AppColors.glassFill,
                      border: Border.all(color: const Color(0x33E8C987)),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _SpeedCell(
                              icon: Icons.south_rounded,
                              value: v.down,
                              gold: true,
                              label: '下载'),
                          Container(
                              width: 1,
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              color: AppColors.border),
                          _SpeedCell(
                              icon: Icons.north_rounded,
                              value: v.up,
                              gold: false,
                              label: '上传'),
                        ],
                      ),
                    ),
                  ),
                ),
                if (widget.note != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    widget.note!,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DzText.caption
                        .copyWith(fontSize: 11, color: AppColors.gold),
                  ),
                ],
                // 小屏（高度 < 700）只显示速度，省出空间给线路卡片
                if (!widget.compact) ...[
                  const SizedBox(height: 6),
                  ValueListenableBuilder<UsageStats?>(
                    valueListenable: _usage.stats,
                    builder: (context, u, _) => Text(
                      usageLine(u, v),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DzText.caption.copyWith(
                          fontSize: 11,
                          letterSpacing: 0.4,
                          fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

/// 首页用量小字：本次（本次连接，含自动切换）+ 本机累计。原生累计不可用时回退到网速采样的本次累计。
String usageLine(UsageStats? u, TrafficSample v) {
  if (u != null) {
    return '本次 ${formatBytes(u.session)}  ·  本机累计 ${formatBytes(u.total)}';
  }
  return '本次已用  ↓ ${formatBytes(v.totalDown)}  ·  ↑ ${formatBytes(v.totalUp)}';
}

/// v1.5.8：连接球下方的线路质量行——地区 / 延迟 / 实测带宽
/// v1.5.9：延迟拆成「入口」（连接前巡检测速值）与「线路」（隧道内真实出网探测）两段
class _LineQualityRow extends StatelessWidget {
  final String name;
  final int? lat;
  final bool live;
  final int? bw;
  final int? entry;

  const _LineQualityRow(
      {required this.name, this.lat, required this.live, this.bw, this.entry});

  @override
  Widget build(BuildContext context) {
    final region = RegionParser.parse(name);
    final items = <Widget>[
      Text(
        '${region.flag} ${region.name}',
        style: DzText.caption.copyWith(
            color: AppColors.textPrimary, fontWeight: FontWeight.w600),
      ),
      // 入口延迟：连接前对入口做的测速值（可能比真实出网低很多）
      if (entry != null)
        Text('入口 $entry ms',
            style: DzText.caption.copyWith(
                fontSize: 10.5, color: AppColors.textTertiary)),
      // 线路延迟：隧道内真实出网探测（健康检查周期刷新）
      if (lat != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 5,
              height: 5,
              decoration: const BoxDecoration(
                  color: AppColors.success, shape: BoxShape.circle),
            ),
            const SizedBox(width: 4),
            Text(
              entry != null ? '线路 $lat ms' : '$lat ms',
              style: DzText.caption.copyWith(color: AppColors.latency(lat!)),
            ),
            if (live) ...[
              const SizedBox(width: 3),
              Text('实时',
                  style: DzText.caption.copyWith(
                      fontSize: 9.5, color: AppColors.success)),
            ],
          ],
        ),
      if (bw != null)
        Text('▲ $bw M',
            style: DzText.caption.copyWith(color: AppColors.success)),
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 9,
        runSpacing: 3,
        children: items,
      ),
    );
  }
}

class _RetryChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _RetryChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: AppColors.gold.withValues(alpha: 0.12),
          border: Border.all(color: const Color(0x66E8C987)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.refresh_rounded, size: 15, color: AppColors.gold),
            const SizedBox(width: 6),
            Text(label,
                style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.gold,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6)),
          ],
        ),
      ),
    );
  }
}

class _SpeedCell extends StatelessWidget {
  final IconData icon;
  final double value;
  final bool gold;
  final String label;
  const _SpeedCell(
      {required this.icon,
      required this.value,
      required this.gold,
      required this.label});

  @override
  Widget build(BuildContext context) {
    final c = gold ? AppColors.gold : AppColors.textSecondary;
    return Semantics(
      label: '$label速度',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.withValues(alpha: 0.14),
              ),
              child: Icon(icon, size: 13, color: c),
            ),
            const SizedBox(width: 7),
            SizedBox(
              // 固定宽度避免数字跳动时左右抖动；随系统字号放大，超出时等比缩小不换行
              width: MediaQuery.textScalerOf(context).scale(84),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: CountUp(
                  value: value,
                  duration: const Duration(milliseconds: 850),
                  format: formatSpeed,
                  style: DzText.metricSmall.copyWith(
                      fontSize: 14,
                      color: gold ? AppColors.goldLight : AppColors.textPrimary,
                      letterSpacing: 0.2,
                      shadows: [
                        Shadow(
                            color: gold
                                ? const Color(0x59E8C987)
                                : const Color(0x3D8296FF),
                            blurRadius: 10),
                      ]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 光环层：底部金色光晕 + 旋转流光环（科技感，不干扰内部表盘）
class _OrbHalo extends StatefulWidget {
  final OrbState state;
  final double size;
  final bool compact;
  final Widget child;
  const _OrbHalo(
      {required this.state,
      required this.size,
      this.compact = false,
      required this.child});

  @override
  State<_OrbHalo> createState() => _OrbHaloState();
}

class _OrbHaloState extends State<_OrbHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
      vsync: this, duration: const Duration(seconds: 12))
    ..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connected = widget.state == OrbState.connected;
    final haloR = widget.compact ? 1.30 : 1.50;
    return SizedBox(
      width: widget.size * haloR,
      height: widget.size * haloR,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // v1.8.2：舞台光（球下倒影 + 锥形光束），连接态点亮
          CustomPaint(
            size: Size(widget.size * haloR, widget.size * haloR),
            painter: _GodRaysPainter(lit: connected),
          ),
          if (connected)
            Container(
              width: widget.size * 1.38,
              height: widget.size * 1.38,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                      color: Color(0x4DEDC276),
                      blurRadius: 72,
                      spreadRadius: 10),
                ],
              ),
            ),
          RotationTransition(
            turns: _spin,
            child: CustomPaint(
              size: Size.square(widget.size * 1.36),
              painter: _HaloArcPainter(lit: connected),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _HaloArcPainter extends CustomPainter {
  final bool lit;
  _HaloArcPainter({required this.lit});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 6;
    final grad = SweepGradient(
      startAngle: 0,
      endAngle: math.pi * 2,
      colors: [
        const Color(0x00C9A35B),
        lit ? const Color(0xD9F2D9A0) : const Color(0x59E8C987),
        const Color(0x00C9A35B),
        const Color(0x00C9A35B),
      ],
      stops: const [0.0, 0.16, 0.30, 1.0],
    ).createShader(Rect.fromCircle(center: c, radius: r));
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..shader = grad;
    canvas.drawArc(
        Rect.fromCircle(center: c, radius: r), 0, math.pi * 2, false, stroke);
    if (lit) {
      final faint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x26FFFFFF);
      canvas.drawCircle(c, r - 9, faint);
    }
  }

  @override
  bool shouldRepaint(_HaloArcPainter old) => old.lit != lit;
}

/// v1.8.2：舞台光——球下倒影 + 五束锥形光束（连接态点亮、更宽更亮）
class _GodRaysPainter extends CustomPainter {
  final bool lit;
  _GodRaysPainter({required this.lit});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    // 光束从球心下方一点向四周锥形展开
    final sourceY = h * 0.56;
    final base = lit ? 0.20 : 0.10;
    final spread = lit ? 0.30 : 0.24;
    const points = 5;
    for (int i = 0; i < points; i++) {
      final t = i / (points - 1); // 0..1
      final angle = -math.pi * 0.5 + (t - 0.5) * 2 * spread; // 扇形中心角
      final half = 3.0 * math.pi / 180.0; // 每束 6°
      final len = h * (lit ? 0.72 : 0.58);
      final dir = Offset(math.cos(angle), math.sin(angle));
      final p1 = Offset(cx, sourceY) + dir * len;
      final a1 = angle - half, a2 = angle + half;
      final e1 = Offset(cx, sourceY) +
          Offset(math.cos(a1), math.sin(a1)) * (len * 0.9);
      final e2 = Offset(cx, sourceY) +
          Offset(math.cos(a2), math.sin(a2)) * (len * 0.9);
      final path = Path()
        ..moveTo(cx, sourceY)
        ..lineTo(e1.dx, e1.dy)
        ..lineTo(p1.dx + (e2.dx - e1.dx) * 0.5, e2.dy)
        ..lineTo(e2.dx, e2.dy)
        ..close();
      final grad = LinearGradient(
        begin: Alignment(0, 1),
        end: Alignment(0, -1),
        colors: [
          const Color(0x00F2D9A0),
          lit ? const Color(0x66F2D9A0) : const Color(0x33E8C987),
          const Color(0x00F2D9A0),
        ],
      ).createShader(Rect.fromCircle(
          center: Offset(cx, sourceY), radius: len));
      canvas.drawPath(path, Paint()..shader = grad);
    }
    // 倒影：球下方椭圆光斑
    final floorH = h * (lit ? 0.30 : 0.22);
    final floorW = w * (lit ? 0.78 : 0.60);
    final floorY = h * (lit ? 0.86 : 0.84);
    final fl = Rect.fromCenter(
        center: Offset(cx, floorY), width: floorW, height: floorH);
    final fGrad = RadialGradient(
      colors: [
        lit ? const Color(0x59F2D9A0) : const Color(0x2EE8C987),
        const Color(0x14FFFFFF),
        const Color(0x00FFFFFF),
      ],
      stops: const [0.0, 0.45, 1.0],
    ).createShader(fl);
    canvas.drawOval(
        fl,
        Paint()
          ..shader = fGrad
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18));
  }

  @override
  bool shouldRepaint(_GodRaysPainter old) => old.lit != lit;
}

/// 概览小卡：图标 + 标签 + 数值（深空玻璃质感）
class _OverviewTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? sub;
  /// v1.8.2：true = 跨列大卡（不包 Expanded，独占整行）
  final bool wide;
  /// v1.8.2：纵跨列大卡时覆盖最小高度（默认 84）
  final double? height;
  /// v1.8.2：跨列大卡数值字号（默认 22）
  final double? valueSize;
  const _OverviewTile(
      {required this.icon,
      required this.label,
      required this.value,
      this.sub,
      this.wide = false,
      this.height,
      this.valueSize});

  @override
  Widget build(BuildContext context) {
    final Widget card = Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        // v1.6.9：小卡统一最小高度，避免「线路延迟」带 sub 行时比其它卡高
        // v1.8.2：跨列大卡最小高度升高到 84
        constraints: BoxConstraints(minHeight: height ?? (wide ? 48 : 44)),
        decoration: BoxDecoration(
          color: const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x1FFFFFFF)),
        ),
        child: Row(
          children: [
            Icon(icon, size: wide ? 20 : 16, color: AppColors.goldLight),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: DzText.caption.copyWith(
                          fontSize: wide ? 11.5 : 10.5,
                          color: AppColors.textTertiary,
                          letterSpacing: 0.5)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value,
                        maxLines: 1,
                        style: DzText.metric.copyWith(
                            fontSize: valueSize ?? (wide ? 18 : 14),
                            color: AppColors.textPrimary)),
                  ),
                  if (sub != null) ...[
                    const SizedBox(height: 2),
                    Text(sub!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: DzText.caption.copyWith(
                            fontSize: 10.5, color: AppColors.textTertiary)),
                  ],
                ],
              ),
            ),
          ],
        ),
      );

    return wide ? card : Expanded(child: card);
  }
}
