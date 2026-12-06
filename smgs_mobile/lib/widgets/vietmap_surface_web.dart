import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;
import 'package:flutter/widgets.dart';

class VietMapSurface extends StatefulWidget {
  const VietMapSurface(
    this.camera,
    this.route,
    this.pins,
    this.status, {
    super.key,
  });
  final List<Object> camera;
  final List<List<double>> route;
  final List<List<Object>> pins;
  final ValueChanged<String> status;
  @override
  State<VietMapSurface> createState() => _SurfaceState();
}

class _SurfaceState extends State<VietMapSurface> {
  web.HTMLIFrameElement? frame;
  StreamSubscription<web.MessageEvent>? messages;
  void sync({bool routeChanged = false, bool pinsChanged = false}) =>
      frame?.contentWindow?.postMessage([
        ...widget.camera,
        routeChanged ? widget.route : null,
        if (pinsChanged) widget.pins,
      ].jsify(), Uri.base.origin.toJS);
  @override
  void didUpdateWidget(VietMapSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    sync(
      routeChanged: oldWidget.route != widget.route,
      pinsChanged: oldWidget.pins != widget.pins,
    );
  }

  @override
  void dispose() {
    messages?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final iframe = element as web.HTMLIFrameElement;
      frame = iframe;
      iframe.style
        ..border = '0'
        ..width = '100%'
        ..height = '100%'
        ..pointerEvents = 'none';
      messages = web.window.onMessage.listen((e) {
        if (mounted &&
            e.source == iframe.contentWindow &&
            e.origin == Uri.base.origin &&
            e.data.isA<JSString>() &&
            (e.data as JSString).toDart.startsWith('vietmap:')) {
          widget.status((e.data as JSString).toDart.substring(8));
        }
      });
      iframe.onLoad.first.then((_) {
        if (mounted) sync(routeChanged: true, pinsChanged: true);
      });
      iframe.src = 'assets/assets/vietmap.html';
    },
  );
}
