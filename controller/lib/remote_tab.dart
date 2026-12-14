import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';

class RemoteTab extends StatefulWidget {
  final Api api;
  const RemoteTab({super.key, required this.api});

  @override
  State<RemoteTab> createState() => _RemoteTabState();
}

class _RemoteTabState extends State<RemoteTab> {
  final TextEditingController _text = TextEditingController();
  DateTime _lastErr = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _err(Object e) {
    final now = DateTime.now();
    if (now.difference(_lastErr).inSeconds < 3) return;
    _lastErr = now;
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(e.toString())));
  }

  void _key(int code) {
    widget.api.key(code).catchError((Object e) {
      _err(e);
    });
  }

  void _sendText() {
    final t = _text.text;
    if (t.isEmpty) return;
    widget.api.text(t).then((_) {
      if (mounted) _text.clear();
    }).catchError((Object e) {
      _err(e);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              KeyBtn(
                  icon: Icons.power_settings_new,
                  color: Colors.redAccent,
                  onPress: () => _key(AKey.power)),
              KeyBtn(icon: Icons.home, onPress: () => _key(AKey.home)),
              KeyBtn(icon: Icons.arrow_back, onPress: () => _key(AKey.back)),
              KeyBtn(icon: Icons.menu, onPress: () => _key(AKey.menu)),
            ],
          ),
          const SizedBox(height: 16),
          KeyBtn(
              icon: Icons.keyboard_arrow_up,
              repeat: true,
              onPress: () => _key(AKey.up)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              KeyBtn(
                  icon: Icons.keyboard_arrow_left,
                  repeat: true,
                  onPress: () => _key(AKey.left)),
              KeyBtn(
                  label: 'OK',
                  size: 84,
                  color: Colors.teal,
                  onPress: () => _key(AKey.ok)),
              KeyBtn(
                  icon: Icons.keyboard_arrow_right,
                  repeat: true,
                  onPress: () => _key(AKey.right)),
            ],
          ),
          KeyBtn(
              icon: Icons.keyboard_arrow_down,
              repeat: true,
              onPress: () => _key(AKey.down)),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              KeyBtn(
                  icon: Icons.volume_down,
                  repeat: true,
                  onPress: () => _key(AKey.volDown)),
              KeyBtn(icon: Icons.volume_off, onPress: () => _key(AKey.mute)),
              KeyBtn(
                  icon: Icons.volume_up,
                  repeat: true,
                  onPress: () => _key(AKey.volUp)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              KeyBtn(icon: Icons.skip_previous, onPress: () => _key(AKey.prev)),
              KeyBtn(
                  icon: Icons.play_arrow, onPress: () => _key(AKey.playPause)),
              KeyBtn(icon: Icons.skip_next, onPress: () => _key(AKey.next)),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  decoration: const InputDecoration(
                    labelText: 'Ketik ke STB',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _sendText(),
                ),
              ),
              IconButton(onPressed: _sendText, icon: const Icon(Icons.send)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              OutlinedButton.icon(
                onPressed: () => _key(AKey.del),
                icon: const Icon(Icons.backspace),
                label: const Text('Hapus'),
              ),
              OutlinedButton.icon(
                onPressed: () => _key(AKey.enter),
                icon: const Icon(Icons.keyboard_return),
                label: const Text('Enter'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Ketik hanya mendukung huruf/angka/simbol dasar (ASCII).',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Tombol bulat. Kirim saat ditekan; jika [repeat], ulangi saat ditahan.
class KeyBtn extends StatefulWidget {
  final IconData? icon;
  final String? label;
  final VoidCallback onPress;
  final bool repeat;
  final double size;
  final Color? color;

  const KeyBtn({
    super.key,
    this.icon,
    this.label,
    required this.onPress,
    this.repeat = false,
    this.size = 68,
    this.color,
  });

  @override
  State<KeyBtn> createState() => _KeyBtnState();
}

class _KeyBtnState extends State<KeyBtn> {
  Timer? _t;

  void _down() {
    HapticFeedback.selectionClick();
    widget.onPress();
    if (widget.repeat) {
      _t?.cancel();
      _t = Timer(const Duration(milliseconds: 450), () {
        _t = Timer.periodic(
            const Duration(milliseconds: 160), (_) => widget.onPress());
      });
    }
  }

  void _up() {
    _t?.cancel();
    _t = null;
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Material(
        color: widget.color ?? Theme.of(context).colorScheme.secondaryContainer,
        shape: const CircleBorder(),
        child: InkResponse(
          customBorder: const CircleBorder(),
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(),
          onTapCancel: _up,
          onTap: () {},
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: Center(
              child: widget.icon != null
                  ? Icon(widget.icon, size: widget.size * 0.45)
                  : Text(widget.label ?? '',
                      style: TextStyle(
                          fontSize: widget.size * 0.3,
                          fontWeight: FontWeight.bold)),
            ),
          ),
        ),
      ),
    );
  }
}
