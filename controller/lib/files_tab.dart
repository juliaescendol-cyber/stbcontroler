import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';

String _ext(String n) {
  final i = n.lastIndexOf('.');
  return i < 0 ? '' : n.substring(i + 1).toLowerCase();
}

bool _isImage(String n) =>
    const ['jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp'].contains(_ext(n));
bool _isVideo(String n) =>
    const ['mp4', 'mkv', 'mov', 'avi', 'webm', '3gp'].contains(_ext(n));
bool _isApk(String n) => _ext(n) == 'apk';

String _join(String a, String b) => a == '/' ? '/$b' : '$a/$b';

class TransferProgress extends ChangeNotifier {
  String label = '';
  int index = 0;
  int count = 0;
  double value = 0;
  bool cancelled = false;

  void set(String l, int i, int c) {
    label = l;
    index = i;
    count = c;
    value = 0;
    notifyListeners();
  }

  void setValue(double v) {
    final nv = v.clamp(0.0, 1.0).toDouble();
    if ((nv - value).abs() < 0.01 && nv < 1) return;
    value = nv;
    notifyListeners();
  }

  void cancel() {
    cancelled = true;
    notifyListeners();
  }
}

class ProgressDialog extends StatelessWidget {
  final String title;
  final TransferProgress tp;
  const ProgressDialog({super.key, required this.title, required this.tp});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: AnimatedBuilder(
        animation: tp,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${tp.index}/${tp.count}  ${tp.label}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: tp.value),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: tp.cancel,
            child: const Text('Batal (setelah file ini)')),
      ],
    );
  }
}

class FilesTab extends StatefulWidget {
  final Api api;
  const FilesTab({super.key, required this.api});

  @override
  State<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends State<FilesTab> {
  String _path = '/sdcard';
  List<FileEntry> _items = [];
  bool _loading = false;
  String? _err;
  final Set<String> _sel = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String m, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(m), action: action));
  }

  Future<void> _load([String? p]) async {
    final target = p ?? _path;
    setState(() {
      _loading = true;
      _err = null;
    });
    try {
      final j = await widget.api.list(target);
      final entries = (j['entries'] as List)
          .map((e) => FileEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      entries.sort((a, b) {
        if (a.dir != b.dir) return a.dir ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      if (!mounted) return;
      setState(() {
        _path = j['path'].toString();
        _items = entries;
        _sel.clear();
      });
    } catch (e) {
      if (mounted) setState(() => _err = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _up() {
    if (_path == '/') return;
    final i = _path.lastIndexOf('/');
    _load(i <= 0 ? '/' : _path.substring(0, i));
  }

  IconData _iconFor(FileEntry e) {
    if (e.dir) return Icons.folder;
    if (_isImage(e.name)) return Icons.image;
    if (_isVideo(e.name)) return Icons.movie;
    if (_isApk(e.name)) return Icons.android;
    return Icons.insert_drive_file;
  }

  void _toggle(String name) {
    setState(() {
      if (_sel.contains(name)) {
        _sel.remove(name);
      } else {
        _sel.add(name);
      }
    });
  }

  void _tap(FileEntry e) {
    if (_sel.isNotEmpty) {
      _toggle(e.name);
      return;
    }
    if (e.dir) {
      _load(_join(_path, e.name));
      return;
    }
    if (_isImage(e.name)) {
      _openImage(e);
      return;
    }
    _sheet(e);
  }

  Future<void> _openImage(FileEntry e) async {
    final remote = _join(_path, e.name);
    final u = await widget.api.url('/fs/download', {'path': remote});
    if (!mounted) return;
    final action = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(e.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.download),
                onPressed: () => Navigator.pop(context, 'download'),
              ),
            ],
          ),
          body: InteractiveViewer(
            child: Center(
              child: Image.network(
                u.toString(),
                headers: widget.api.headers,
                loadingBuilder: (c, child, p) => p == null
                    ? child
                    : const Center(child: CircularProgressIndicator()),
                errorBuilder: (c, err, st) =>
                    const Text('Gagal memuat gambar'),
              ),
            ),
          ),
        ),
      ),
    );
    if (action == 'download') _download([e]);
  }

  void _sheet(FileEntry e) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(formatBytes(e.size)),
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: const Text('Unduh ke HP'),
              onTap: () {
                Navigator.pop(ctx);
                _download([e]);
              },
            ),
            if (_isApk(e.name))
              ListTile(
                leading: const Icon(Icons.system_update),
                title: const Text('Install di STB'),
                onTap: () {
                  Navigator.pop(ctx);
                  _install(e);
                },
              ),
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: const Text('Ganti nama'),
              onTap: () {
                Navigator.pop(ctx);
                _rename(e);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete),
              title: const Text('Hapus'),
              onTap: () {
                Navigator.pop(ctx);
                _delete([e]);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<String?> _ask(String title, {String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _rename(FileEntry e) async {
    final n = await _ask('Ganti nama', initial: e.name);
    if (n == null || n.isEmpty || n == e.name) return;
    try {
      await widget.api.rename(_join(_path, e.name), n);
      _load();
    } catch (err) {
      _snack(err.toString());
    }
  }

  Future<void> _mkdir() async {
    final n = await _ask('Nama folder baru');
    if (n == null || n.isEmpty) return;
    try {
      await widget.api.mkdir(_join(_path, n));
      _load();
    } catch (err) {
      _snack(err.toString());
    }
  }

  Future<void> _delete(List<FileEntry> list) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus dari STB?'),
        content: Text(list.length == 1
            ? list.first.name
            : '${list.length} item akan dihapus permanen.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      for (final e in list) {
        await widget.api.delete(_join(_path, e.name));
      }
    } catch (err) {
      _snack(err.toString());
    }
    _load();
  }

  Future<void> _install(FileEntry e) async {
    _snack('Menginstall di STB...');
    try {
      final out = await widget.api.install(_join(_path, e.name));
      _snack(out.isEmpty ? 'Selesai' : out);
    } catch (err) {
      _snack(err.toString());
    }
  }

  Future<void> _withProgress(
      String title, Future<void> Function(TransferProgress tp) job) async {
    final tp = TransferProgress();
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ProgressDialog(title: title, tp: tp),
    );
    try {
      await job(tp);
    } catch (e) {
      _snack(e.toString());
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  Future<void> _upload() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null) return;
    final files = res.files.where((f) => f.path != null).toList();
    if (files.isEmpty) return;
    await _withProgress('Mengunggah ke STB', (tp) async {
      for (var i = 0; i < files.length; i++) {
        if (tp.cancelled) break;
        final f = files[i];
        tp.set(f.name, i + 1, files.length);
        await widget.api.upload(File(f.path!), _path, f.name,
            (s, t) => tp.setValue(t == 0 ? 0 : s / t));
      }
    });
    _snack('Unggah selesai');
    _load();
  }

  Future<Directory> _downloadDir() async {
    Directory? base;
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {}
    base ??= await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/STB');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<void> _download(List<FileEntry> files) async {
    final dir = await _downloadDir();
    final saved = <File>[];
    var gallery = 0;
    await _withProgress('Mengunduh dari STB', (tp) async {
      for (var i = 0; i < files.length; i++) {
        if (tp.cancelled) break;
        final f = files[i];
        if (f.dir) continue;
        tp.set(f.name, i + 1, files.length);
        final dest = File('${dir.path}/${f.name}');
        await widget.api.download(_join(_path, f.name), dest,
            (g, t) => tp.setValue(t > 0 ? g / t : 0));
        if (_isImage(f.name) || _isVideo(f.name)) {
          try {
            if (_isVideo(f.name)) {
              await Gal.putVideo(dest.path);
            } else {
              await Gal.putImage(dest.path);
            }
            await dest.delete();
            gallery++;
            continue;
          } catch (_) {}
        }
        saved.add(dest);
      }
    });
    if (!mounted) return;
    final parts = <String>[];
    if (gallery > 0) parts.add('$gallery foto/video masuk Galeri');
    if (saved.isNotEmpty) {
      parts.add('${saved.length} file di folder aplikasi (Android/data/…/files/STB)');
    }
    if (parts.isEmpty) return;
    _snack(
      parts.join('. '),
      action: saved.isEmpty
          ? null
          : SnackBarAction(
              label: 'Bagikan/Simpan',
              onPressed: () => Share.shareXFiles(
                  saved.map((f) => XFile(f.path)).toList()),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Row(
            children: [
              IconButton(
                  onPressed: _path == '/' ? null : _up,
                  icon: const Icon(Icons.arrow_upward)),
              Expanded(
                child: Text(_path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              IconButton(
                  onPressed: () => _load(), icon: const Icon(Icons.refresh)),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [
              for (final s in const {
                'Internal': '/sdcard',
                'Download': '/sdcard/Download',
                'DCIM': '/sdcard/DCIM',
                'Movies': '/sdcard/Movies',
                'Pictures': '/sdcard/Pictures',
              }.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    label: Text(s.key),
                    onPressed: () => _load(s.value),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _upload,
                  icon: const Icon(Icons.upload),
                  label: const Text('Unggah ke sini'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _mkdir,
                  icon: const Icon(Icons.create_new_folder),
                  label: const Text('Folder baru'),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _err != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_err!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            OutlinedButton(
                                onPressed: () => _load(),
                                child: const Text('Coba lagi')),
                          ],
                        ),
                      ),
                    )
                  : _items.isEmpty
                      ? const Center(child: Text('Folder kosong'))
                      : ListView.builder(
                          itemCount: _items.length,
                          itemBuilder: (context, i) {
                            final e = _items[i];
                            final selected = _sel.contains(e.name);
                            return ListTile(
                              leading: Icon(_iconFor(e)),
                              title: Text(e.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(e.dir
                                  ? e.mtime
                                  : '${formatBytes(e.size)} · ${e.mtime}'),
                              trailing: _sel.isEmpty
                                  ? null
                                  : Icon(selected
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked),
                              selected: selected,
                              onTap: () => _tap(e),
                              onLongPress: () => _toggle(e.name),
                            );
                          },
                        ),
        ),
        if (_sel.isNotEmpty)
          Material(
            elevation: 8,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Text('${_sel.length} dipilih'),
                  FilledButton.icon(
                    onPressed: () => _download(
                        _items.where((e) => _sel.contains(e.name)).toList()),
                    icon: const Icon(Icons.download),
                    label: const Text('Unduh'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _delete(
                        _items.where((e) => _sel.contains(e.name)).toList()),
                    icon: const Icon(Icons.delete),
                    label: const Text('Hapus'),
                  ),
                  IconButton(
                    onPressed: () => setState(_sel.clear),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
