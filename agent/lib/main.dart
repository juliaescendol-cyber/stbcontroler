import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';

import 'core.dart';

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  await AgentCore(service).start();
}

Future<void> initService() async {
  final service = FlutterBackgroundService();
  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: onStart,
      autoStart: true,
      autoStartOnBoot: true,
      isForegroundMode: true,
      initialNotificationTitle: 'STB Agent',
      initialNotificationContent: 'Siap menerima koneksi dari HP',
    ),
    iosConfiguration: IosConfiguration(),
  );
  if (!await service.isRunning()) {
    await service.startService();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AgentApp());
  try {
    await initService();
  } catch (_) {}
}

class AgentApp extends StatelessWidget {
  const AgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'STB Agent',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: const AgentHome(),
    );
  }
}

class AgentHome extends StatefulWidget {
  const AgentHome({super.key});

  @override
  State<AgentHome> createState() => _AgentHomeState();
}

class _AgentHomeState extends State<AgentHome> {
  final FlutterBackgroundService _svc = FlutterBackgroundService();
  StreamSubscription? _sub;
  Timer? _tick;
  Map<String, dynamic>? _info;

  @override
  void initState() {
    super.initState();
    _sub = _svc.on('info').listen((e) {
      if (e != null && mounted) setState(() => _info = e);
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    Future.delayed(const Duration(seconds: 2), () => _svc.invoke('getInfo'));
    Future.delayed(const Duration(seconds: 5), () => _svc.invoke('getInfo'));
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i = _info;
    final ips = ((i?['ips'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList();
    final port = (i?['port'] as num?)?.toInt() ?? kPort;
    final expiry = (i?['expiry'] as num?)?.toInt() ?? 0;
    var remaining =
        (expiry - DateTime.now().millisecondsSinceEpoch) ~/ 1000;
    if (remaining < 0) remaining = 0;
    final root = (i?['root'] as num?)?.toInt() ?? -1;
    final fullFs = i?['fullFs'] == true;
    final devices = (i?['devices'] as num?)?.toInt() ?? 0;
    final error = i?['error']?.toString();
    final pin = i?['pin']?.toString() ?? '------';

    return Scaffold(
      appBar: AppBar(title: const Text('STB Agent')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                child: ListTile(
                  leading: Icon(
                    i == null ? Icons.hourglass_top : Icons.check_circle,
                    color: i == null ? Colors.amber : Colors.greenAccent,
                  ),
                  title: Text(i == null
                      ? 'Memulai layanan...'
                      : 'Agent aktif, menunggu koneksi dari HP'),
                  subtitle: error != null ? Text(error) : null,
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Alamat STB (isi di aplikasi HP)',
                          style: TextStyle(fontSize: 16)),
                      const SizedBox(height: 8),
                      if (ips.isEmpty)
                        const Text('Tidak ada jaringan terdeteksi')
                      else
                        for (final ip in ips)
                          Text('$ip : $port',
                              style: const TextStyle(
                                  fontSize: 30, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 20),
                      const Text('Kode pairing', style: TextStyle(fontSize: 16)),
                      const SizedBox(height: 4),
                      Text(pin,
                          style: const TextStyle(
                              fontSize: 56,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 8)),
                      Text('Berlaku ${remaining ~/ 60}:${(remaining % 60).toString().padLeft(2, '0')}  ·  sekali pakai'),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        autofocus: true,
                        onPressed: () => _svc.invoke('newPin'),
                        child: const Text('Buat kode baru'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        root == 1 ? Icons.verified_user : Icons.warning_amber,
                        color: root == 1 ? Colors.greenAccent : Colors.amber,
                      ),
                      title: Text(root == 1
                          ? 'Akses root: OK'
                          : root == 0
                              ? 'Akses root: TIDAK didapat'
                              : 'Akses root: memeriksa...'),
                      subtitle: root == 1
                          ? null
                          : const Text(
                              'Jika muncul popup izin root (Magisk/SuperSU), pilih Izinkan, lalu tekan Cek ulang.'),
                      trailing: TextButton(
                        onPressed: () => _svc.invoke('recheckRoot'),
                        child: const Text('Cek ulang'),
                      ),
                    ),
                    SwitchListTile(
                      title: const Text('Mode akses penuh'),
                      subtitle: const Text(
                          'Aktif: terminal + semua folder sistem bisa diakses dari HP. Mati: hanya penyimpanan umum (/sdcard).'),
                      value: fullFs,
                      onChanged: (v) => _svc.invoke('setFullFs', {'value': v}),
                    ),
                    ListTile(
                      title: Text('HP terpasang: $devices'),
                      trailing: TextButton(
                        onPressed: devices == 0
                            ? null
                            : () => _svc.invoke('clearDevices'),
                        child: const Text('Lupakan semua'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Biarkan aplikasi ini terpasang. Layanan berjalan di latar belakang dan otomatis aktif saat STB menyala.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
