import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'api.dart';

class ScreenTab extends StatefulWidget {
  final Api api;
  final bool active;
  const ScreenTab({super.key, required this.api, required this.active});

  @override
  State<ScreenTab> createState() => _ScreenTabState();
}

class _ScreenTabState extends State<ScreenTab> {
  Uint8List? _frame;
  int _w = 1920;
  int _h = 1080;
  bool _running = false;
  int _gen = 0;
  String? _err;
  Offset? _panStart;
  Offset? _panLast;

  @override
  void initState() {
    super.initState();
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(covariant ScreenTab old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) _stop();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _stop() {
    _running = false;
    _gen++;
  }

  Future<void> _start() async {
    _running = true;
    final gen = ++_gen;
    try {
      final i = await widget.api.info();
      final w = (i['width'] as num?)?.toInt() ?? 0;
      final h = (i['height'] as num?)?.toInt() ?? 0;
      if (w > 0 && h > 0 && mounted) {
        setState(() {
          _w = w;
          _h = h;
        });
      }
    } catch (_) {}
    while (_running && gen == _gen && mounted) {
      try {
        final b = await widget.api.screen();
        if (!mounted || gen != _gen) break;
        setState(() {
          _frame = b;
          _err = null;
        });
      } catch (e) {
        if (!mounted || gen != _gen) break;
        setState(() => _err = e.toString());
        await Future.delayed(const Duration(seconds: 2));
      }
      await Future.delayed(const Duration(milliseconds: 60));
    }
  }

  void _toast(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(e.toString())));
  }

  int _mapX(double x, Size s) => (x / s.width * _w).round().clamp(0, _w).toInt();
  int _mapY(double y, Size s) => (y / s.height * _h).round().clamp(0, _h).toInt();

  void _tap(Offset p, Size s) {
    widget.api.tap(_mapX(p.dx, s), _mapY(p.dy, s)).catchError(_toast);
  }

  void _swipe(Size s) {
    final a = _panStart;
    final b = _panLast;
    _panStart = null;
    _panLast = null;
    if (a == null || b == null) return;
    if ((a - b).distance < 12) return;
    widget.api
        .swipe(_mapX(a.dx, s), _mapY(a.dy, s), _mapX(b.dx, s), _mapY(b.dy, s), 300)
        .catchError(_toast);
  }

  void _key(int code) {
    widget.api.key(code).catchError(_toast);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: _frame == null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_err == null) const CircularProgressIndicator(),
                        if (_err != null) Text(_err!, textAlign: TextAlign.center),
                      ],
                    ),
                  )
                : AspectRatio(
                    aspectRatio: _w / _h,
                    child: LayoutBuilder(
                      builder: (context, cons) {
                        final size = Size(cons.maxWidth, cons.maxHeight);
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _tap(d.localPosition, size),
                          onPanStart: (d) {
                            _panStart = d.localPosition;
                            _panLast = d.localPosition;
                          },
                          onPanUpdate: (d) => _panLast = d.localPosition,
                          onPanEnd: (_) => _swipe(size),
                          child: Image.memory(
                            _frame!,
                            gaplessPlayback: true,
                            fit: BoxFit.fill,
                            cacheWidth: 1280,
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
        if (_err != null && _frame != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(_err!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton.filledTonal(
                  onPressed: () => _key(AKey.back),
                  icon: const Icon(Icons.arrow_back)),
              IconButton.filledTonal(
                  onPressed: () => _key(AKey.home),
                  icon: const Icon(Icons.home)),
              IconButton.filledTonal(
                  onPressed: () => _key(AKey.recents),
                  icon: const Icon(Icons.crop_square)),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text(
            'Ketuk layar = klik, geser = swipe. Video bisa tampil hitam (batasan screencap).',
            style: TextStyle(fontSize: 11),
          ),
        ),
      ],
    );
  }
}
