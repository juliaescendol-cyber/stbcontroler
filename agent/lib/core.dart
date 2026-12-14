import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const int kPort = 8765;

class _Err implements Exception {
  final int code;
  final String msg;
  _Err(this.code, this.msg);
}

/// Bungkus string untuk shell (single quote).
String _q(String s) => "'${s.replaceAll("'", "'\\''")}'";

/// Shell root permanen untuk perintah cepat (tombol remote, tap, swipe).
class RootShell {
  Process? _p;

  Future<void> _ensure() async {
    if (_p != null) return;
    final p = await Process.start('su', []);
    p.stdout.listen((_) {}, onError: (_) {});
    p.stderr.listen((_) {}, onError: (_) {});
    p.exitCode.then((_) {
      if (identical(_p, p)) _p = null;
    });
    _p = p;
  }

  Future<void> run(String cmd) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _ensure();
        _p!.stdin.writeln(cmd);
        await _p!.stdin.flush();
        return;
      } catch (_) {
        _p = null;
      }
    }
    throw _Err(500, 'Tidak bisa menjalankan perintah root (su).');
  }
}

class AgentCore {
  final ServiceInstance service;
  AgentCore(this.service);

  late SharedPreferences prefs;
  HttpServer? _server;
  final RootShell _shell = RootShell();
  Map<String, String> _devices = {}; // token -> nama HP
  String _pin = '';
  int _pinExpiry = 0;
  bool _fullFs = false;
  bool? _root;
  int _fails = 0;
  int _lockedUntil = 0;
  bool _capBusy = false;
  String? _error;
  final Random _rng = Random.secure();

  // ---------------------------------------------------------------- start
  Future<void> start() async {
    prefs = await SharedPreferences.getInstance();
    _fullFs = prefs.getBool('fullFs') ?? false;
    final raw = prefs.getString('devices');
    if (raw != null) {
      try {
        _devices = (jsonDecode(raw) as Map)
            .map((k, v) => MapEntry(k.toString(), v.toString()));
      } catch (_) {}
    }
    _newPin();

    service.on('setFullFs').listen((e) async {
      _fullFs = (e?['value'] ?? false) == true;
      await prefs.setBool('fullFs', _fullFs);
      _push();
    });
    service.on('newPin').listen((_) {
      _newPin();
      _push();
    });
    service.on('clearDevices').listen((_) async {
      _devices.clear();
      await _saveDevices();
      _push();
    });
    service.on('recheckRoot').listen((_) async {
      await _checkRoot();
      _push();
    });
    service.on('getInfo').listen((_) => _push());

    await _bind();
    Timer.periodic(const Duration(seconds: 2), (_) {
      if (DateTime.now().millisecondsSinceEpoch > _pinExpiry) _newPin();
      _push();
    });
    _push();
    await _checkRoot();
    _push();
  }

  Future<void> _bind() async {
    try {
      _server =
          await HttpServer.bind(InternetAddress.anyIPv4, kPort, shared: true);
      _error = null;
      _server!.listen(_handle, onError: (_) {});
    } catch (e) {
      _error = 'Gagal membuka port $kPort: $e';
      Timer(const Duration(seconds: 5), _bind);
    }
  }

  Future<void> _checkRoot() async {
    try {
      final r = await Process.run('su', ['-c', 'id'])
          .timeout(const Duration(seconds: 30));
      _root = r.exitCode == 0 && r.stdout.toString().contains('uid=0');
    } catch (_) {
      _root = false;
    }
  }

  Future<void> _push() async {
    final ips = <String>[];
    try {
      final list = await NetworkInterface.list(
          type: InternetAddressType.IPv4, includeLoopback: false);
      for (final ni in list) {
        for (final a in ni.addresses) {
          if (!a.isLoopback) ips.add(a.address);
        }
      }
    } catch (_) {}
    service.invoke('info', {
      'pin': _pin,
      'expiry': _pinExpiry,
      'ips': ips,
      'devices': _devices.length,
      'fullFs': _fullFs,
      'root': _root == null ? -1 : (_root! ? 1 : 0),
      'port': kPort,
      'error': _error,
    });
  }

  void _newPin() {
    _pin = (100000 + _rng.nextInt(900000)).toString();
    _pinExpiry = DateTime.now().millisecondsSinceEpoch + 10 * 60 * 1000;
  }

  String _newToken() {
    final b = List<int>.generate(32, (_) => _rng.nextInt(256));
    return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _saveDevices() async {
    await prefs.setString('devices', jsonEncode(_devices));
  }

  // ---------------------------------------------------------------- helpers
  Future<ProcessResult> _suFull(String cmd, {int timeoutSec = 20}) =>
      Process.run('su', ['-c', cmd]).timeout(Duration(seconds: timeoutSec));

  Future<String> _su(String cmd, {int timeoutSec = 20}) async {
    final r = await _suFull(cmd, timeoutSec: timeoutSec);
    return r.stdout.toString();
  }

  Future<Map<String, dynamic>> _body(HttpRequest req) async {
    final s = await utf8.decoder.bind(req).join();
    if (s.isEmpty) return {};
    final j = jsonDecode(s);
    return j is Map ? Map<String, dynamic>.from(j) : {};
  }

  Future<void> _json(HttpResponse res, Object data, [int status = 200]) async {
    res.statusCode = status;
    res.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
    final bytes = utf8.encode(jsonEncode(data));
    res.contentLength = bytes.length;
    res.add(bytes);
    await res.close();
  }

  Future<void> _safeJson(HttpResponse res, Object data, int status) async {
    try {
      await _json(res, data, status);
    } catch (_) {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  bool _authed(HttpRequest req) {
    final h = req.headers.value('authorization');
    if (h == null || !h.startsWith('Bearer ')) return false;
    return _devices.containsKey(h.substring(7).trim());
  }

  String _safePath(String? p) {
    if (p == null || p.isEmpty) throw _Err(400, 'Path kosong');
    if (!p.startsWith('/')) throw _Err(400, 'Path harus absolut');
    if (p.contains('\u0000')) throw _Err(400, 'Path tidak valid');
    final parts = p.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.contains('..')) throw _Err(400, 'Path tidak valid');
    final norm = '/${parts.join('/')}';
    if (!_fullFs) {
      final ok = norm == '/sdcard' ||
          norm.startsWith('/sdcard/') ||
          norm == '/storage/emulated/0' ||
          norm.startsWith('/storage/emulated/0/');
      if (!ok) {
        throw _Err(403,
            'Akses dibatasi ke penyimpanan umum. Aktifkan "Mode akses penuh" di aplikasi STB Agent.');
      }
    }
    return norm;
  }

  String _safeName(String? n) {
    final name = (n ?? '').trim();
    if (name.isEmpty || name.contains('/') || name == '.' || name == '..') {
      throw _Err(400, 'Nama file tidak valid');
    }
    return name;
  }

  // ---------------------------------------------------------------- router
  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      final path = req.uri.path;
      if (path == '/ping') {
        await _json(res, {'ok': true, 'app': 'stb-agent'});
        return;
      }
      if (path == '/pair' && req.method == 'POST') {
        await _pair(req);
        return;
      }
      if (!_authed(req)) {
        await _json(res, {'error': 'Tidak diizinkan'}, 401);
        return;
      }
      switch ('${req.method} $path') {
        case 'GET /info':
          await _json(res, await _info());
          break;
        case 'POST /key':
          await _key(req);
          break;
        case 'POST /text':
          await _text(req);
          break;
        case 'POST /tap':
          await _tap(req);
          break;
        case 'POST /swipe':
          await _swipe(req);
          break;
        case 'POST /shell':
          await _shellCmd(req);
          break;
        case 'POST /install':
          await _install(req);
          break;
        case 'POST /reboot':
          await _json(res, {'ok': true});
          Timer(const Duration(seconds: 1), () => _suFull('reboot'));
          break;
        case 'GET /screen':
          await _screen(req);
          break;
        case 'GET /fs/list':
          await _fsList(req);
          break;
        case 'GET /fs/download':
          await _fsDownload(req);
          break;
        case 'POST /fs/upload':
          await _fsUpload(req);
          break;
        case 'POST /fs/mkdir':
          await _fsMkdir(req);
          break;
        case 'POST /fs/delete':
          await _fsDelete(req);
          break;
        case 'POST /fs/rename':
          await _fsRename(req);
          break;
        default:
          await _json(res, {'error': 'Tidak ditemukan'}, 404);
      }
    } on _Err catch (e) {
      await _safeJson(res, {'error': e.msg}, e.code);
    } catch (e) {
      await _safeJson(res, {'error': 'Kesalahan server: $e'}, 500);
    }
  }

  // ---------------------------------------------------------------- pairing
  Future<void> _pair(HttpRequest req) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now < _lockedUntil) {
      await _json(req.response,
          {'error': 'Terlalu banyak percobaan. Coba lagi sebentar.'}, 429);
      return;
    }
    final b = await _body(req);
    final code = (b['code'] ?? '').toString().trim();
    if (code.isNotEmpty && code == _pin && now < _pinExpiry) {
      final tok = _newToken();
      _devices[tok] = (b['name'] ?? 'HP').toString();
      await _saveDevices();
      _fails = 0;
      _newPin();
      await _json(req.response, {'token': tok});
      _push();
    } else {
      _fails++;
      if (_fails >= 5) {
        _lockedUntil = now + 60000;
        _fails = 0;
      }
      await _json(req.response, {'error': 'Kode salah atau kedaluwarsa'}, 403);
    }
  }

  // ---------------------------------------------------------------- info
  Future<Map<String, dynamic>> _info() async {
    final out = await _su(
        'getprop ro.product.model; echo ---; getprop ro.build.version.release; echo ---; wm size; echo ---; df -k /sdcard | tail -n 1');
    final parts = out.split('---');
    String at(int i) => i < parts.length ? parts[i].trim() : '';
    var w = 0, h = 0;
    final m = RegExp(r'(\d+)x(\d+)').allMatches(at(2)).toList();
    if (m.isNotEmpty) {
      w = int.parse(m.last.group(1)!);
      h = int.parse(m.last.group(2)!);
    }
    var totalKb = 0, freeKb = 0;
    final f = at(3).split(RegExp(r'\s+'));
    if (f.length >= 4) {
      totalKb = int.tryParse(f[1]) ?? 0;
      freeKb = int.tryParse(f[3]) ?? 0;
    }
    return {
      'model': at(0),
      'android': at(1),
      'width': w,
      'height': h,
      'totalKb': totalKb,
      'freeKb': freeKb,
      'fullFs': _fullFs,
    };
  }

  // ---------------------------------------------------------------- remote
  Future<void> _key(HttpRequest req) async {
    final b = await _body(req);
    final code = (b['code'] as num?)?.toInt();
    if (code == null || code < 0 || code > 400) {
      throw _Err(400, 'Kode tombol tidak valid');
    }
    await _shell.run('input keyevent $code');
    await _json(req.response, {'ok': true});
  }

  Future<void> _text(HttpRequest req) async {
    final b = await _body(req);
    var t = (b['text'] ?? '').toString().replaceAll('\n', '');
    if (t.isEmpty) throw _Err(400, 'Teks kosong');
    if (t.length > 500) t = t.substring(0, 500);
    t = t.replaceAll(' ', '%s');
    await _shell.run('input text ${_q(t)}');
    await _json(req.response, {'ok': true});
  }

  int _coord(dynamic v) {
    final n = (v as num?)?.toInt();
    if (n == null || n < 0 || n > 10000) throw _Err(400, 'Koordinat tidak valid');
    return n;
  }

  Future<void> _tap(HttpRequest req) async {
    final b = await _body(req);
    await _shell.run('input tap ${_coord(b['x'])} ${_coord(b['y'])}');
    await _json(req.response, {'ok': true});
  }

  Future<void> _swipe(HttpRequest req) async {
    final b = await _body(req);
    final dur = ((b['dur'] as num?)?.toInt() ?? 300).clamp(50, 3000);
    await _shell.run(
        'input swipe ${_coord(b['x1'])} ${_coord(b['y1'])} ${_coord(b['x2'])} ${_coord(b['y2'])} $dur');
    await _json(req.response, {'ok': true});
  }

  // ---------------------------------------------------------------- shell
  Future<void> _shellCmd(HttpRequest req) async {
    if (!_fullFs) {
      throw _Err(403,
          'Terminal dimatikan. Aktifkan "Mode akses penuh" di aplikasi STB Agent.');
    }
    final b = await _body(req);
    final cmd = (b['cmd'] ?? '').toString();
    if (cmd.trim().isEmpty) throw _Err(400, 'Perintah kosong');
    final r = await _suFull(cmd, timeoutSec: 30);
    var out = '${r.stdout}${r.stderr}';
    if (out.length > 20000) out = '${out.substring(0, 20000)}\n...(dipotong)';
    await _json(req.response, {'output': out, 'exit': r.exitCode});
  }

  Future<void> _install(HttpRequest req) async {
    final b = await _body(req);
    final p = _safePath(b['path']?.toString());
    final r = await _suFull('pm install -r ${_q(p)}', timeoutSec: 180);
    final out = '${r.stdout}${r.stderr}'.trim();
    await _json(req.response, {'output': out, 'ok': out.contains('Success')});
  }

  // ---------------------------------------------------------------- layar
  Future<void> _screen(HttpRequest req) async {
    if (_capBusy) throw _Err(429, 'Sibuk');
    _capBusy = true;
    try {
      final r = await Process.run('su', ['-c', 'screencap -p'],
              stdoutEncoding: null)
          .timeout(const Duration(seconds: 15));
      final bytes = Uint8List.fromList((r.stdout as List).cast<int>());
      if (r.exitCode != 0 || bytes.length < 100) {
        throw _Err(500, 'screencap gagal. Pastikan akses root diizinkan.');
      }
      final res = req.response;
      res.statusCode = 200;
      res.headers.contentType = ContentType('image', 'png');
      res.contentLength = bytes.length;
      res.add(bytes);
      await res.close();
    } finally {
      _capBusy = false;
    }
  }

  // ---------------------------------------------------------------- file
  Future<void> _fsList(HttpRequest req) async {
    final p = _safePath(req.uri.queryParameters['path']);
    final dirArg = p == '/' ? '/' : '$p/';
    final r = await _suFull('ls -lAL ${_q(dirArg)}');
    final out = r.stdout.toString();
    final err = r.stderr.toString().trim();
    if (out.trim().isEmpty && err.isNotEmpty) {
      throw _Err(404, err.split('\n').first);
    }
    final re = RegExp(
        r'^([\-dlcbps])[rwxsStT\-]{9}[\.\+]?\s+\d+\s+\S+\s+\S+\s+(\d+)\s+(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2})\s+(.+)$');
    final entries = <Map<String, dynamic>>[];
    for (final line in out.split('\n')) {
      final m = re.firstMatch(line.trimRight());
      if (m == null) continue;
      var name = m.group(5)!;
      final arrow = name.indexOf(' -> ');
      if (arrow > 0) name = name.substring(0, arrow);
      entries.add({
        'name': name,
        'dir': m.group(1) == 'd',
        'size': int.tryParse(m.group(2)!) ?? 0,
        'mtime': '${m.group(3)} ${m.group(4)}',
      });
      if (entries.length >= 5000) break;
    }
    await _json(req.response, {'path': p, 'entries': entries});
  }

  Future<void> _fsDownload(HttpRequest req) async {
    final p = _safePath(req.uri.queryParameters['path']);
    final st = (await _su('stat -c "%s %F" ${_q(p)}')).trim();
    final sp = st.indexOf(' ');
    final size = sp > 0 ? int.tryParse(st.substring(0, sp)) : null;
    if (size == null) throw _Err(404, 'File tidak ditemukan');
    if (st.contains('directory')) throw _Err(400, 'Itu folder, bukan file');
    Process? proc;
    try {
      proc = await Process.start('su', ['-c', 'cat ${_q(p)}']);
      proc.stderr.drain();
      final res = req.response;
      res.statusCode = 200;
      res.headers.contentType = ContentType.binary;
      res.contentLength = size;
      await res.addStream(proc.stdout);
      await res.close();
    } catch (_) {
      proc?.kill();
      rethrow;
    }
  }

  Future<void> _fsUpload(HttpRequest req) async {
    final dir = _safePath(req.uri.queryParameters['dir']);
    final name = _safeName(req.uri.queryParameters['name']);
    final dest = dir == '/' ? '/$name' : '$dir/$name';
    final tmp = '$dest.part';
    final proc = await Process.start('su', ['-c', 'cat > ${_q(tmp)}']);
    proc.stdout.drain();
    proc.stderr.drain();
    try {
      await proc.stdin.addStream(req);
      await proc.stdin.close();
    } catch (_) {
      proc.kill();
      await _suFull('rm -f ${_q(tmp)}');
      rethrow;
    }
    final code = await proc.exitCode;
    if (code != 0) {
      await _suFull('rm -f ${_q(tmp)}');
      throw _Err(500, 'Gagal menulis file di STB (kode $code)');
    }
    await _suFull(
        'mv -f ${_q(tmp)} ${_q(dest)}; chmod 666 ${_q(dest)}; am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d ${_q('file://$dest')} >/dev/null 2>&1');
    await _json(req.response, {'ok': true, 'path': dest});
  }

  Future<void> _fsMkdir(HttpRequest req) async {
    final b = await _body(req);
    final p = _safePath(b['path']?.toString());
    await _suFull('mkdir -p ${_q(p)}; chmod 777 ${_q(p)}');
    await _json(req.response, {'ok': true});
  }

  Future<void> _fsDelete(HttpRequest req) async {
    final b = await _body(req);
    final p = _safePath(b['path']?.toString());
    final depth = p.split('/').where((s) => s.isNotEmpty).length;
    if (depth < 2 || p == '/storage/emulated/0') {
      throw _Err(403, 'Folder induk tidak boleh dihapus');
    }
    await _suFull('rm -rf ${_q(p)}');
    await _json(req.response, {'ok': true});
  }

  Future<void> _fsRename(HttpRequest req) async {
    final b = await _body(req);
    final p = _safePath(b['path']?.toString());
    final newName = _safeName(b['newName']?.toString());
    final idx = p.lastIndexOf('/');
    final parent = idx <= 0 ? '' : p.substring(0, idx);
    final dest = '$parent/$newName';
    await _suFull('mv ${_q(p)} ${_q(dest)}');
    await _json(req.response, {'ok': true, 'path': dest});
  }
}
