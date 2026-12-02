import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/server_node.dart';
import 'api_config.dart';
import '../security/pinned_http.dart';

/// v1.8.5 AI 智能选线（服务端加权推荐，非门禁）。
///
/// 铁律：
///  - AI 调用只发生在服务端（免费 key 不落 APK）；本类只把候选节点实测数据
///    发给服务端，服务端用 LLM 加权后回一个推荐顺序。
///  - AI 是「推荐/加权」不是「门禁」：任何失败（超时/限流/LLM 挂了/解析失败）
///    一律返回 null，上层静默回退本地排序，绝不阻塞连接。
///  - 带宽优先铁律不可推翻：服务端 prompt 明确要求「带宽大优先、延迟低其次」，
///    且返回的 order 只在候选内重排，不会把弱节点抬高越过带宽铁律。
class AiRouteService {
  const AiRouteService();

  /// 用服务端 AI 对已按本地智能排序的候选做一次加权重排。
  ///
  /// 返回 null 表示 AI 不可用 / 结果不可信，调用方应保留 [ranked] 原顺序。
  /// 返回的列表恒等于 [ranked] 的一个排列（服务端只在候选内重排）。
  Future<List<ServerNode>?> rerank(
    List<ServerNode> ranked, {
    required String? carrier,
    required bool videoFirst,
  }) async {
    if (ranked.length < 2) return null;
    try {
      final base = await ApiConfig().getBaseUrl();
      final uri = Uri.parse('$base/app/ai_route');

      final nodes = ranked.take(12).map((n) {
        final cb = <String, dynamic>{};
        n.carrierMbps.forEach((k, v) {
          // 中文运营商名 → 服务端短键（电信=dx 联通=lt 移动=yd）
          if (k == '电信') cb['dx'] = v;
          if (k == '联通') cb['lt'] = v;
          if (k == '移动') cb['yd'] = v;
        });
        return <String, dynamic>{
          'name': n.name,
          'latency': n.latency,
          'bw': n.bandwidthMbps,
          if (cb.isNotEmpty) 'carrier_bw': cb,
        };
      }).toList();

      final token = await ApiConfig().getToken();
      final authData = await ApiConfig().getAuthData();
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
      if (token != null && token.isNotEmpty) headers['api_key'] = token;
      if (authData != null && authData.isNotEmpty) {
        headers['Authorization'] = authData;
      }

      final body = jsonEncode({
        'nodes': nodes,
        'ctx': {
          'carrier': carrier ?? '',
          'video_first': videoFirst,
          'hour': DateTime.now().hour,
          'net_type': '',
        },
      });

      final resp = await PinnedHttp.run(
              uri, (c) => c.post(uri, headers: headers, body: body))
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['ok'] != true) return null; // rate / llm_down / bad_input

      final order = decoded['order'];
      if (order is! List || order.isEmpty) return null;
      final idsRaw = order.map((e) {
        final i = int.tryParse('$e');
        return i == null ? null : i - 1; // 服务端编号从 1 开始
      }).toList();
      // 校验：必须是 0..(n-1) 的无重复全排列，否则视为不可信
      final n = ranked.length;
      final seen = <int>{};
      final ids = <int>[];
      for (final idx in idsRaw) {
        if (idx == null || idx < 0 || idx >= n || seen.contains(idx)) {
          return null;
        }
        seen.add(idx);
        ids.add(idx);
      }
      if (ids.length < n) {
        // 服务端可能只回前几名：把未提及的节点按原顺序排在后面
        final out = <ServerNode>[];
        for (final i in ids) {
          out.add(ranked[i]);
        }
        for (var i = 0; i < n; i++) {
          if (!seen.contains(i)) out.add(ranked[i]);
        }
        return out;
      }
      return [for (final i in ids) ranked[i]];
    } catch (_) {
      // 超时 / 断网 / JSON 解析失败：一律静默回退
      return null;
    }
  }
}