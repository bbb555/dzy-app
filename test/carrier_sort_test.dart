import 'package:flutter_test/flutter_test.dart';
import 'package:flux/models/server_node.dart';
import 'package:flux/services/latency_test_service.dart';

ServerNode _n(String name, int? latency) => ServerNode(
      name: name,
      address: 'h-${name.hashCode}',
      port: 443,
      protocol: 'vless',
      uuid: 'u',
      latency: latency,
    );

List<String> _names(List<ServerNode> nodes) =>
    nodes.map((e) => e.name).toList();

void main() {
  // 关键样本：A 是「电信快 / 联通慢」的全量节点，B 只有联通数据，C 只有移动数据。
  // A.bandwidthMbps = 186（名字里第一个 \d+M，即电信），B = 150，C = 300。
  final a = _n('A 电信实测186M / 联通实测20M', 60);
  final b = _n('B 联通实测150M', 62);
  final c = _n('C 移动实测300M', 61);

  group('carrier = null（v1.6.4 起同样按主带宽优先）', () {
    test('按主带宽排：A(186) > B(150) > C(300)? → 实际 A(186) 与 B/C 同档比带宽', () {
      final out = LatencyTestService.sortByLatency([b, a, c]);
      // 三者同在 60~62ms 一档；带宽 A=186 B=150 C=300 → C 最高，其次 A，再次 B
      expect(_names(out), ['C 移动实测300M', 'A 电信实测186M / 联通实测20M', 'B 联通实测150M']);
    });

    test('显式传 null 与不传参数结果一致（回归保护）', () {
      final list = [b, a, c];
      expect(_names(LatencyTestService.sortByLatency(list)),
          _names(LatencyTestService.sortByLatency(list, carrier: null)));
    });
  });

  group('carrier = 电信', () {
    test('只有 A 有电信数据 → A 进「正常带宽」档，B/C 无本网数据 → A 第一', () {
      final out = LatencyTestService.sortByLatency([b, c, a], carrier: '电信');
      expect(out.first.name, a.name);
      // B(62ms) 比 C(61ms) 慢，无本网数据时靠延迟排队
      expect(_names(out.sublist(1)), ['C 移动实测300M', 'B 联通实测150M']);
    });
  });

  group('carrier = 联通（B 从落后翻到第一）', () {
    test('A 联通实测只有 20M（低带宽档），B 150M（正常档）→ B 第一', () {
      final out = LatencyTestService.sortByLatency([a, b, c], carrier: '联通');
      expect(out.first.name, b.name);
      // 无本网数据的 A/C 靠延迟排队：A(60ms) 在 C(61ms) 之前
      expect(_names(out.sublist(1)), ['A 电信实测186M / 联通实测20M', 'C 移动实测300M']);
    });

    test('carrier 传空串等同 null（不误判成「其他」）', () {
      final list = [b, a, c];
      expect(_names(LatencyTestService.sortByLatency(list, carrier: '')),
          _names(LatencyTestService.sortByLatency(list)));
    });
  });

  group('边界', () {
    test('单网节点 + 别的 carrier 不 panic，数量不丢', () {
      final only = _n('D 移动实测45M', 30);
      final out = LatencyTestService.sortByLatency([only], carrier: '电信');
      expect(out.length, 1);
      expect(out.first.name, 'D 移动实测45M');
    });

    test('空列表 / 全无延迟不 panic', () {
      expect(LatencyTestService.sortByLatency(const [], carrier: '电信'), isEmpty);
      final x = _n('X 电信实测186M', null);
      final y = _n('Y 联通实测150M', null);
      final out = LatencyTestService.sortByLatency([x, y], carrier: '电信');
      expect(out.length, 2); // 延迟未知 → 保持原顺序
      expect(_names(out), ['X 电信实测186M', 'Y 联通实测150M']);
    });

    test('v1.6.4 带宽优先：200ms 的 400M 胜过 30ms 的 8M（先选跑得动的）', () {
      final slowFast = _n('P 电信实测400M', 200);
      final fastSlow = _n('Q 电信实测8M', 30);
      final out =
          LatencyTestService.sortByLatency([slowFast, fastSlow], carrier: '电信');
      expect(out.first.name, slowFast.name);
    });

    test('同带宽内仍按延迟升序（带宽相同才比延迟）', () {
      final fast = _n('R 电信实测180M', 90);
      final slow = _n('S 电信实测180M', 220);
      final out = LatencyTestService.sortByLatency([slow, fast], carrier: '电信');
      expect(out.first.name, fast.name); // 同为正常带宽档、带宽值相同 → 延迟小者优先
    });

    test('识别出来的 carrier 没有对应键（如「其他」无数据）→ 全按延迟排队', () {
      final list = [b, a, c];
      // 三家都没有「其他」实测 → 带宽全视为无 → 只剩延迟：A(60) < C(61) < B(62)
      expect(_names(LatencyTestService.sortByLatency(list, carrier: '其他')),
          ['A 电信实测186M / 联通实测20M', 'C 移动实测300M', 'B 联通实测150M']);
    });
  });

  group('视频优先 + carrier', () {
    final fast = _n('V1 联通实测300M', 50); // 无电信数据
    final slow = _n('V2 电信实测60M', 400); // 电信只有 60M

    test('开视频优先按主带宽排：V1(300M) 在 V2(60M) 之前', () {
      final out =
          LatencyTestService.sortByLatency([slow, fast], videoFirst: true);
      expect(out.first.name, fast.name);
    });

    test('carrier=电信 且开视频优先：按本网带宽排，V1 无本网数据 → V2 在前', () {
      final out = LatencyTestService.sortByLatency([fast, slow],
          videoFirst: true, carrier: '电信');
      expect(out.first.name, slow.name);
    });
  });

  group('LatencyCache 抖动（v1.6.8 稳定性数据源）', () {
    setUp(LatencyCache.instance.debugClear);
    tearDown(LatencyCache.instance.debugClear);

    test('put 多轮保留历史，jitterOf = max-min', () {
      final x = _n('J1 电信实测100M', 80);
      LatencyCache.instance.put(x, 80);
      LatencyCache.instance.put(x, 84);
      LatencyCache.instance.put(x, 82);
      expect(LatencyCache.instance.get(x), 82); // 最近一次
      expect(LatencyCache.instance.jitterOf(x), 4); // 84-80
    });

    test('不足 2 轮 → jitterOf null（单轮快照不算稳定证据）', () {
      final x = _n('J2 电信实测100M', 80);
      LatencyCache.instance.put(x, 80);
      expect(LatencyCache.instance.jitterOf(x), isNull);
    });

    test('测不通（-1）不参与抖动计算', () {
      final x = _n('J3 电信实测100M', 80);
      LatencyCache.instance.put(x, 80);
      LatencyCache.instance.put(x, -1); // 一轮测不通
      LatencyCache.instance.put(x, 90);
      // oks = [80, 90]，-1 被排除
      expect(LatencyCache.instance.get(x), 90);
      expect(LatencyCache.instance.jitterOf(x), 10);
    });

    test('不同端点互相隔离，地址大小写/端口不同不串', () {
      final x = _n('J4 电信实测100M', 80);
      final y = ServerNode(
          name: 'J5 电信实测100M',
          address: 'H-J4',
          port: 8443,
          protocol: 'vless',
          uuid: 'u',
          latency: 90);
      LatencyCache.instance.put(x, 80);
      LatencyCache.instance.put(y, 90);
      LatencyCache.instance.put(y, 92);
      expect(LatencyCache.instance.jitterOf(x), isNull); // x 只有 1 轮
      expect(LatencyCache.instance.jitterOf(y), 2); // 92-90
    });
  });

  group('稳定性分档（v1.6.8：同带宽同延迟档内抖动小者优先）', () {
    setUp(LatencyCache.instance.debugClear);
    tearDown(LatencyCache.instance.debugClear);

    test('同带宽同延迟档：抖动小(2ms) 排在 抖动大(220ms) 之前', () {
      // 同 100M、延迟 80 vs 85 落在同一 30ms 档 → 稳定性决定先后
      final stable = _n('S1 电信实测100M', 80);
      final jittery = _n('S2 电信实测100M', 85);
      LatencyCache.instance.put(stable, 80);
      LatencyCache.instance.put(stable, 82);
      LatencyCache.instance.put(stable, 81); // jitter 2
      LatencyCache.instance.put(jittery, 85);
      LatencyCache.instance.put(jittery, 300);
      LatencyCache.instance.put(jittery, 82); // jitter 218
      final out =
          LatencyTestService.sortByLatency([jittery, stable], carrier: '电信');
      expect(_names(out), ['S1 电信实测100M', 'S2 电信实测100M']);
    });

    test('无历史（未知稳定性）排在已有稳定证据之后，但不影响其相互顺序', () {
      final known = _n('S3 电信实测100M', 80);
      final unknown1 = _n('S4 电信实测100M', 85);
      final unknown2 = _n('S5 电信实测100M', 84);
      LatencyCache.instance.put(known, 80);
      LatencyCache.instance.put(known, 81); // jitter 1
      // unknown 无历史：jitter 未知 = 中性，按延迟排（84 在 85 前）
      final out = LatencyTestService.sortByLatency(
          [unknown1, known, unknown2],
          carrier: '电信');
      expect(_names(out), ['S3 电信实测100M', 'S5 电信实测100M', 'S4 电信实测100M']);
    });

    test('稳定性只在同带宽同延迟档内生效：延迟跨档不因抖动倒挂', () {
      final stableSlow = _n('S6 电信实测100M', 120); // 4 档
      final jitteryFast = _n('S7 电信实测100M', 85); // 2 档
      // jitteryFast 抖动大，但延迟档低一大截 → 仍应排前
      LatencyCache.instance.put(stableSlow, 120);
      LatencyCache.instance.put(stableSlow, 121);
      LatencyCache.instance.put(jitteryFast, 85);
      LatencyCache.instance.put(jitteryFast, 250);
      LatencyCache.instance.put(jitteryFast, 90);
      final out =
          LatencyTestService.sortByLatency([stableSlow, jitteryFast], carrier: '电信');
      expect(_names(out), ['S7 电信实测100M', 'S6 电信实测100M']);
    });
  });
}
