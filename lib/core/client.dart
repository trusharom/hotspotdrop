import 'dart:convert';
import 'dart:io';
import 'config.dart';
import 'discovery.dart';
import 'settings.dart';

/// Sends links, text and streamed files to a discovered peer, HMAC-signed.
class TransferClient {
  final HdSettings settings;
  TransferClient(this.settings);

  Map<String, String> _headers(String path, [String extra = '']) {
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    return {
      'x-hd-ts': ts,
      'x-hd-sig': HdConfig.signatureFor(settings.hmacKey, ts, path, extra),
      'x-hd-from': settings.deviceName,
    };
  }

  Future<bool> ping(Peer peer) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(Uri.parse('http://${peer.address}:${peer.httpPort}/ping'));
      _headers('/ping').forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 3));
      if (res.statusCode != 200) return false;
      final body = jsonDecode(await utf8.decoder.bind(res).join()) as Map<String, dynamic>;
      return body['ok'] == true && body['app'] == HdConfig.appId;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Tells a peer we just discovered (over UDP) that we exist, over HTTP.
  /// This makes discovery work both ways even when one side's inbound UDP
  /// is blocked (common with Windows Firewall): the peer registers us from
  /// this signed request instead of from our beacons.
  Future<void> announceTo(Peer peer) async {
    try {
      await _sendJson(peer, '/announce', {
        'id': settings.deviceId,
        'name': settings.deviceName,
        'platform': Platform.operatingSystem,
        'httpPort': HdConfig.httpPort,
      });
    } catch (_) {}
  }

  Future<void> sendLink(Peer peer, String url) => _sendJson(peer, '/link', {'url': url, 'from': settings.deviceName});
  Future<void> sendText(Peer peer, String text) => _sendJson(peer, '/text', {'text': text, 'from': settings.deviceName});

  Future<void> _sendJson(Peer peer, String path, Map<String, dynamic> body) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client.postUrl(Uri.parse('http://${peer.address}:${peer.httpPort}$path'));
      _headers(path).forEach(req.headers.set);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close().timeout(const Duration(seconds: 10));
      await res.drain<void>();
      if (res.statusCode != 200) {
        throw HttpException('peer returned ${res.statusCode} (check pairing code matches)');
      }
    } finally {
      client.close(force: true);
    }
  }

  /// Streams a file in chunks — memory stays flat even for large files.
  Future<void> sendFile(Peer peer, File file, String name, {void Function(int sent, int total)? onProgress}) async {
    final size = await file.length();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('http://${peer.address}:${peer.httpPort}/file').replace(queryParameters: {
        'name': name,
        'size': size.toString(),
      });
      final req = await client.postUrl(uri);
      _headers('/file', '$name:$size').forEach(req.headers.set);
      req.headers.contentType = ContentType.binary;
      req.contentLength = size;
      var sent = 0;
      await for (final chunk in file.openRead()) {
        req.add(chunk);
        sent += chunk.length;
        onProgress?.call(sent, size);
      }
      final res = await req.close().timeout(const Duration(minutes: 30));
      await res.drain<void>();
      if (res.statusCode != 200) {
        throw HttpException('peer returned ${res.statusCode} (check pairing code matches)');
      }
    } finally {
      client.close(force: true);
    }
  }
}
