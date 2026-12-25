import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'server.dart';

void main() => runApp(const FileHostApp());

class FileHostApp extends StatelessWidget {
  const FileHostApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'استضافة الملفات',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff16a879), brightness: Brightness.dark),
          scaffoldBackgroundColor: const Color(0xff0b1220),
          cardTheme: CardThemeData(color: const Color(0xff151f32), elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
        ),
        home: const HostHome(),
      );
}

class HostHome extends StatefulWidget {
  const HostHome({super.key});
  @override
  State<HostHome> createState() => _HostHomeState();
}

class _HostHomeState extends State<HostHome> {
  final FileHostServer _server = FileHostServer();
  List<HostedFile> _files = [];
  String? _ip;
  bool _busy = false;
  String? _error;
  bool get _running => _server.isRunning;

  @override
  void dispose() {
    _server.stop();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() { _busy = true; _error = null; });
    try {
      await _server.start();
      _ip = await localIPv4();
      await _refresh();
    } catch (e) {
      _error = 'تعذر تشغيل الخادم: $e';
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _stop() async {
    setState(() => _busy = true);
    await _server.stop();
    if (mounted) setState(() { _busy = false; _ip = null; });
  }

  Future<void> _refresh() async {
    if (!_running) {
      final docs = await _localFilesFallback();
      if (mounted) setState(() => _files = docs);
      return;
    }
    try {
      final list = await _server.files();
      if (mounted) setState(() { _files = list; _error = null; });
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر قراءة الملفات');
    }
  }

  Future<List<HostedFile>> _localFilesFallback() async {
    // FileHostServer initializes its storage directory on first start.
    return _files;
  }

  Future<void> _pickAndUpload() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    final bytes = picked.bytes;
    if (bytes == null) { _toast('تعذرت قراءة الملف'); return; }
    if (bytes.isEmpty || bytes.length > 16 * 1024 * 1024) { _toast('حجم الملف يجب ألا يتجاوز 16 ميجابايت وألا يكون فارغًا'); return; }
    setState(() => _busy = true);
    try {
      if (!_running) await _server.start();
      // Upload through the same HTTP endpoint used by other devices.
      final ip = InternetAddress.loopbackIPv4.address;
      final client = HttpClient();
      final uri = Uri.parse('http://$ip:${_server.port}/api/upload').replace(queryParameters: {'name': picked.name});
      final req = await client.postUrl(uri);
      req.add(bytes);
      final response = await req.close();
      final body = await response.transform(const SystemEncoding().decoder).join();
      client.close();
      if (response.statusCode < 200 || response.statusCode >= 300) throw Exception(body);
      _ip ??= await localIPv4();
      await _refresh();
      _toast('تم رفع ${picked.name} بنجاح');
    } catch (e) {
      _toast('فشل رفع الملف: $e');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _delete(String name) async {
    final confirm = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('حذف الملف'), content: Text('هل تريد حذف "$name"؟'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حذف'))],
    ));
    if (confirm != true) return;
    try { await _server.deleteLocal(name); await _refresh(); }
    catch (_) { _toast('تعذر حذف الملف'); }
  }

  void _share(String name) {
    if (!_running || _ip == null) { _toast('شغّل الخادم واتصل بشبكة Wi-Fi أولاً'); return; }
    Share.share('رابط تنزيل الملف $name\nhttp://$_ip:${_server.port}/files/${Uri.encodeComponent(name)}');
  }

  void _shareHome() {
    if (_ip == null) { _toast('عنوان الشبكة غير متاح'); return; }
    Share.share('افتح صفحة استضافة الملفات من جهاز متصل بنفس الشبكة:\nhttp://$_ip:${_server.port}');
  }

  void _toast(String message) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message))); }

  String _size(int bytes) => bytes < 1024 * 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KB' : '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';

  @override
  Widget build(BuildContext context) {
    final running = _running;
    return Directionality(textDirection: TextDirection.rtl, child: Scaffold(
      appBar: AppBar(title: const Text('استضافة الملفات', style: TextStyle(fontWeight: FontWeight.bold)), centerTitle: true),
      body: SafeArea(child: RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.all(18), children: [
        Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xff123c39), Color(0xff17283b)]), borderRadius: BorderRadius.circular(22)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.cloud_upload_rounded, size: 42, color: Color(0xff65e6b4)), const SizedBox(height: 12),
          const Text('ملفاتك في مكان واحد', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6), const Text('حوّل هاتفك إلى خادم ملفات لأجهزة الشبكة المحلية.', style: TextStyle(color: Colors.white70)),
          const SizedBox(height: 18), Row(children: [Icon(Icons.circle, size: 10, color: running ? Colors.greenAccent : Colors.grey), const SizedBox(width: 8), Text(running ? 'الخادم يعمل' : 'الخادم متوقف', style: const TextStyle(fontWeight: FontWeight.w600))]),
          if (running && _ip != null) ...[
            const SizedBox(height: 12), SelectableText('http://$_ip:${_server.port}', style: const TextStyle(color: Color(0xff8edfc2), fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8), OutlinedButton.icon(onPressed: _shareHome, icon: const Icon(Icons.share), label: const Text('مشاركة رابط الصفحة')),
          ],
          if (running && _ip == null) const Padding(padding: EdgeInsets.only(top: 10), child: Text('لم يتم العثور على عنوان الشبكة. تأكد من اتصال الهاتف بشبكة Wi-Fi.', style: TextStyle(color: Colors.orangeAccent))),
          const SizedBox(height: 14), SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _busy ? null : (running ? _stop : _start), icon: Icon(running ? Icons.stop : Icons.play_arrow), label: Text(_busy ? 'يرجى الانتظار...' : (running ? 'إيقاف الخادم' : 'تشغيل الخادم')))),
        ])),
        const SizedBox(height: 16),
        Row(children: [Expanded(child: FilledButton.icon(onPressed: _busy ? null : _pickAndUpload, icon: const Icon(Icons.add), label: const Text('رفع ملف'))), const SizedBox(width: 10), IconButton.filledTonal(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: 'تحديث')]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
        const SizedBox(height: 16), Row(children: [const Expanded(child: Text('الملفات المستضافة', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold))), Text('${_files.length} ملف', style: const TextStyle(color: Colors.white60))]),
        const SizedBox(height: 8),
        if (_files.isEmpty) Card(child: Padding(padding: const EdgeInsets.all(26), child: Column(children: [Icon(Icons.folder_open, size: 42, color: Colors.white.withValues(alpha: .45)), const SizedBox(height: 10), const Text('لا توجد ملفات بعد'), const SizedBox(height: 4), const Text('ارفع ملفًا ليظهر هنا', style: TextStyle(color: Colors.white54))])))
        else ..._files.map((file) => Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.insert_drive_file_outlined)), title: Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis), subtitle: Text(_size(file.size)), trailing: PopupMenuButton<String>(onSelected: (v) { if (v == 'share') _share(file.name); if (v == 'delete') _delete(file.name); }, itemBuilder: (_) => const [PopupMenuItem(value: 'share', child: Text('مشاركة رابط التنزيل')), PopupMenuItem(value: 'delete', child: Text('حذف'))])))),
        const SizedBox(height: 18), const Text('مهم: يجب أن يكون الهاتف والأجهزة الأخرى على شبكة Wi-Fi نفسها. أبقِ التطبيق مفتوحًا أثناء الاستضافة.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54, fontSize: 12)),
      ]))),
    ));
  }
}
