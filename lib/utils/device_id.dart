import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 稳定设备标识 —— 所有请求头 `X-Device-Id` 的取值来源。
///
/// 2026-12-13（据每日简报第一条）：服务端「一个账号只允许一台设备」的绑定逻辑
/// 只在 did 非空时生效；此前 1.8.x 客户端从不发这个头，等于绑定从未生效，
/// 一个账号的订阅链接可以全网通用。这里补齐客户端侧。
///
/// 取值优先级：
/// 1. Android：`Settings.Secure.ANDROID_ID`（原生通道 flux/carrier → androidId，
///    无需权限；随应用签名/恢复出厂变化，但同一安装期内稳定）；
/// 2. Windows：注册表 `HKLM\SOFTWARE\Microsoft\Cryptography\MachineGuid`；
/// 3. 都取不到 → 生成 UUID v4 持久化到 SharedPreferences，以后固定复用；
/// 4. 任何一步失败都不抛异常、不阻断启动（最坏返回本次进程内临时值）。
class DeviceId {
  DeviceId._();

  /// 请求头字段名（服务端约定，见 apps/vip/server.py 设备绑定段）
  static const String headerName = 'X-Device-Id';

  static const String _prefsKey = 'device_id';
  static const String _fallback = 'unknown-device';
  static const String _channelName = 'flux/carrier';

  static const MethodChannel _channel = MethodChannel(_channelName);

  static String? _cache;
  static Future<String>? _inflight;

  /// 取设备 ID（内存缓存，进程内只解析一次）。
  static Future<String> get() {
    final cached = _cache;
    if (cached != null && cached.isNotEmpty) return Future.value(cached);
    return _inflight ??= _resolve().then((id) {
      _cache = id;
      _inflight = null;
      return id;
    }).catchError((Object e) {
      _inflight = null;
      _cache = _fallback;
      debugPrint('[DeviceId] resolve failed: $e');
      return _fallback;
    });
  }

  /// 便捷方法：可直接合并进请求头的 Map。
  static Future<Map<String, String>> header() async =>
      {headerName: await get()};

  /// 同步读取已缓存的 ID（未解析过时为 null）。
  static String? get cached => _cache;

  /// 不抛异常的版本 —— 请求构造处用它，网络层任何异常都不能因为设备头挂掉。
  static Future<void> applyTo(Map<String, String> headers) async {
    try {
      headers[headerName] = await get();
    } catch (_) {
      // 忽略：没有设备头也要能正常请求
    }
  }

  static Future<String> _resolve() async {
    if (!kIsWeb) {
      if (Platform.isAndroid) {
        final id = await _readAndroidId();
        if (id != null && id.isNotEmpty) return id;
      } else if (Platform.isWindows) {
        final guid = await _readWindowsMachineGuid();
        if (guid != null && guid.isNotEmpty) return guid;
      }
    }

    final persisted = await _readPersisted();
    if (persisted != null && persisted.isNotEmpty) return persisted;

    final generated = _uuidV4();
    await _persist(generated);
    return generated;
  }

  /// 原生通道取 ANDROID_ID；通道缺失 / 插件未注册 / 系统返回 null 时返回 null。
  static Future<String?> _readAndroidId() async {
    try {
      final v = await _channel
          .invokeMethod<String>('androidId')
          .timeout(const Duration(seconds: 3));
      final id = v?.trim();
      if (id != null && id.isNotEmpty && id != 'null') return id;
    } catch (e) {
      debugPrint('[DeviceId] androidId unavailable: $e');
    }
    return null;
  }

  /// 读取 `HKLM\SOFTWARE\Microsoft\Cryptography` 的 `MachineGuid`。
  static Future<String?> _readWindowsMachineGuid() async {
    try {
      final result = await Process.run(
        'reg',
        ['query', r'HKLM\SOFTWARE\Microsoft\Cryptography', '/v', 'MachineGuid'],
        runInShell: true,
      ).timeout(const Duration(seconds: 5));
      final out = '${result.stdout}';
      for (final line in out.split('\n')) {
        final idx = line.indexOf('MachineGuid');
        if (idx < 0) continue;
        final parts = line
            .substring(idx + 'MachineGuid'.length)
            .trim()
            .split(RegExp(r'\s+'));
        for (final p in parts) {
          final v = p.trim();
          if (v.length >= 8 && RegExp(r'^[0-9a-fA-F\-]+$').hasMatch(v)) {
            return v;
          }
        }
      }
    } catch (e) {
      debugPrint('[DeviceId] MachineGuid read failed: $e');
    }
    return null;
  }

  static Future<String?> _readPersisted() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_prefsKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _persist(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, id);
    } catch (_) {
      // 落盘失败不影响本次使用
    }
  }

  /// RFC4122 v4 UUID（不引第三方依赖）。
  static String _uuidV4() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    String h(int i) => b[i].toRadixString(16).padLeft(2, '0');
    return '${h(0)}${h(1)}${h(2)}${h(3)}-'
        '${h(4)}${h(5)}-'
        '${h(6)}${h(7)}-'
        '${h(8)}${h(9)}-'
        '${h(10)}${h(11)}${h(12)}${h(13)}${h(14)}${h(15)}';
  }
}
