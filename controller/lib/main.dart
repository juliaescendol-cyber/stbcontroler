import 'package:flutter/material.dart';

import 'api.dart';
import 'device_screen.dart';

void main() => runApp(const ControllerApp());

class ControllerApp extends StatelessWidget {
  const ControllerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'STB Remote',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: const DeviceListScreen(),
    );
  }
}

class DeviceListScreen extends StatefulWidget {
  const DeviceListScreen({super.key});

  @override
  State<DeviceListScreen> createState() => _DeviceListScreenState();
}

class _DeviceListScreenState extends State<DeviceListScreen> {
  List<Device>? _devices;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final l = await DeviceStore.load();
    if (mounted) setState(() => _devices = l);
  }

  Future<void> _add() async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => const DeviceFormScreen()));
    _load();
  }

  Future<void> _open(Device d) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => DeviceScreen(device: d)));
    _load();
  }

  Future<void> _edit(Device d) async {
    await Navigator.push(
        context, MaterialPageRoute(builder: (_) => DeviceFormScreen(existing: d)));
    _load();
  }

  Future<void> _delete(Device d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Hapus perangkat?'),
        content: Text('"${d.name}" akan dihapus dari daftar HP ini.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok == true) {
      await DeviceStore.remove(d.id);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _devices;
    return Scaffold(
      appBar: AppBar(title: const Text('STB Remote')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Tambah STB'),
      ),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : list.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Belum ada STB.\nPasang aplikasi STB Agent di STB, lalu tekan "Tambah STB" dan masukkan IP serta kode pairing yang tampil di layar TV.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    for (final d in list)
                      ListTile(
                        leading: const Icon(Icons.tv),
                        title: Text(d.name),
                        subtitle: Text(
                            '${d.localHost.isEmpty ? '-' : d.localHost}'
                            '${d.remoteHost.isEmpty ? '' : '  ·  VPN: ${d.remoteHost}'}'),
                        onTap: () => _open(d),
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'edit') _edit(d);
                            if (v == 'delete') _delete(d);
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'edit', child: Text('Pengaturan koneksi')),
                            PopupMenuItem(value: 'delete', child: Text('Hapus')),
                          ],
                        ),
                      ),
                  ],
                ),
    );
  }
}

class DeviceFormScreen extends StatefulWidget {
  final Device? existing;
  const DeviceFormScreen({super.key, this.existing});

  @override
  State<DeviceFormScreen> createState() => _DeviceFormScreenState();
}

class _DeviceFormScreenState extends State<DeviceFormScreen> {
  late final TextEditingController _name;
  late final TextEditingController _local;
  late final TextEditingController _remote;
  late final TextEditingController _port;
  final TextEditingController _code = TextEditingController();
  ConnMode _mode = ConnMode.auto;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final d = widget.existing;
    _name = TextEditingController(text: d?.name ?? 'TV Ruang Keluarga');
    _local = TextEditingController(text: d?.localHost ?? '');
    _remote = TextEditingController(text: d?.remoteHost ?? '');
    _port = TextEditingController(text: (d?.port ?? 8765).toString());
    _mode = d?.mode ?? ConnMode.auto;
  }

  @override
  void dispose() {
    _name.dispose();
    _local.dispose();
    _remote.dispose();
    _port.dispose();
    _code.dispose();
    super.dispose();
  }

  void _snack(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _save() async {
    final name = _name.text.trim().isEmpty ? 'STB' : _name.text.trim();
    final local = _local.text.trim();
    final remote = _remote.text.trim();
    final port = int.tryParse(_port.text.trim()) ?? 8765;
    final code = _code.text.trim();
    final ex = widget.existing;

    if (local.isEmpty && remote.isEmpty) {
      _snack('Isi minimal satu alamat (IP lokal atau IP VPN).');
      return;
    }
    if (ex == null && code.isEmpty) {
      _snack('Masukkan kode pairing yang tampil di layar STB.');
      return;
    }

    setState(() => _busy = true);
    try {
      var token = ex?.token ?? '';
      if (code.isNotEmpty) {
        final host = (_mode == ConnMode.internet && remote.isNotEmpty)
            ? remote
            : (local.isNotEmpty ? local : remote);
        token = await Api.pair(host, port, code, 'HP');
      }
      final d = ex ??
          Device(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            name: name,
            token: token,
          );
      d.name = name;
      d.localHost = local;
      d.remoteHost = remote;
      d.port = port;
      d.token = token;
      d.mode = _mode;
      await DeviceStore.upsert(d);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _snack(e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Scaffold(
      appBar: AppBar(
          title: Text(editing ? 'Pengaturan koneksi' : 'Tambah STB')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _name,
            decoration: const InputDecoration(
                labelText: 'Nama', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _local,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'IP WiFi lokal',
              hintText: '192.168.1.18',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _remote,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'IP internet / VPN (opsional)',
              hintText: 'IP Tailscale, mis. 100.x.y.z',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _port,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
                labelText: 'Port', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ConnMode>(
            value: _mode,
            decoration: const InputDecoration(
                labelText: 'Mode koneksi', border: OutlineInputBorder()),
            items: [
              for (final m in ConnMode.values)
                DropdownMenuItem(value: m, child: Text(connModeLabel(m))),
            ],
            onChanged: (v) => setState(() => _mode = v ?? ConnMode.auto),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: editing
                  ? 'Kode pairing (isi hanya jika ingin pairing ulang)'
                  : 'Kode pairing dari layar STB',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text(editing ? 'Simpan' : 'Pairing dan simpan'),
          ),
          const SizedBox(height: 16),
          const Text(
            'Untuk akses lewat internet, pasang Tailscale di HP dan di STB, lalu isi "IP internet / VPN" dengan IP Tailscale STB. Jangan membuka port STB langsung ke internet.',
          ),
        ],
      ),
    );
  }
}
