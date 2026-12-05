import 'dart:convert';
import 'package:crypto/crypto.dart';

/// HotspotDrop protocol constants — shared by Android and Windows builds.
class HdConfig {
  static const String appId = 'hotspotdrop';
  static const int protocolVersion = 1;
  static const int discoveryPort = 45454; // UDP broadcast
  static const int httpPort = 45455; // TCP transfer server
  static const String beaconMagic = 'HOTSPOTDROP/1';

  /// The HMAC key is derived from the human pairing code, so both devices
  /// only ever exchange a short code — never the raw key.
  static List<int> keyFromPairingCode(String code) {
    final normalized = code.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return sha256.convert(utf8.encode('hotspotdrop-v1::$normalized')).bytes;
  }

  static String sign(List<int> key, String payload) {
    final h = Hmac(sha256, key);
    return base64Url.encode(h.convert(utf8.encode(payload)).bytes);
  }

  /// Signature payload for a request. [extra] binds file name/size for uploads.
  static String signatureFor(List<int> key, String ts, String path, [String extra = '']) {
    return sign(key, '$ts::$path::$extra');
  }

  static bool verify(List<int> key, String sig, String ts, String path, [String extra = '']) {
    // 5-minute clock window
    final t = int.tryParse(ts);
    if (t == null) return false;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if ((now - t).abs() > 300) return false;
    final expected = signatureFor(key, ts, path, extra);
    if (expected.length != sig.length) return false;
    var diff = 0;
    for (var i = 0; i < expected.length; i++) {
      diff |= expected.codeUnitAt(i) ^ sig.codeUnitAt(i);
    }
    return diff == 0;
  }
}
