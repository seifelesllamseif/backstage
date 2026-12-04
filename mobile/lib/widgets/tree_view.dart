import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../backstage.dart';
import '../theme.dart';

/// Drives the shared three.js renderer (assets/tree, synced from the
/// website's public/tree) inside a WebView. Same scene the web panel and
/// public share pages draw, so the tree looks identical everywhere.
class TreeController {
  TreeController() {
    web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Palette.bg)
      // Registered before load: embed.html posts "ready" as soon as it runs.
      ..addJavaScriptChannel('TreeHost', onMessageReceived: _onMessage)
      ..loadFlutterAsset('assets/tree/embed.html');
  }

  late final WebViewController web;
  final _ready = Completer<void>();

  /// True while the scene shows a night sky: text drawn over it turns white.
  final dark = ValueNotifier(false);

  void _onMessage(JavaScriptMessage m) {
    final event = jsonDecode(m.message) as Json;
    if (event['type'] == 'ready' && !_ready.isCompleted) _ready.complete();
    if (event['type'] == 'sky') dark.value = event['dark'] == true;
  }

  Future<void> _run(String js) async {
    await _ready.future;
    await web.runJavaScript(js);
  }

  Future<void> setTree(Json state, {bool plant = false, String? seed}) =>
      _run('setTree(${jsonEncode(state)}, ${jsonEncode({'plant': plant, 'seed': seed})})');

  Future<void> setGarden(List<Json> entries) => _run('setGarden(${jsonEncode(entries)})');

  /// PNG of the current frame, for share cards.
  Future<Uint8List?> snapshot() async {
    await _ready.future;
    final result = await web.runJavaScriptReturningResult('snapshot()');
    var dataUrl = result.toString();
    // Android hands back a JSON-quoted string, iOS the raw value.
    if (dataUrl.startsWith('"')) dataUrl = jsonDecode(dataUrl) as String;
    final comma = dataUrl.indexOf(',');
    return comma < 0 ? null : base64Decode(dataUrl.substring(comma + 1));
  }
}

/// Rebuilds [builder] when the sky turns dark or light, and flips the
/// status bar to match.
class OverSky extends StatelessWidget {
  const OverSky({super.key, required this.tree, required this.builder});
  final TreeController tree;
  final Widget Function(BuildContext context, bool dark) builder;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: tree.dark,
    builder: (context, dark, _) => AnnotatedRegion(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: builder(context, dark),
    ),
  );
}

class TreeView extends StatelessWidget {
  const TreeView({super.key, required this.controller});
  final TreeController controller;

  @override
  Widget build(BuildContext context) => WebViewWidget(
    controller: controller.web,
    // Let the scene own drags (spin/zoom) instead of any parent scroller.
    gestureRecognizers: {Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer())},
  );
}
