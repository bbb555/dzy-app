// 自动生成（app_preview.py）：把中文字体注册到测试环境里所有可能用到的字体名下，避免 golden 图里中文变方块
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FontLoader;

/// flutter test 里没写 fontFamily 的文字会落到内置方块字体上，所以主题里统一指定中文字体
const _pvFam = 'NotoSansSC';
const _pvFb = ['NotoColorEmoji', 'NotoSansSC'];
TextStyle? _pvS(TextStyle? s) => s?.copyWith(fontFamily: _pvFam, fontFamilyFallback: _pvFb);
ThemeData pvTheme(ThemeData t) => t.copyWith(
    textTheme: t.textTheme.apply(fontFamily: _pvFam, fontFamilyFallback: _pvFb),
    primaryTextTheme: t.primaryTextTheme.apply(fontFamily: _pvFam, fontFamilyFallback: _pvFb),
    appBarTheme: t.appBarTheme.copyWith(
        titleTextStyle: _pvS(t.appBarTheme.titleTextStyle ?? t.textTheme.titleLarge),
        toolbarTextStyle: _pvS(t.appBarTheme.toolbarTextStyle ?? t.textTheme.bodyMedium)),
    dialogTheme: t.dialogTheme.copyWith(
        titleTextStyle: _pvS(t.dialogTheme.titleTextStyle ?? t.textTheme.headlineSmall),
        contentTextStyle: _pvS(t.dialogTheme.contentTextStyle ?? t.textTheme.bodyMedium)),
    snackBarTheme: t.snackBarTheme.copyWith(contentTextStyle: _pvS(t.snackBarTheme.contentTextStyle ?? t.textTheme.bodyMedium)),
    tooltipTheme: t.tooltipTheme.copyWith(textStyle: _pvS(t.tooltipTheme.textStyle ?? t.textTheme.bodySmall)));

Future<void> loadPreviewFonts() async {
  const cands = ['assets/fonts/NotoSansSC-Regular.otf', '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc'];
  File? f;
  for (final c in cands) { if (File(c).existsSync()) { f = File(c); break; } }
  if (f == null) return;
  final bytes = await f.readAsBytes();
  for (final fam in const ['Roboto', 'FlutterTest', 'Ahem', '.SF UI Text', '.SF UI Display', 'CupertinoSystemText',
                           'CupertinoSystemDisplay', 'NotoSansSC', 'Noto Sans SC', 'sans-serif', 'PingFang SC', 'MiSans']) {
    final l = FontLoader(fam)..addFont(Future.value(ByteData.view(bytes.buffer)));
    await l.load();
  }
  final fr = Platform.environment['FLUTTER_ROOT'] ?? '/workspace/flutter';
  for (final p in [['MaterialIcons', '$fr/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']]) {
    if (File(p[1]).existsSync()) {
      final ib = await File(p[1]).readAsBytes();
      final l = FontLoader(p[0])..addFont(Future.value(ByteData.view(ib.buffer)));
      await l.load();
    }
  }
  final pc = Directory('${Platform.environment['HOME'] ?? '/home/user'}/.pub-cache/hosted/pub.dev');
  if (pc.existsSync()) {
    for (final d in pc.listSync().whereType<Directory>().where((d) => d.path.contains('cupertino_icons-'))) {
      final f2 = File('${d.path}/assets/CupertinoIcons.ttf');
      if (f2.existsSync()) {
        final cb = await f2.readAsBytes();
        final l = FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(Future.value(ByteData.view(cb.buffer)));
        await l.load();
        break;
      }
    }
  }
  const emoji = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf';
  if (File(emoji).existsSync()) {
    final eb = await File(emoji).readAsBytes();
    final l = FontLoader('NotoColorEmoji')..addFont(Future.value(ByteData.view(eb.buffer)));
    await l.load();
  }
}
