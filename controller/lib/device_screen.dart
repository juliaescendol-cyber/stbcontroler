import 'package:flutter/material.dart';

import 'api.dart';
import 'files_tab.dart';
import 'main.dart' show DeviceFormScreen;
import 'remote_tab.dart';
import 'screen_tab.dart';
import 'terminal_tab.dart';

class DeviceScreen extends StatefulWidget {
  final Device device;
  const DeviceScreen({super.key, required this.device});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  late final Api api;
  int _index = 0;
  Map<String, dynamic>? _info;
  String? _status;

  @override
  void initState() {
    super.initState();
    api = Api(widget.device);
    _connect();
  }

  @override
  void dispose() {
    api.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _status = null;
      _info = null;
    });
    api.reset();
    try {
      final i = await api.info();
      if (mounted) setState(() => _info = i);
    } catch (e) {
      if (mounted) setState(() => _status = e.toString());
    }
  }

  Future<void> _settings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => DeviceFormScreen(existing: widget.device)),
    );
    api.reset();
    _connect();
  }

  Future<void> _reboot() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Reboot STB?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Reboot')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await api.reboot();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      }
    }
  }

  String _subtitle() {
    final i = _info;
    if (i == null) return _status ?? 'Menghubungkan...';
    final free = ((i['freeKb'] as num?) ?? 0) * 1024;
    final model = (i['model'] ?? '').toString();
    final safe = i['fullFs'] == true ? '' : ' · mode aman';
    return 'Terhubung (${api.currentHost}) · $model · sisa ${formatBytes(free)}$safe';
  }

  @override
  Widget build(BuildContext context) {
    final connected = _info != null;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.device.name, style: const TextStyle(fontSize: 18)),
            Text(
              _subtitle(),
              style: TextStyle(
                fontSize: 12,
                color: connected
                    ? Colors.greenAccent
                    : (_status != null ? Colors.redAccent : Colors.amber),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          IconButton(onPressed: _connect, icon: const Icon(Icons.refresh)),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'settings') _settings();
              if (v == 'reboot') _reboot();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'settings', child: Text('Pengaturan koneksi')),
              PopupMenuItem(value: 'reboot', child: Text('Reboot STB')),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: [
          RemoteTab(api: api),
          ScreenTab(api: api, active: _index == 1),
          FilesTab(api: api),
          TerminalTab(api: api),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.settings_remote), label: 'Remote'),
          NavigationDestination(
              icon: Icon(Icons.screen_share), label: 'Layar'),
          NavigationDestination(icon: Icon(Icons.folder), label: 'File'),
          NavigationDestination(icon: Icon(Icons.terminal), label: 'Terminal'),
        ],
      ),
    );
  }
}
