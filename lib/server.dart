import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

class HostedFile {
  const HostedFile({required this.name, required this.size});
  final String name;
  final int size;
  Map<String, dynamic> toJson() => {'name': name, 'size': size};
}

class FileHostServer {
  HttpServer? _server;
  late Directory _directory;
  int get port => _server?.port ?? 8080;
  bool get isRunning => _server != null;

  Future<void> start() async {
    if (isRunning) return;
    final docs = await getApplicationDocumentsDirectory();
    _directory = Directory(p.join(docs.path, 'hosted_files'));
    await _directory.create(recursive: true);
    final router = Router();
    router.get('/', _home);
    router.get('/api/files', _listFiles);
    router.post('/api/upload', _upload);
    router.delete('/api/delete/<name>', _delete);
    router.get('/files/<name>', _download);
    final handler = const Pipeline()
        .addMiddleware(logRequests())
        .addMiddleware((inner) => (request) async {
              try {
                return await inner(request);
              } catch (_) {
                return Response.internalServerError(
                  body: jsonEncode({'error': 'حدث خطأ في الخادم'}),
                  headers: {'content-type': 'application/json; charset=utf-8'},
                );
              }
            })
        .addHandler(router.call);
    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, 8080,
        shared: true);
  }

  Future<void> deleteLocal(String name) async {
    if (!isRunning) {
      final docs = await getApplicationDocumentsDirectory();
      _directory = Directory(p.join(docs.path, 'hosted_files'));
    }
    final safe = _safeName(name);
    final file = File(p.join(_directory.path, safe));
    if (await file.exists()) await file.delete();
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }

  String _safeName(String input) {
    final name = p.basename(input).replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_').trim();
    if (name.isEmpty || name == '.' || name == '..') {
      throw const FormatException('اسم الملف غير صالح');
    }
    return name.length > 180 ? name.substring(name.length - 180) : name;
  }

  Future<List<HostedFile>> files() async {
    final result = <HostedFile>[];
    await for (final entity in _directory.list(followLinks: false)) {
      if (entity is File) {
        final stat = await entity.stat();
        result.add(HostedFile(name: p.basename(entity.path), size: stat.size));
      }
    }
    result.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }

  Response _json(Object value, {int status = 200}) => Response(
        status,
        body: jsonEncode(value),
        headers: {'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*'},
      );

  Future<Response> _listFiles(Request _) async => _json(
      {'files': (await files()).map((f) => f.toJson()).toList()});

  Future<Response> _upload(Request request) async {
    final rawName = request.url.queryParameters['name'];
    if (rawName == null || rawName.trim().isEmpty) {
      return _json({'error': 'اسم الملف مطلوب'}, status: 400);
    }
    final name = _safeName(rawName);
    final bytes = await request.read().fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    if (bytes.isEmpty) return _json({'error': 'الملف فارغ'}, status: 400);
    if (bytes.length > 16 * 1024 * 1024) {
      return _json({'error': 'الحد الأقصى لحجم الملف 16 ميجابايت'}, status: 413);
    }
    await File(p.join(_directory.path, name)).writeAsBytes(bytes, flush: true);
    return _json({'ok': true, 'name': name, 'size': bytes.length});
  }

  Future<Response> _delete(Request request, String rawName) async {
    final name = _safeName(Uri.decodeComponent(rawName));
    final file = File(p.join(_directory.path, name));
    if (!await file.exists()) return _json({'error': 'الملف غير موجود'}, status: 404);
    await file.delete();
    return _json({'ok': true});
  }

  Future<Response> _download(Request request, String rawName) async {
    final name = _safeName(Uri.decodeComponent(rawName));
    final file = File(p.join(_directory.path, name));
    if (!await file.exists()) return Response.notFound('الملف غير موجود');
    return Response.ok(file.openRead(), headers: {
      'content-type': 'application/octet-stream',
      'content-length': '${await file.length()}',
      'content-disposition': "attachment; filename*=UTF-8''${Uri.encodeComponent(name)}",
      'cache-control': 'no-store',
    });
  }

  Response _home(Request _) => Response.ok(_html,
      headers: {'content-type': 'text/html; charset=utf-8'});

  static const String _html = r'''<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>استضافة الملفات</title><style>
*{box-sizing:border-box}body{margin:0;background:#0b1220;color:#eef2ff;font-family:Arial,sans-serif;padding:24px}.wrap{max-width:760px;margin:auto}.panel{background:#151f32;border:1px solid #293750;border-radius:18px;padding:22px;margin:16px 0}h1{margin:0 0 8px;color:#65e6b4}p{color:#aebbd0}button,.upload{border:0;border-radius:10px;padding:11px 16px;background:#20b486;color:#061b16;font-weight:bold;cursor:pointer}input{max-width:100%;margin:12px 0}.item{display:flex;justify-content:space-between;align-items:center;gap:12px;padding:13px 0;border-bottom:1px solid #293750;overflow-wrap:anywhere}.item a{color:#75c9ff}.muted{color:#9baac0;font-size:13px}.danger{background:#d95d68;color:white}.empty{text-align:center;padding:22px;color:#9baac0}</style></head><body><main class="wrap"><section class="panel"><h1>استضافة الملفات</h1><p>ارفع ملفاتك ونزّلها من الأجهزة المتصلة بنفس الشبكة.</p><input id="f" type="file"><button onclick="upload()">رفع الملف</button><p id="msg" class="muted"></p></section><section class="panel"><h2>الملفات المتاحة</h2><div id="list">جارٍ التحميل...</div></section></main><script>
const esc=s=>String(s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));async function refresh(){try{let r=await fetch('/api/files');let d=await r.json();let el=document.getElementById('list');el.innerHTML=d.files.length?d.files.map(x=>`<div class="item"><span><a href="/files/${encodeURIComponent(x.name)}">${esc(x.name)}</a><div class="muted">${(x.size/1024).toFixed(1)} كيلوبايت</div></span><button class="danger" onclick="delFile('${encodeURIComponent(x.name)}')">حذف</button></div>`).join(''):'<div class="empty">لا توجد ملفات بعد</div>'}catch(e){document.getElementById('list').textContent='تعذر الاتصال بالخادم' }}async function upload(){let f=document.getElementById('f').files[0],m=document.getElementById('msg');if(!f){m.textContent='اختر ملفًا أولاً';return}if(f.size>16*1024*1024){m.textContent='الحد الأقصى 16 ميجابايت';return}m.textContent='جارٍ الرفع...';try{let r=await fetch('/api/upload?name='+encodeURIComponent(f.name),{method:'POST',body:f});let d=await r.json();m.textContent=r.ok?'تم رفع الملف بنجاح':(d.error||'فشل الرفع');if(r.ok){document.getElementById('f').value='';refresh()}}catch(e){m.textContent='تعذر الاتصال بالخادم'}}async function delFile(n){if(!confirm('هل تريد حذف الملف؟'))return;let r=await fetch('/api/delete/'+n,{method:'DELETE'});if(r.ok)refresh();else alert('تعذر حذف الملف')}refresh();</script></body></html>''';
}

Future<String?> localIPv4() async {
  try {
    final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (!address.isLoopback && !address.address.startsWith('169.254.')) return address.address;
      }
    }
  } catch (_) {}
  return null;
}
