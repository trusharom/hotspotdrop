import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'config.dart';
import 'db.dart';
import 'settings.dart';

class ReceivedEvent {
  final String kind;
  final String label;
  ReceivedEvent(this.kind, this.label);
}

/// Embedded HTTP transfer server. Endpoints (all HMAC-signed except /ping id):
///  GET  /ping            -> identity + protocol check
///  POST /link            -> JSON {url, title, from}
///  POST /text            -> JSON {text, from}
///  POST /file?name=&size= -> raw streamed body saved to Received folder
class TransferServer {
  final HdSettings settings;
  final HdDb db;
  HttpServer? _server;
  final _events = StreamController<ReceivedEvent>.broadcast();
  Stream<ReceivedEvent> get events => _events.stream;
  void Function(String fileName, int received, int total)? onFileProgress;
  void Function(Map<String, dynamic> info, String remoteAddress)? onAnnounce;

  TransferServer(this.settings, this.db);

  bool get running => _server != null;

  Future<Directory> receivedDir() async {
    final custom = settings.receiveDir;
    if (custom != null && custom.trim().isNotEmpty) {
      final dir = Directory(custom.trim());
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/HotspotDrop/Received');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> start() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, HdConfig.httpPort, shared: true);
    _server!.listen(_handle, onError: (_) {});
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  bool _authed(HttpRequest req, String path, [String extra = '']) {
    final sig = req.headers.value('x-hd-sig') ?? '';
    final ts = req.headers.value('x-hd-ts') ?? '';
    return HdConfig.verify(settings.hmacKey, sig, ts, path, extra);
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/ping') {
        // Ping is signed too, so strangers on the LAN learn nothing.
        if (!_authed(req, '/ping')) return _deny(req);
        return _json(req, {
          'ok': true,
          'app': HdConfig.appId,
          'v': HdConfig.protocolVersion,
          'id': settings.deviceId,
          'name': settings.deviceName,
        });
      }
      if (req.method == 'POST' && path == '/announce') {
        if (!_authed(req, '/announce')) return _deny(req);
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final remote = req.connectionInfo?.remoteAddress.address ?? '';
        if ((body['id'] as String?)?.isNotEmpty == true && remote.isNotEmpty) {
          onAnnounce?.call(body, remote);
        }
        return _json(req, {'ok': true});
      }
      if (req.method == 'POST' && path == '/link') {
        if (!_authed(req, '/link')) return _deny(req);
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final url = (body['url'] as String? ?? '').trim();
        if (url.isEmpty) return _bad(req, 'empty url');
        await db.addInbox(kind: 'link', payload: url, fromName: body['from'] as String?);
        await db.log('Received link from ${body['from'] ?? 'peer'}');
        _events.add(ReceivedEvent('link', url));
        return _json(req, {'ok': true});
      }
      if (req.method == 'POST' && path == '/text') {
        if (!_authed(req, '/text')) return _deny(req);
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
        final text = (body['text'] as String? ?? '').trim();
        if (text.isEmpty) return _bad(req, 'empty text');
        await db.addInbox(kind: 'text', payload: text, fromName: body['from'] as String?);
        await db.log('Received text from ${body['from'] ?? 'peer'}');
        _events.add(ReceivedEvent('text', text.length > 60 ? '${text.substring(0, 60)}…' : text));
        return _json(req, {'ok': true});
      }
      if (req.method == 'POST' && path == '/file') {
        final name = req.uri.queryParameters['name'] ?? 'file.bin';
        final size = int.tryParse(req.uri.queryParameters['size'] ?? '') ?? req.contentLength;
        if (!_authed(req, '/file', '$name:$size')) return _deny(req);
        final safeName = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
        final dir = await receivedDir();
        var out = File('${dir.path}/$safeName');
        // Avoid clobbering an existing file with the same name.
        var n = 1;
        final base = safeName.contains('.') ? safeName.substring(0, safeName.lastIndexOf('.')) : safeName;
        final ext = safeName.contains('.') ? safeName.substring(safeName.lastIndexOf('.')) : '';
        while (await out.exists()) {
          out = File('${dir.path}/$base ($n)$ext');
          n++;
        }
        final sink = out.openWrite();
        var received = 0;
        await for (final chunk in req) {
          sink.add(chunk);
          received += chunk.length;
          onFileProgress?.call(out.uri.pathSegments.last, received, size);
        }
        await sink.close();
        await db.addInbox(
          kind: 'file',
          filePath: out.path,
          fileName: out.uri.pathSegments.last,
          fileSize: received,
          fromName: req.headers.value('x-hd-from'),
        );
        await db.log('Received file ${out.uri.pathSegments.last}');
        _events.add(ReceivedEvent('file', out.uri.pathSegments.last));
        return _json(req, {'ok': true, 'saved': out.path});
      }
      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (e) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _json(HttpRequest req, Map<String, dynamic> body) async {
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    await req.response.close();
  }

  Future<void> _deny(HttpRequest req) async {
    req.response.statusCode = HttpStatus.unauthorized;
    req.response.write('bad signature');
    await req.response.close();
  }

  Future<void> _bad(HttpRequest req, String why) async {
    req.response.statusCode = HttpStatus.badRequest;
    req.response.write(why);
    await req.response.close();
  }
}
