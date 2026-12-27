import 'dart:convert';

/// 服务器节点模型
class ServerNode {
  final String name;
  final String address;
  final int port;
  final String protocol; // vmess, vless, trojan, ss等
  final String? uuid;
  final String? alterId;
  final String? network; // tcp, ws, kcp等
  final String? security; // none, auto, aes-128-gcm等
  final Map<String, dynamic>? rawConfig; // 原始配置
  int? latency; // 延迟（毫秒）
  int? bandwidthMbps; // 实测带宽（Mbps），从节点名解析（如 193M）

  /// v1.6.3 按运营商选线：各运营商在该节点上的实测带宽（Mbps）。
  ///
  /// 键固定为「电信 / 联通 / 移动 / 其他」，只包含名字里真正带了实测数据的运营商
  /// （如「电信实测186M / 联通实测150M」→ {电信:186, 联通:150}）。
  /// 服务端只写有数据的那几家，因此这里不能假设三家齐全；缺键 = 该运营商无实测，
  /// 排序时按「无带宽」参与（不冒充快、不冒充慢）。
  final Map<String, int> carrierMbps;
  bool isSelected;

  ServerNode({
    required this.name,
    required this.address,
    required this.port,
    required this.protocol,
    this.uuid,
    this.alterId,
    this.network,
    this.security,
    this.rawConfig,
    this.latency,
    int? bandwidthMbps,
    Map<String, int>? carrierMbps,
    this.isSelected = false,
  })  : bandwidthMbps = bandwidthMbps ?? _parseBandwidthMbps(name),
        carrierMbps = carrierMbps ??
            Map<String, int>.unmodifiable(_parseCarrierMbps(name));

  /// 支持的三网 + 其他（顺序即成图/排序的固定顺序：电信优先）
  static const List<String> carrierKeys = ['电信', '联通', '移动', '其他'];

  /// 从节点名解析「运营商实测带宽」。
  ///
  /// 服务端节点名形如：
  ///   `🇯🇵 日本 03 · 电信实测186M / 联通实测150M / 移动实测120M`
  ///   `🇭🇰 香港 01 · 电信实测186M`
  /// 返回 `{电信:186, 联通:150, 移动:120}`；没有任何「X实测NNNM」段时返回空表。
  ///
  /// 交替顺序固定为 电信|联通|移动|其他：正则在同一位置按从左到右尝试，
  /// 因此「其他」只会在前三家都匹配不上时命中，不会吞掉「电信」。
  static Map<String, int> _parseCarrierMbps(String name) {
    final out = <String, int>{};
    if (name.isEmpty) return out;
    final re = RegExp(r'(电信|联通|移动|其他)实测\s*(\d+(?:\.\d+)?)\s*M');
    for (final m in re.allMatches(name)) {
      final k = m.group(1);
      final v = double.tryParse(m.group(2) ?? '');
      if (k == null || v == null || v <= 0) continue;
      final mbps = v.round().clamp(1, 9999);
      // 同名运营商重复出现时取大者（防御：拼接/改名产生的重复段）
      final prev = out[k];
      if (prev == null || mbps > prev) out[k] = mbps;
    }
    return out;
  }

  /// 从节点名解析实测带宽标签（如「电信-NRT-98ms-193M」→ 193，「0.12 MB/s」→ 1）
  static int? _parseBandwidthMbps(String name) {
    if (name.isEmpty) return null;
    final s = name.toUpperCase();
    // 2026-11-28+：节点名带「X实测NNNM」多段（如「电信实测102M / 联通实测80M /
    // 移动实测91M」）时，主带宽取三家最大值，不偏向任何一家——识别不到运营商
    // （carrier 为 null）时的回退排序用这份值，避免固定取第一家（电信）导致
    // 移动/联通用户也按电信带宽挑节点。
    var best = -1.0;
    for (final m in RegExp(r'(?:电信|联通|移动|其他)实测\s*(\d+(?:\.\d+)?)\s*M')
        .allMatches(s)) {
      final v = double.tryParse(m.group(1)!);
      if (v != null && v > best) best = v;
    }
    if (best >= 0.5) return best.round().clamp(1, 9999);
    // MB/s（字节每秒）→ Mbps：×8
    final byte = RegExp(r'(\d+(?:\.\d+)?)\s*MB/S').firstMatch(s);
    if (byte != null) {
      final v = double.tryParse(byte.group(1)!);
      if (v != null && v > 0) return (v * 8).round().clamp(1, 9999);
    }
    // 裸「193M」/「193Mbps」；负向前瞻排除 ms、MB 误读
    final m = RegExp(r'(\d+(?:\.\d+)?)\s*M(?!S)\b').firstMatch(s);
    if (m != null) {
      final v = double.tryParse(m.group(1)!);
      if (v != null && v >= 0.5) return v.round().clamp(1, 9999);
    }
    return null;
  }

  /// Clash `type` 值中本客户端（Xray 内核）能连接的协议
  static const Set<String> clashSupportedTypes = {
    'vmess', 'vless', 'trojan', 'ss', 'shadowsocks', 'hysteria2', 'hy2', 'wireguard',
  };

  static String? _str(dynamic v) {
    if (v == null) return null;
    final s = v.toString().trim();
    return s.isEmpty ? null : s;
  }

  static Map? _map(dynamic v) => v is Map ? v : null;

  /// Clash 的 Host 头既可能是字符串也可能是列表，键名大小写不定
  static String? _clashHost(Map? headers) {
    if (headers == null) return null;
    for (final k in headers.keys) {
      if (k.toString().toLowerCase() == 'host') {
        final v = headers[k];
        if (v is List) return v.isEmpty ? null : _str(v.first);
        return _str(v);
      }
    }
    return null;
  }

  // 2026-12-27（1.8.7）：Clash xhttp-opts 的 kebab 键 -> xray extra 的 camel 键。
  // mihomo 订阅形态是 x-padding-* / no-grpc-header / reuse-settings，
  // xray 核心认的是 xPadding* / noGRPCHeader / xmux，逐项映射透传。
  static const Map<String, String> _xhttpExtraKeys = {
    'x-padding-obfs-mode': 'xPaddingObfsMode',
    'x-padding-method': 'xPaddingMethod',
    'x-padding-placement': 'xPaddingPlacement',
    'x-padding-header': 'xPaddingHeader',
    'x-padding-key': 'xPaddingKey',
    'x-padding-bytes': 'xPaddingBytes',
    'no-grpc-header': 'noGRPCHeader',
    'sc-max-each-post-bytes': 'scMaxEachPostBytes',
    'sc-min-posts-interval-ms': 'scMinPostsIntervalMs',
    'sc-max-buffered-posts': 'scMaxBufferedPosts',
    'sc-stream-up-server-secs': 'scStreamUpServerSecs',
    'server-max-header-bytes': 'serverMaxHeaderBytes',
  };

  /// 2026-12-27（1.8.7）：从 Clash xhttp-opts 提取 xray extra。
  /// 优先 extra 本体（Map 或 JSON 字符串，原样透传），
  /// 再用 kebab 键补齐 extra 里没有的项；都没有返回 null（走派生兜底）。
  static Map<String, dynamic>? _xhttpExtraFromClash(Map xhttp) {
    final extra = <String, dynamic>{};
    final raw = xhttp['extra'];
    if (raw is Map) {
      raw.forEach((k, v) => extra[k.toString()] = v);
    } else if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          decoded.forEach((k, v) => extra[k.toString()] = v);
        }
      } catch (_) {}
    }
    _xhttpExtraKeys.forEach((kebab, camel) {
      if (!extra.containsKey(camel) && xhttp[kebab] != null) {
        extra[camel] = xhttp[kebab];
      }
    });
    // reuse-settings -> xmux（内层键同样 kebab 转 camel，只转已知项）
    final reuse = _map(xhttp['reuse-settings']);
    if (reuse != null && !extra.containsKey('xmux')) {
      const reuseKeys = {
        'max-concurrency': 'maxConcurrency',
        'max-connections': 'maxConnections',
        'c-max-reuse-times': 'cMaxReuseTimes',
        'h-max-request-times': 'hMaxRequestTimes',
        'h-max-reusable-secs': 'hMaxReusableSecs',
        'h-keep-alive-period': 'hKeepAlivePeriod',
      };
      final xmux = <String, dynamic>{};
      reuse.forEach((k, v) {
        xmux[reuseKeys[k.toString()] ?? k.toString()] = v;
      });
      if (xmux.isNotEmpty) extra['xmux'] = xmux;
    }
    return extra.isEmpty ? null : extra;
  }

  /// 2026-12-27（1.8.7）：本节点要发给 xray 核心的 XHTTP extra。
  /// 订阅下发的优先（rawConfig['xhttpExtra']，Map 或 JSON 字符串都认）；
  /// 没下发时按 edgetunnel 原生形态从 UUID 派生
  /// （xPaddingHeader=uuid[1:7]、xPaddingKey='_'+uuid[25:31]，
  /// 与 2026-12-27 试点 stream-one+原生 extra 实测通的形态一致，
  /// changelog 401），订阅补 extra 之前装上新版也能通。
  /// UUID 不够长（非标准凭据）返回 null，不硬凑。
  Map<String, dynamic>? _xhttpExtra() {
    final raw = rawConfig?['xhttpExtra'] ?? rawConfig?['extra'];
    if (raw is Map && raw.isNotEmpty) {
      return raw.map((k, v) => MapEntry(k.toString(), v));
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded.isNotEmpty) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {}
    }
    final id = uuid ?? '';
    if (id.length < 31) return null;
    return {
      'xPaddingObfsMode': true,
      'xPaddingMethod': 'tokenish',
      'xPaddingPlacement': 'queryInHeader',
      'xPaddingHeader': id.substring(1, 7),
      'xPaddingKey': '_${id.substring(25, 31)}',
    };
  }

  /// 把 Clash 的 ws-opts / grpc-opts / tls 等字段映射为 Xray 构建器读取的链接风格字段
  static Map<String, dynamic> _clashTransport(Map<String, dynamic> c) {
    final out = <String, dynamic>{};
    final ws = _map(c['ws-opts']);
    if (ws != null) {
      var path = _str(ws['path']) ?? '/';
      final ed = int.tryParse(ws['max-early-data']?.toString() ?? '');
      // Xray 通过 path 上的 ?ed= 启用 WebSocket 0-RTT（与 Clash max-early-data 等价）
      if (ed != null && ed > 0 && !path.contains('ed=')) {
        path += '${path.contains('?') ? '&' : '?'}ed=$ed';
      }
      out['path'] = path;
      final h = _clashHost(_map(ws['headers']));
      if (h != null) out['host'] = h;
    } else {
      if (_str(c['ws-path']) != null) out['path'] = _str(c['ws-path']);
      final h = _clashHost(_map(c['ws-headers']));
      if (h != null) out['host'] = h;
    }
    final grpc = _map(c['grpc-opts']);
    if (grpc != null && _str(grpc['grpc-service-name']) != null) {
      out['serviceName'] = _str(grpc['grpc-service-name']);
    }
    // 2026-12-13：解析 XHTTP 配置。之前只认 ws-opts/grpc-opts，
    // xhttp-opts 被忽略，rawConfig 里没有 path/host/mode，
    // _buildV2rayConfig 发不出 xhttpSettings，XHTTP 节点连不上。
    final xhttp = _map(c['xhttp-opts']);
    if (xhttp != null) {
      final p = _str(xhttp['path']);
      if (p != null) out['path'] = p;
      // 2026-12-27：host 也可能是 xhttp-opts.host 直写，不只在 headers 里
      final h = _str(xhttp['host']) ?? _clashHost(_map(xhttp['headers']));
      if (h != null) out['host'] = h;
      final m = _str(xhttp['mode']);
      if (m != null) out['xhttpMode'] = m;
      // 2026-12-27（1.8.7）：透传 XHTTP extra。之前 extra 被丢弃，
      // xray 核心拿不到 obfs padding 等原生参数，stream-one 无 extra
      // 实测挂死（changelog 401）。订阅下发的 extra 优先原样透传，
      // 服务端以后改参数不用再发版。
      final extra = _xhttpExtraFromClash(xhttp);
      if (extra != null) out['xhttpExtra'] = extra;
    }
    final sni = _str(c['servername']) ?? _str(c['sni']);
    if (sni != null) out['sni'] = sni;
    final fp = _str(c['client-fingerprint']);
    if (fp != null) out['fp'] = fp;
    final alpn = c['alpn'];
    if (alpn is List && alpn.isNotEmpty) {
      out['alpn'] = alpn.map((e) => e.toString()).join(',');
    } else if (_str(alpn) != null) {
      out['alpn'] = _str(alpn);
    }
    if (c['skip-cert-verify'] == true) out['allowInsecure'] = true;
    return out;
  }

  static String _clashNetwork(Map<String, dynamic> c) {
    final n = _str(c['network'])?.toLowerCase();
    if (n != null && n != 'tcp') return n == 'http' ? 'tcp' : n;
    if (c['ws-opts'] != null || c['ws-path'] != null) return 'ws';
    if (c['grpc-opts'] != null) return 'grpc';
    // 2026-12-27（1.8.7）：同 ws/grpc，只有 xhttp-opts 时也认 xhttp
    if (c['xhttp-opts'] != null) return 'xhttp';
    return 'tcp';
  }

  /// 从 Clash 配置解析节点。
  ///
  /// 不支持的协议返回 protocol 原样（[isConnectable] 为 false），由订阅解析统一计数并跳过。
  factory ServerNode.fromClashConfig(Map<String, dynamic> config) {
    final type = (_str(config['type']) ?? '').toLowerCase();
    final name = _str(config['name']) ?? 'Unknown';
    final server = _str(config['server']) ?? '';
    final port = int.tryParse(config['port']?.toString() ?? '') ?? 0;
    final transport = _clashTransport(config);

    switch (type) {
      case 'vmess':
        return ServerNode(
          name: name,
          address: server,
          port: port,
          protocol: 'vmess',
          uuid: _str(config['uuid']),
          alterId: _str(config['alterId']) ?? '0',
          network: _clashNetwork(config),
          security: _str(config['cipher']) ?? _str(config['security']) ?? 'auto',
          rawConfig: {
            ...config,
            ...transport,
            if (config['tls'] == true) 'tls': 'tls',
          },
        );
      case 'trojan':
        return ServerNode(
          name: name,
          address: server,
          port: port,
          protocol: 'trojan',
          uuid: _str(config['password']), // trojan 使用 password 作为标识
          network: _clashNetwork(config),
          rawConfig: {...config, ...transport},
        );
      case 'vless':
        final reality = _map(config['reality-opts']);
        return ServerNode(
          name: name,
          address: server,
          port: port,
          protocol: 'vless',
          uuid: _str(config['uuid']),
          network: _clashNetwork(config),
          rawConfig: {
            ...config,
            ...transport,
            if (reality != null || config['tls'] == true)
              'security': reality != null ? 'reality' : 'tls',
            if (reality != null) 'pbk': _str(reality['public-key']),
            if (reality != null && _str(reality['short-id']) != null)
              'sid': _str(reality['short-id']),
          },
        );
      case 'ss':
      case 'shadowsocks':
        return ServerNode(
          name: name,
          address: server,
          port: port,
          // 带 obfs / v2ray-plugin 插件的 SS Xray 无法直连
          protocol: config['plugin'] != null ? 'ss-plugin' : 'shadowsocks',
          uuid: _str(config['password']),
          network: 'tcp',
          security: _str(config['cipher']) ?? 'aes-256-gcm',
          rawConfig: config,
        );
      case 'hysteria2':
      case 'hy2':
        return ServerNode(
          name: name,
          address: server,
          port: port,
          protocol: 'hysteria2',
          uuid: _str(config['password']) ?? _str(config['auth']),
          network: 'udp',
          rawConfig: {...config, ...transport},
        );
      case 'wireguard':
        return ServerNode(
          name: name,
          address: server,
          port: port,
          protocol: 'wireguard',
          uuid: _str(config['public-key']),
          rawConfig: {
            ...config,
            'privateKey': _str(config['private-key']),
            'publicKey': _str(config['public-key']),
            'localAddress': _str(config['ip']) != null
                ? '${_str(config['ip'])}${_str(config['ip'])!.contains('/') ? '' : '/32'}'
                : null,
          },
        );
      default:
        // 不支持的协议类型（hysteria v1 / tuic / ssr / snell / http / socks5 …）
        return ServerNode(
          name: name,
          address: server,
          port: port,
          protocol: type.isEmpty ? 'unknown' : type,
          rawConfig: config,
        );
    }
  }

  /// 本客户端（Xray 内核）能否连接该节点：协议受支持、地址端口有效、凭据存在
  bool get isConnectable {
    if (address.trim().isEmpty || port <= 0 || port > 65535) return false;
    switch (protocol) {
      case 'vmess':
      case 'vless':
      case 'trojan':
      case 'shadowsocks':
      case 'hysteria2':
        return (uuid ?? '').isNotEmpty;
      case 'wireguard':
        return rawConfig?['privateKey'] != null || rawConfig?['secretKey'] != null;
      default:
        return false;
    }
  }

  /// 复制节点并改名（订阅里重名时用于去重；保留原始配置与延迟）
  ServerNode copyWithName(String newName) => ServerNode(
        name: newName,
        address: address,
        port: port,
        protocol: protocol,
        uuid: uuid,
        alterId: alterId,
        network: network,
        security: security,
        rawConfig: rawConfig == null ? null : {...rawConfig!, 'name': newName},
        latency: latency,
        isSelected: isSelected,
      );

  /// 从VMess链接解析
  factory ServerNode.fromVmess(String vmessLink) {
    try {
      // vmess://base64编码的JSON
      if (!vmessLink.startsWith('vmess://')) {
        throw Exception('Invalid VMess link');
      }

      final base64Str = vmessLink.substring(8);
      final decoded = String.fromCharCodes(
        base64Decode(base64Str),
      );
      final json = jsonDecode(decoded) as Map<String, dynamic>;

      return ServerNode(
        name: json['ps'] as String? ?? 'Unknown',
        address: json['add'] as String? ?? '',
        port: int.tryParse(json['port']?.toString() ?? '0') ?? 0,
        protocol: 'vmess',
        uuid: json['id'] as String?,
        alterId: json['aid']?.toString(),
        network: json['net'] as String? ?? 'tcp',
        security: json['scy'] as String? ?? 'auto',
        rawConfig: json,
      );
    } catch (e) {
      throw Exception('Failed to parse VMess link: $e');
    }
  }

  /// 从Trojan链接解析
  static ServerNode? fromTrojan(String trojanLink) {
    try {
      // trojan://password@server:port?params
      if (!trojanLink.startsWith('trojan://')) {
        return null;
      }

      final uri = Uri.parse(trojanLink);
      final query = uri.queryParameters;
      final password = uri.userInfo;
      final server = uri.host;

      final network = query['type'] ?? query['network'] ?? 'tcp';
      final security = query['security'];
      final sni = query['sni'] ?? query['peer'] ?? query['host'];
      final allowInsecure = _parseBool(query['allowInsecure'] ?? query['allowinsecure']);
      final headerType = query['headerType'] ?? query['header_type'] ?? query['header'];

      String address = server;
      int finalPort = uri.port;
      
      if (address.isEmpty) {
         try {
            final noScheme = trojanLink.substring(trojanLink.indexOf('://') + 3);
            final atIndex = noScheme.lastIndexOf('@');
            if (atIndex != -1) {
              final hostPortPart = noScheme.substring(atIndex + 1).split('/')[0].split('?')[0].split('#')[0];
              final hostPort = hostPortPart.split(':');
              address = hostPort[0];
              if (hostPort.length > 1) {
                finalPort = int.tryParse(hostPort[1]) ?? finalPort;
              }
            }
         } catch (_) {}
      }

      return ServerNode(
        name: uri.fragment.isNotEmpty ? uri.fragment : 'Trojan',
        address: address,
        port: finalPort,
        protocol: 'trojan',
        uuid: password, // trojan 使用 password
        network: network,
        rawConfig: {
          'password': password,
          'server': address, // Use resolved address
          'port': finalPort,
          if (security != null) 'security': security,
          if (sni != null) 'sni': sni,
          if (allowInsecure == true) 'allowInsecure': true,
          if (headerType != null) 'headerType': headerType,
        },
      );
    } catch (e) {
      return null;
    }
  }

  /// 从VLESS链接解析
  static ServerNode? fromVless(String vlessLink) {
    try {
      if (!vlessLink.startsWith('vless://')) {
        return null;
      }

      final uri = Uri.parse(vlessLink);
      final query = uri.queryParameters;
      final uuid = uri.userInfo;
      final network = query['type'] ?? query['network'] ?? 'tcp';
      final security = query['security'];
      final headerType = query['headerType'] ?? query['header_type'] ?? query['header'];
      final host = query['host'];
      final path = query['path'];
      final alpn = query['alpn'];
      final allowInsecure = _parseBool(
        query['insecure'] ?? query['allowInsecure'] ?? query['allow_insecure'],
      );

      String address = uri.host;
      int finalPort = uri.port;

      if (address.isEmpty) {
         try {
            final noScheme = vlessLink.substring(vlessLink.indexOf('://') + 3);
            final atIndex = noScheme.lastIndexOf('@');
            if (atIndex != -1) {
               // vless://uuid@host:port...
              final hostPortPart = noScheme.substring(atIndex + 1).split('/')[0].split('?')[0].split('#')[0];
              final hostPort = hostPortPart.split(':');
              address = hostPort[0];
              if (hostPort.length > 1) {
                finalPort = int.tryParse(hostPort[1]) ?? finalPort;
              }
            }
         } catch (_) {}
      }

      return ServerNode(
        name: _decodeNodeName(uri.fragment, fallback: 'VLESS'),
        address: address, // uri.host might be empty
        port: finalPort,
        protocol: 'vless',
        uuid: uuid,
        network: network,
        rawConfig: {
          'uuid': uuid,
          'server': address, // Use resolved address
          'port': finalPort,
          if (query['encryption'] != null) 'encryption': query['encryption'],
          if (query['flow'] != null) 'flow': query['flow'],
          if (security != null) 'security': security,
          if (query['sni'] != null) 'sni': query['sni'],
          if (query['fp'] != null) 'fp': query['fp'],
          if (query['pbk'] != null) 'pbk': query['pbk'],
          if (query['sid'] != null) 'sid': query['sid'],
          if (query['spx'] != null) 'spx': query['spx'],
          if (allowInsecure != null) 'allowInsecure': allowInsecure,
          if (headerType != null && headerType.isNotEmpty) 'headerType': headerType,
          if (host != null && host.isNotEmpty) 'host': host,
          if (path != null && path.isNotEmpty) 'path': path,
          if (alpn != null && alpn.isNotEmpty) 'alpn': alpn,
          // 2026-12-27（1.8.7）：VLESS URI 的 mode/extra 之前被丢弃，
          // 原生链接 type=xhttp&mode=stream-one&extra={...} 进 App 就残了。
          // mode 存 xhttpMode、extra 存 xhttpExtra（JSON 字符串，
          // _xhttpExtra 构建时解码），与 Clash 路径同口径。
          if ((query['mode'] ?? '').isNotEmpty) 'xhttpMode': query['mode'],
          if ((query['extra'] ?? '').isNotEmpty) 'xhttpExtra': query['extra'],
        },
      );
    } catch (e) {
      return null;
    }
  }

  static String _decodeNodeName(String fragment, {required String fallback}) {
    if (fragment.isEmpty) return fallback;
    try {
      return Uri.decodeComponent(fragment);
    } catch (e) {
      return fragment;
    }
  }

  /// 转换为V2ray配置JSON（返回outbound配置）
  /// 生成 Xray 出站配置，并按 Xray-core v26 的要求做兼容处理：
  /// - tlsSettings.allowInsecure 已被新内核移除（出现 true 会直接拒绝启动），统一去掉；
  /// - wsSettings.headers.Host 已弃用，迁移为独立的 wsSettings.host。
  Map<String, dynamic> toV2rayConfig() {
    final out = _buildV2rayConfig();
    final ss = out['streamSettings'];
    if (ss is Map) {
      for (final k in ['tlsSettings', 'xtlsSettings']) {
        final t = ss[k];
        if (t is Map) t.remove('allowInsecure');
      }
      final ws = ss['wsSettings'];
      if (ws is Map && ws['headers'] is Map) {
        final headers = Map<String, dynamic>.from(ws['headers'] as Map);
        final h = headers.remove('Host') ?? headers.remove('host');
        if (h != null && h.toString().isNotEmpty && ws['host'] == null) {
          ws['host'] = h is List ? (h.isNotEmpty ? h.first.toString() : '') : h.toString();
        }
        if (headers.isEmpty) {
          ws.remove('headers');
        } else {
          ws['headers'] = headers;
        }
      }
    }
    return out;
  }

  Map<String, dynamic> _buildV2rayConfig() {
    if (protocol == 'vmess') {
      final security = rawConfig?['security'] as String?;
      final outbound = <String, dynamic>{
        'protocol': 'vmess',
        'settings': {
          'vnext': [
            {
              'address': address,
              'port': port,
              'users': [
                {
                  'id': uuid ?? '',
                  'alterId': int.tryParse(alterId ?? '0') ?? 0,
                  'security': security ?? 'auto',
                }
              ]
            }
          ]
        },
        'mux': {'enabled': false},
      };

      // 添加streamSettings
      final streamSettings = <String, dynamic>{
        'network': network ?? 'tcp',
      };

      // WebSocket配置
      if (network == 'ws') {
        streamSettings['wsSettings'] = {
          'path': rawConfig?['path'] ?? '/',
          if (rawConfig?['host'] != null && rawConfig!['host'].isNotEmpty)
            'headers': {
              'Host': rawConfig!['host'],
            },
        };
      }

      // gRPC 配置
      if (network == 'grpc') {
        streamSettings['grpcSettings'] = {
          'serviceName': rawConfig?['serviceName'] ?? rawConfig?['path'] ?? '',
          'multiMode': rawConfig?['multiMode'] == true,
        };
      }

      // XHTTP 配置（2026-12-13：之前没有这个分支，network=xhttp 时
      // 发不出 xhttpSettings，Xray 连不上，节点显示“线路不可用”）
      if (network == 'xhttp') {
        // 2026-12-27（1.8.7）：带 extra（订阅透传优先、UUID 派生兜底），
        // 无 extra 的 stream-one 实测挂死，见 _xhttpExtra 注释
        final xhttpExtra = _xhttpExtra();
        streamSettings['xhttpSettings'] = {
          'path': rawConfig?['path'] ?? '/',
          if (rawConfig?['host'] != null && rawConfig!['host'].isNotEmpty)
            'host': rawConfig!['host'],
          'mode': rawConfig?['xhttpMode'] ?? 'auto',
          if (xhttpExtra != null) 'extra': xhttpExtra,
        };
      }

      // TLS配置
      if (rawConfig?['tls'] == true || rawConfig?['tls'] == 'tls' || security == 'tls') {
        final sni = (rawConfig?['sni'] as String?)?.isNotEmpty == true
            ? rawConfig!['sni'] as String
            : (rawConfig?['host'] as String? ?? address.trim());
        final allowInsecure = rawConfig?['allowInsecure'] == true || rawConfig?['insecure'] == true;

        streamSettings['security'] = 'tls';
        streamSettings['tlsSettings'] = {
          if (sni.isNotEmpty) 'serverName': sni,
          'allowInsecure': allowInsecure,
          if (rawConfig?['alpn'] != null)
            'alpn': rawConfig!['alpn'].toString()
                .split(',')
                .map((value) => value.trim())
                .where((value) => value.isNotEmpty)
                .toList(),
        };
      }

      outbound['streamSettings'] = streamSettings;
      return outbound;
    } else if (protocol == 'trojan') {
      // Trojan 协议配置
      final outbound = <String, dynamic>{
        'protocol': 'trojan',
        'settings': {
          'servers': [
            {
              'address': address.trim(),
              'port': port,
              'password': uuid ?? '',
            }
          ]
        },
      };

      // 添加 streamSettings
      final streamSettings = <String, dynamic>{
        'network': network ?? 'tcp',
      };

      // TLS 配置（Trojan 默认使用 TLS）
      streamSettings['security'] = 'tls';
      final sni = rawConfig?['sni'] as String?;
      final skipCertVerify = rawConfig?['skip-cert-verify'] == true ||
          rawConfig?['allowInsecure'] == true;
      
      if (sni != null || skipCertVerify) {
        streamSettings['tlsSettings'] = <String, dynamic>{
          if (sni != null) 'serverName': sni,
          if (skipCertVerify) 'allowInsecure': true,
        };
      }

      if (network == 'ws') {
        final host = rawConfig?['host']?.toString();
        streamSettings['wsSettings'] = <String, dynamic>{
          'path': rawConfig?['path'] ?? '/',
          if (host != null && host.isNotEmpty) 'host': host,
        };
      } else if (network == 'grpc') {
        streamSettings['grpcSettings'] = <String, dynamic>{
          'serviceName': rawConfig?['serviceName'] ?? rawConfig?['path'] ?? '',
        };
      }

      final headerType = rawConfig?['headerType'] as String?;
      if ((network ?? 'tcp') == 'tcp' && headerType != null) {
        streamSettings['tcpSettings'] = <String, dynamic>{
          'header': <String, dynamic>{
            'type': headerType,
          },
        };
      }

      outbound['streamSettings'] = streamSettings;
      return outbound;
    } else if (protocol == 'vless') {
      // VLESS 协议配置
      final outbound = <String, dynamic>{
        'protocol': 'vless',
        'settings': {
          'vnext': [
            {
              'address': address.trim(),
              'port': port,
              'users': [
                {
                  'id': uuid ?? '',
                  'encryption': (rawConfig?['encryption']?.toString().isNotEmpty ?? false)
                      ? rawConfig!['encryption'].toString()
                      : 'none',
                  'flow': rawConfig?['flow'] ?? 
                      ((rawConfig?['security'] == 'reality') ? 'xtls-rprx-vision' : ''),
                }
              ]
            }
          ]
        },
      };

      // 添加 streamSettings
      final streamSettings = <String, dynamic>{
        'network': network ?? 'tcp',
      };

      final security = rawConfig?['security'] as String?;
      final headerType = rawConfig?['headerType'] as String?;
      final host = rawConfig?['host'] as String?;
      final path = rawConfig?['path'] as String?;

      if ((network ?? 'tcp') == 'tcp') {
        if (headerType == 'http') {
          streamSettings['tcpSettings'] = <String, dynamic>{
            'header': <String, dynamic>{
              'type': 'http',
              'request': <String, dynamic>{
                if (host != null && host.isNotEmpty)
                  'headers': <String, dynamic>{
                    'Host': host.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toList(),
                  },
                if (path != null && path.isNotEmpty)
                  'path': path.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty).toList(),
              },
            },
          };
        } else {
          streamSettings['tcpSettings'] = <String, dynamic>{
            'header': <String, dynamic>{
              'type': 'none',
            },
          };
        }
      }

      // WebSocket 配置
      if (network == 'ws') {
        streamSettings['wsSettings'] = {
          'path': rawConfig?['path'] ?? '/',
          if (host != null && host.isNotEmpty)
            'headers': {
              'Host': host,
            },
        };
      }

      // gRPC 配置
      if (network == 'grpc') {
        streamSettings['grpcSettings'] = {
          'serviceName': rawConfig?['serviceName'] ?? rawConfig?['path'] ?? '',
          'multiMode': rawConfig?['multiMode'] == true,
        };
      }

      // XHTTP 配置（2026-12-13：之前没有这个分支，network=xhttp 时
      // 发不出 xhttpSettings，Xray 连不上，节点显示“线路不可用”）
      if (network == 'xhttp') {
        // 2026-12-27（1.8.7）：带 extra（订阅透传优先、UUID 派生兜底），
        // 无 extra 的 stream-one 实测挂死，见 _xhttpExtra 注释
        final xhttpExtra = _xhttpExtra();
        streamSettings['xhttpSettings'] = {
          'path': rawConfig?['path'] ?? '/',
          if (host != null && host.isNotEmpty) 'host': host,
          'mode': rawConfig?['xhttpMode'] ?? 'auto',
          if (xhttpExtra != null) 'extra': xhttpExtra,
        };
      }

      // TLS / REALITY 配置
      if (security == 'reality') {
        final sni = (rawConfig?['sni'] as String?)?.isNotEmpty == true
            ? rawConfig!['sni'] as String
            : (host ?? address.trim());
        streamSettings['security'] = 'reality';
        streamSettings['realitySettings'] = <String, dynamic>{
          if (sni.isNotEmpty) 'serverName': sni,
          'fingerprint': rawConfig?['fp'] ?? 'chrome', // Default to chrome to mimic browser
          if (rawConfig?['pbk'] != null) 'publicKey': rawConfig!['pbk'],
          if (rawConfig?['sid'] != null) 'shortId': rawConfig!['sid'],
          if (rawConfig?['spx'] != null) 'spiderX': rawConfig!['spx'],
          // Note: allowInsecure is NOT used in REALITY (per v2rayN implementation)
          'show': false,
          if (rawConfig?['alpn'] != null) 'alpn': rawConfig!['alpn'].toString().split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
        };
      } else if (rawConfig?['tls'] == true ||
          rawConfig?['tls'] == 'tls' ||
          security == 'tls') {
        streamSettings['security'] = 'tls';
        final sni = (rawConfig?['sni'] as String?)?.isNotEmpty == true 
            ? rawConfig!['sni'] as String 
            : (host ?? address.trim());
        final allowInsecure = rawConfig?['allowInsecure'] == true || rawConfig?['insecure'] == true;
        
        streamSettings['tlsSettings'] = {
          if (sni.isNotEmpty) 'serverName': sni,
          'allowInsecure': allowInsecure,
          'fingerprint': rawConfig?['fp'] ?? 'chrome',
          if (rawConfig?['alpn'] != null) 'alpn': rawConfig!['alpn'].toString().split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList(),
        };
      }

      outbound['streamSettings'] = streamSettings;
      return outbound;
    } else if (protocol == 'hysteria2') {
      // Hysteria 2 Protocol Config (Xray-core v26+ format from PR #5508)
      // Xray uses protocol "hysteria" with streamSettings.network "hysteria"
      // and hysteriaSettings.version = 2
      final sni = rawConfig?['sni'] as String?;
      final allowInsecure = rawConfig?['allowInsecure'] == true || rawConfig?['insecure'] == true;
      
      final outbound = <String, dynamic>{
        'protocol': 'hysteria',  // NOTE: "hysteria" not "hysteria2"
        'settings': {
          'version': 2, // Xray v26 要求 outbound settings 也声明 version=2，否则拒绝启动
          'address': address.trim(),
          'port': port,
        },
        'streamSettings': {
          'network': 'hysteria',  // Hysteria transport
          'hysteriaSettings': {
            'version': 2,  // Hysteria 2
            'auth': uuid ?? '',  // Password
            'up': '100mbps',
            'down': '100mbps',
          },
          'security': 'tls',
          'tlsSettings': {
            'serverName': sni ?? address.trim(),
            'allowInsecure': allowInsecure,
            'alpn': ['h3'],
          },
        },
      };

      return outbound;
    } else if (protocol == 'shadowsocks') {
      // Shadowsocks Protocol Config
      final outbound = <String, dynamic>{
        'protocol': 'shadowsocks',
        'settings': {
          'servers': [
            {
              'address': address,
              'port': port,
              'method': security ?? 'aes-256-gcm',
              'password': uuid ?? '',
            }
          ]
        },
        'streamSettings': {
          'network': 'tcp',
          'security': 'none',
        },

      };
      return outbound;
      } else if (protocol == 'tuic') {
      // TUIC Protocol (Sing-box format)
      // Standard Fields: server, server_port, uuid, password
      final sni = rawConfig?['sni'] as String?;
      final allowInsecure = rawConfig?['allowInsecure'] == true;
      final congestionControl = rawConfig?['congestion_control'] ?? 'bbr';

      final outbound = <String, dynamic>{
        'protocol': 'tuic',
        'settings': {
            'server': address.trim(),
            'server_port': port,
            'uuid': uuid,
            'password': rawConfig?['password'],
            'congestion_control': congestionControl,
        },
        'streamSettings': {
            'security': 'tls',
            'tlsSettings': {
                'serverName': sni ?? address.trim(),
                'allowInsecure': allowInsecure,
            },
        },
      };
      return outbound;
    } else if (protocol == 'wireguard') {
      // WireGuard Protocol
      final outbound = <String, dynamic>{
        'protocol': 'wireguard',
        'settings': {
          'secretKey': rawConfig?['privateKey'] ?? rawConfig?['secretKey'],
          'address': [(rawConfig?['localAddress'] ?? '10.0.0.1/32').toString().trim()], // Interface address
          'peers': [
            {
              'publicKey': rawConfig?['publicKey'] ?? uuid, // Use uuid as pubkey fallback if needed
              'endpoint': '$address:$port',
              'keepAlive': 25,
            }
          ]
        },
      };
      return outbound;
    }
    // 不支持的协议
    return {};
  }

  /// Parse Hysteria 2 Link (hy2://)
  static ServerNode? fromHysteria2(String link) {
    try {
      if (!link.startsWith('hy2://') && !link.startsWith('hysteria2://')) {
        return null; 
      }
      
      final uri = Uri.parse(link);
      final userInfo = uri.userInfo; 
      String password = userInfo;
      if (userInfo.contains(':')) {
        password = userInfo.split(':')[1];
      }

      final query = uri.queryParameters;
      final sni = query['sni'] ?? query['peer'] ?? uri.host;
      final insecure = _parseBool(query['insecure'] ?? query['allowInsecure']);
      final obfuscation = query['obfuscation'] ?? query['obfs'];
      final obfsType = query['obfs-type'];
      final obfsPassword = query['obfs-password'];

      String name = 'Hysteria2';
      try {
        if (uri.fragment.isNotEmpty) {
          name = Uri.decodeComponent(uri.fragment);
        }
      } catch (_) {
        name = uri.fragment;
      }

      String address = uri.host;
      int port = uri.port;

      // Fallback: If Uri.parse fails to extract host (possible with some custom schemes or formats), try manual
      if (address.isEmpty) {
         try {
            // Remove scheme
            final noScheme = link.substring(link.indexOf('://') + 3);
            // Split by @ to find host part
            final atIndex = noScheme.lastIndexOf('@');
            if (atIndex != -1) {
              final hostPortPart = noScheme.substring(atIndex + 1).split('/')[0].split('?')[0].split('#')[0];
              final hostPort = hostPortPart.split(':');
              address = hostPort[0];
              if (hostPort.length > 1) {
                port = int.tryParse(hostPort[1]) ?? port;
              }
            }
         } catch (_) {}
      }

      return ServerNode(
        name: name,
        address: address, // uri.host
        port: port, // uri.port
        protocol: 'hysteria2',
        uuid: password, // Store password in uuid field
        network: 'udp',
        rawConfig: {
          'password': password,
          'sni': sni,
          if (insecure != null) 'allowInsecure': insecure,
          if (obfuscation != null) 'obfuscation': obfuscation, // Legacy/Simple
          if (obfsType != null) 'obfs-type': obfsType,
          if (obfsPassword != null) 'obfs-password': obfsPassword,
          if (query['up_mbps'] != null) 'up_mbps': int.tryParse(query['up_mbps']!) ?? 100,
          if (query['down_mbps'] != null) 'down_mbps': int.tryParse(query['down_mbps']!) ?? 100,
        },
      );
    } catch (e) {
      return null;
    }
  }

  /// Parse Shadowsocks Link (ss://)
  static ServerNode? fromShadowsocks(String link) {
    try {
      if (!link.startsWith('ss://')) return null;

      Uri uri;
      String base64Part = link.substring(5);
      String? fragment;
      
      // Handle #fragment
      if (base64Part.contains('#')) {
        final parts = base64Part.split('#');
        base64Part = parts[0];
        if (parts.length > 1) fragment = parts[1];
      }

      // Handle old style ss://method:pass@host:port
      if (base64Part.contains('@')) {
        // Not fully base64 encoded
        uri = Uri.parse(link);
      } else {
        // Fully base64'd section
        // Decode base64 
        // Some clients use URL-safe base64, some standard
        String decoded;
        try {
          decoded = utf8.decode(base64Decode(base64Part));
        } catch (_) {
          // Try adding padding
          while (base64Part.length % 4 != 0) {
            base64Part += '=';
          }
          decoded = utf8.decode(base64Decode(base64Part));
        }
        
        // decoded string: method:password@host:port
        // or user info is encoded but host is not, handling various legacy formats is complex.
        // Assuming standard format method:password@server:port
        final parts = decoded.split('@');
        if (parts.length == 2) {
            final userInfo = parts[0];
            final serverInfo = parts[1];
            
            // Construct fake URI to parse
             uri = Uri.parse('ss://$userInfo@$serverInfo');
        } else {
             // Fallback or complex legacy format 
             // Try standard URI parsing on decoded if it looks like a URI component
             uri = Uri.parse('ss://$decoded');
        }
      }

      final userInfo = uri.userInfo;
      String method = 'aes-256-gcm';
      String password = '';
      
      if (userInfo.contains(':')) {
        final parts = userInfo.split(':');
        method = parts[0];
        password = parts.sublist(1).join(':');
      } else {
         // Maybe base64 encoded user info
         try {
             String normalizedUser = userInfo.replaceAll('-', '+').replaceAll('_', '/');
             while (normalizedUser.length % 4 != 0) {
               normalizedUser += '=';
             }
             final decodedUser = utf8.decode(base64Decode(normalizedUser));
             if (decodedUser.contains(':')) {
                 final parts = decodedUser.split(':');
                 method = parts[0];
                 password = parts.sublist(1).join(':');
             }
         } catch (_) {}
      }

      String name = 'Shadowsocks';
      if (fragment != null) {
          name = _decodeNodeName(fragment, fallback: 'Shadowsocks');
      } else if (uri.fragment.isNotEmpty) {
          name = _decodeNodeName(uri.fragment, fallback: 'Shadowsocks');
      }

      return ServerNode(
        name: name,
        address: uri.host,
        port: uri.port,
        protocol: 'shadowsocks',
        uuid: password, // Store password
        security: method, // Store cipher method
        rawConfig: {
          'method': method,
          'password': password,
        },
      );
    } catch (e) {
      return null;
    }
  }

  /// Parse TUIC Link (tuic://)
  static ServerNode? fromTuic(String link) {
     try {
       if (!link.startsWith('tuic://')) return null;
       final uri = Uri.parse(link);
       
       return ServerNode(
         name: _decodeNodeName(uri.fragment, fallback: 'TUIC'),
         address: uri.host,
         port: uri.port,
         protocol: 'tuic',
         uuid: uri.userInfo.contains(':') ? uri.userInfo.split(':')[1] : uri.userInfo, // UUID
         rawConfig: {
            'uuid': uri.userInfo.contains(':') ? uri.userInfo.split(':')[1] : uri.userInfo,
            'password': uri.userInfo.contains(':') ? uri.userInfo.split(':')[1] : uri.userInfo,
            'congestion_control': uri.queryParameters['congestion_control'],
            'sni': uri.queryParameters['sni'],
         },
       );
     } catch (e) { 
         return null; 
     }
  }

  /// Parse WireGuard Link (wg://)
  static ServerNode? fromWireGuard(String link) {
    try {
      if (!link.startsWith('wg://') && !link.startsWith('wireguard://')) return null;
      
      final uri = Uri.parse(link);
      final query = uri.queryParameters;
      
      // wg://privateKey@server:port?publicKey=...&ip=...
      final privateKey = uri.userInfo;
      final server = uri.host;
      final port = uri.port;
      
      final publicKey = query['publicKey'] ?? query['pubkey'];
      final ip = query['ip']; 
      final mtu = int.tryParse(query['mtu'] ?? '');
      final reserved = query['reserved'];
      
      return ServerNode(
        name: _decodeNodeName(uri.fragment, fallback: 'WireGuard'),
        address: server,
        port: port,
        protocol: 'wireguard',
        uuid: privateKey, // Store private key as UUID
        rawConfig: {
          'privateKey': privateKey,
          'publicKey': publicKey,
          'localAddress': ip,
          'mtu': mtu,
          'reserved': reserved,
        },
      );
    } catch (e) {
      return null;
    }
  }

  /// Universal Parser
  static List<ServerNode> parseFromContent(String content) {
    if (content.trim().isEmpty) return [];
    
    final nodes = <ServerNode>[];
    
    // 1. Try to decode Base64 if content looks like a blob
    // Checks if the content has no spaces (except maybe trimmed) and valid chars
    // Or if lines appear base64 encoded.
    // Simplifying: Recursively process decoded content if the whole block is base64
    if (!_isUrl(content.trim())) {
         try {
            // Fix padding
            var pad = '';
            if (content.trim().length % 4 != 0) {
              pad = '=' * (4 - content.trim().length % 4);
            }
            final decoded = utf8.decode(base64Decode(content.trim() + pad));
            if (_isPrintable(decoded)) {
               // Recursively parse the decoded content
               nodes.addAll(parseFromContent(decoded));
            }
         } catch (_) {}
       
         // 如果整体作为 Base64 解码成功并解析出了节点，直接返回，避免下方逐行解析导致重复
         if (nodes.isNotEmpty) {
           return nodes;
         }
    }

    // 2. Process Line by Line
    final lines = content.split(RegExp(r'\r\n|\r|\n'));
    for (var line in lines) {
      line = line.trim();
      if (line.isEmpty) continue;
      
      // If line itself is Base64 encoded link (e.g. ss://BASE64), existing factories handle it?
      // No, existing factories handle uri-scheme, but the content inside might be base64.
      // But here we are talking about a line being just a base64 string "c3M6..."
      
       if (!_isUrl(line) && line.length > 20) { // arbitrary length check
         try {
             var pad = '';
             if (line.length % 4 != 0) pad = '=' * (4 - line.length % 4);
             final decodedBot = utf8.decode(base64Decode(line + pad));
             if (_isPrintable(decodedBot)) {
                nodes.addAll(parseFromContent(decodedBot));
                continue;
             }
         } catch (_) {}
      }

      ServerNode? node;
      if (line.startsWith('hysteria2://') || line.startsWith('hy2://')) {
        node = fromHysteria2(line);
      } else if (line.startsWith('vless://')) {
        node = fromVless(line);
      } else if (line.startsWith('vmess://')) {
        try {
          node = ServerNode.fromVmess(line);
        } catch (_) {}
      } else if (line.startsWith('ss://')) {
        node = fromShadowsocks(line);
      } else if (line.startsWith('trojan://')) {
        node = fromTrojan(line);
      } else if (line.startsWith('tuic://')) {
        node = fromTuic(line);
      } else if (line.startsWith('wg://') || line.startsWith('wireguard://')) {
        node = fromWireGuard(line);
      }

      if (node != null) {
        nodes.add(node);
      }
    }
    
    return nodes;
  }
  
  static bool _isUrl(String s) {
    return s.startsWith('hysteria2://') || 
           s.startsWith('hy2://') ||
           s.startsWith('vless://') ||
           s.startsWith('vmess://') ||
           s.startsWith('ss://') ||
           s.startsWith('trojan://') || 
           s.startsWith('tuic://') ||
           s.startsWith('wg://') ||
           s.startsWith('wireguard://');
  }

  static bool _isPrintable(String s) {
      // Basic check if string is readable text (not binary garbage)
      // Allow some common protocol chars
      return !s.runes.any((r) => r < 32 && r != 10 && r != 13);
  }

  @override
  String toString() => '$name ($address:$port)';
}

bool? _parseBool(String? value) {
  if (value == null) return null;
  switch (value.toLowerCase()) {
    case '1':
    case 'true':
    case 'yes':
    case 'on':
      return true;
    case '0':
    case 'false':
    case 'no':
    case 'off':
      return false;
    default:
      return null;
  }
}
