import 'package:flutter/material.dart';

import 'api.dart';

class TerminalTab extends StatefulWidget {
  final Api api;
  const TerminalTab({super.key, required this.api});

  @override
  State<TerminalTab> createState() => _TerminalTabState();
}

class _TerminalTabState extends State<TerminalTab> {
  final TextEditingController _cmd = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<String> _log = [];
  bool _busy = false;

  @override
  void dispose() {
    _cmd.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _run([String? c]) async {
    final cmd = (c ?? _cmd.text).trim();
    if (cmd.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _log.add('\$ $cmd');
    });
    _scrollDown();
    try {
      final out = await widget.api.shell(cmd);
      if (mounted) {
        setState(() => _log.add(out.isEmpty ? '(tanpa output)' : out.trimRight()));
      }
    } catch (e) {
      if (mounted) setState(() => _log.add('! $e'));
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _cmd.clear();
      }
    }
    _scrollDown();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(8),
            children: [
              for (final c in const [
                'getprop ro.product.model',
                'ip addr show wlan0',
                'df -h',
                'top -n 1 -b | head -n 15',
                'dumpsys window | grep mCurrentFocus',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(label: Text(c), onPressed: () => _run(c)),
                ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(8),
            ),
            child: _log.isEmpty
                ? const Text(
                    'Terminal root STB.\nButuh "Mode akses penuh" aktif di aplikasi STB Agent.',
                    style: TextStyle(color: Colors.white54),
                  )
                : SingleChildScrollView(
                    controller: _scroll,
                    child: SelectableText(
                      _log.join('\n'),
                      style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: Colors.greenAccent),
                    ),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cmd,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    prefixText: '\$ ',
                    hintText: 'perintah...',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _run(),
                ),
              ),
              IconButton(
                onPressed: _busy ? null : () => _run(),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.play_arrow),
              ),
              IconButton(
                onPressed: () => setState(_log.clear),
                icon: const Icon(Icons.delete_sweep),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
