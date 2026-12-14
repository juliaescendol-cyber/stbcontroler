import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Kode tombol Android (KeyEvent).
class AKey {
  static const up = 19;
  static const down = 20;
  static const left = 21;
  static const right = 22;
  static const ok = 23;
  static const back = 4;
  static const home = 3;
  static const menu = 82;
  static const volUp = 24;
  static const volDown = 25;
  static const mute = 164;
  static const power = 26;
  static const playPause = 85;
  static const next = 87;
  static const prev = 88;
  static const enter = 66;
  static const del = 67;
  static const recents = 187;
}

enum ConnMode { auto, local, internet }

String connModeLabel(ConnMode m) {
  switch (m) {
    case ConnMode.auto:
      return 'Otomatis (lokal dulu, lalu internet)';
    case ConnMode.local:
      return 'Hanya WiFi lokal';
    case ConnMode.internet:
      return 'Hanya internet (VPN)';
  }
}

String formatBytes(num b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = b.toDouble();
  var i = 0;
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${u[i]}';
}

class Device {
  final String id;
  String name;
  String localHost;
  String remoteHost;
  int port;
  String token;
  ConnMode mode;

  Device({
    required this.id,
    required this.name,
    this.localHost = '',
    this.remoteHost = '',
    this.port = 8765,
    required this.token,
    this.mode = ConnMode.auto,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'localHost': localHost,
        'remoteHost': remoteHost,
        'port': port,
        'token': token,
        'mode': mode.name,
      };

  factory Device.fromJson(Map<String, dynamic> j) => Device(
        id: j['id'].toString(),
        name: (j['name'] ?? 'STB').toString(),
        localHost: (j['localHost'] ?? '').toString(),
        remoteHost: (j['remoteHost'] ?? '').toString(),
        port: (j['port'] as num?)?.toInt() ?? 8765,
        token: (j['token'] ?? '').toString(),
        mode: ConnMode.values.firstWhere(
          (m) => m.name == j['mode'],
          orElse: () => ConnMode.auto,
        ),
      );
}

class DeviceStore {
  static const _key = 'devices_v1';

  static Future<List<Device>> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_key);
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => Device.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<Device> devices) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
        _key, jsonEncode(devices.map((d) => d.toJson()).toList()));
  }

  static Future<void> upsert(Device d) async {
    final list = await load();
    final i = list.indexWhere((x) => x.id == d.id);
    if (i >= 0) {
      list[i] = d;
    } else {
      list.add(d);
    }
    await save(list);
  }

  static Future<void> remove(String id) async {
    final list = await load();
    list.removeWhere((x) => x.id == id);
    await save(list);
  }
}

class FileEntry {
  final String name;
  final bool dir;
  final int size;
  final String mtime;

  FileEntry(this.name, this.dir, this.size, this.mtime);

  factory FileEntry.fromJson(Map<String, dynamic> j) => FileEntry(
        j['name'].toString(),
        j['dir'] == true,
        (j['size'] as num?)?.toInt() ?? 0,
        (j['mtime'] ?? '').toString(),
      );
}

class ApiException implements Exception {
  final String message;
  ApiException(this.message);

  @override
  String toString() => message;
}

class Api {
  final Device device;
  final http.Client _client = http.Client();
  Uri? _base;

  Api(this.device);

  Map<String, String> get headers => {'Authorization': 'Bearer ${device.token}'};

  void reset() => _base = null;

  void dispose() => _client.close();

  String get currentHost => _base?.host ?? '';

  Uri _mk(String host) =>
      Uri(scheme: 'http', host: host, port: device.port);

  Future<bool> _ping(String host) async {
    if (host.isEmpty) return false;
    try {
      final r = await _client
          .get(_mk(host).replace(path: '/ping'))
          .timeout(const Duration(milliseconds: 1500));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<Uri> base() async {
    if (_base != null) return _base!;
    final local = device.localHost.trim();
    final remote = device.remoteHost.trim();
    String? host;
    switch (device.mode) {
      case ConnMode.local:
        host = local;
        break;
      case ConnMode.internet:
        host = remote;
        break;
      case ConnMode.auto:
        if (await _ping(local)) {
          host = local;
        } else if (await _ping(remote)) {
          host = remote;
        } else {
          host = local.isNotEmpty ? local : remote;
        }
        break;
    }
    if (host.isEmpty) {
      throw ApiException(
          'Alamat belum diisi untuk mode ini. Buka pengaturan koneksi.');
    }
    _base = _mk(host);
    return _base!;
  }

  Future<Uri> url(String path, [Map<String, String>? query]) async {
    final b = await base();
    return b.replace(path: path, queryParameters: query);
  }

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on ApiException {
      rethrow;
    } on TimeoutException {
      _base = null;
      throw ApiException('Waktu habis. Cek koneksi ke STB.');
    } on SocketException {
      _base = null;
      throw ApiException(
          'Tidak bisa terhubung ke STB. Pastikan satu WiFi atau VPN aktif.');
    } on http.ClientException {
      _base = null;
      throw ApiException('Koneksi ke STB gagal.');
    }
  }

  Future<dynamic> _call(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    int timeoutSec = 12,
  }) {
    return _guard<dynamic>(() async {
      final u = await url(path, query);
      final h = <String, String>{...headers};
      http.Response r;
      if (method == 'GET') {
        r = await _client.get(u, headers: h).timeout(Duration(seconds: timeoutSec));
      } else {
        h['Content-Type'] = 'application/json';
        r = await _client
            .post(u, headers: h, body: jsonEncode(body ?? {}))
            .timeout(Duration(seconds: timeoutSec));
      }
      final text = utf8.decode(r.bodyBytes, allowMalformed: true);
      dynamic data;
      if (text.isNotEmpty) {
        try {
          data = jsonDecode(text);
        } catch (_) {}
      }
      if (r.statusCode == 401) {
        throw ApiException('Tidak diizinkan. Pasangkan ulang perangkat ini.');
      }
      if (r.statusCode >= 400) {
        final msg = (data is Map && data['error'] != null)
            ? data['error'].toString()
            : 'Error ${r.statusCode}';
        throw ApiException(msg);
      }
      return data;
    });
  }

  // ------------------------------------------------------------ pairing
  static Future<String> pair(
      String host, int port, String code, String myName) async {
    try {
      final u = Uri(scheme: 'http', host: host, port: port, path: '/pair');
      final r = await http
          .post(u,
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'code': code, 'name': myName}))
          .timeout(const Duration(seconds: 8));
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      if (r.statusCode != 200) {
        throw ApiException(
            (j is Map ? j['error'] : null)?.toString() ?? 'Pairing gagal (${r.statusCode})');
      }
      return (j as Map)['token'].toString();
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('Waktu habis. Cek alamat IP dan jaringan.');
    } on SocketException {
      throw ApiException('Tidak bisa terhubung ke $host:$port');
    } on http.ClientException {
      throw ApiException('Tidak bisa terhubung ke $host:$port');
    } on FormatException {
      throw ApiException('Respons tidak dikenali. Pastikan itu alamat STB Agent.');
    }
  }

  // ------------------------------------------------------------ perintah
  Future<Map<String, dynamic>> info() async {
    final d = await _call('GET', '/info');
    return Map<String, dynamic>.from(d as Map);
  }

  Future<void> key(int code) async {
    await _call('POST', '/key', body: {'code': code});
  }

  Future<void> text(String t) async {
    await _call('POST', '/text', body: {'text': t});
  }

  Future<void> tap(int x, int y) async {
    await _call('POST', '/tap', body: {'x': x, 'y': y});
  }

  Future<void> swipe(int x1, int y1, int x2, int y2, int dur) async {
    await _call('POST', '/swipe',
        body: {'x1': x1, 'y1': y1, 'x2': x2, 'y2': y2, 'dur': dur});
  }

  Future<String> shell(String cmd) async {
    final d = await _call('POST', '/shell', body: {'cmd': cmd}, timeoutSec: 40);
    return (d as Map)['output']?.toString() ?? '';
  }

  Future<String> install(String path) async {
    final d =
        await _call('POST', '/install', body: {'path': path}, timeoutSec: 200);
    return (d as Map)['output']?.toString() ?? '';
  }

  Future<void> reboot() async {
    await _call('POST', '/reboot');
  }

  Future<Uint8List> screen() => _guard<Uint8List>(() async {
        final u = await url('/screen');
        final r = await _client
            .get(u, headers: headers)
            .timeout(const Duration(seconds: 15));
        if (r.statusCode != 200) {
          throw ApiException('Gagal mengambil layar (${r.statusCode}). Cek izin root di STB.');
        }
        return r.bodyBytes;
      });

  // ------------------------------------------------------------ file
  Future<Map<String, dynamic>> list(String path) async {
    final d = await _call('GET', '/fs/list', query: {'path': path});
    return Map<String, dynamic>.from(d as Map);
  }

  Future<void> mkdir(String path) async {
    await _call('POST', '/fs/mkdir', body: {'path': path});
  }

  Future<void> delete(String path) async {
    await _call('POST', '/fs/delete', body: {'path': path}, timeoutSec: 60);
  }

  Future<void> rename(String path, String newName) async {
    await _call('POST', '/fs/rename', body: {'path': path, 'newName': newName});
  }

  String _errOf(String body, int code) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] != null) return j['error'].toString();
    } catch (_) {}
    return 'Error $code';
  }

  Future<void> upload(File file, String destDir, String name,
      void Function(int sent, int total) onProgress) async {
    final u = await url('/fs/upload', {'dir': destDir, 'name': name});
    final total = await file.length();
    final hc = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await hc.postUrl(u);
      req.headers.set('Authorization', 'Bearer ${device.token}');
      req.headers.contentType = ContentType.binary;
      req.contentLength = total;
      var sent = 0;
      await req.addStream(file.openRead().map((c) {
        sent += c.length;
        onProgress(sent, total);
        return c;
      }));
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      if (resp.statusCode != 200) {
        throw ApiException(_errOf(body, resp.statusCode));
      }
    } on SocketException {
      _base = null;
      throw ApiException('Koneksi terputus saat mengunggah.');
    } finally {
      hc.close(force: true);
    }
  }

  Future<void> download(String remotePath, File dest,
      void Function(int got, int total) onProgress) async {
    final u = await url('/fs/download', {'path': remotePath});
    final hc = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    IOSink? sink;
    try {
      final req = await hc.getUrl(u);
      req.headers.set('Authorization', 'Bearer ${device.token}');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        final b = await utf8.decodeStream(resp);
        throw ApiException(_errOf(b, resp.statusCode));
      }
      final total = resp.contentLength;
      sink = dest.openWrite();
      var got = 0;
      await for (final chunk in resp) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(got, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } on SocketException {
      _base = null;
      throw ApiException('Koneksi terputus saat mengunduh.');
    } catch (e) {
      try {
        await sink?.close();
      } catch (_) {}
      if (await dest.exists()) {
        try {
          await dest.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      hc.close(force: true);
    }
  }
}
