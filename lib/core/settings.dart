import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:path_provider/path_provider.dart';
import 'config.dart';

class HdSettings {
  String deviceId;
  String deviceName;
  String pairingCode; // human code, e.g. HD-7K2P-9QX4
  bool autoSync;
  bool autoStart;
  String? receiveDir; // null = default (Documents/HotspotDrop/Received)

  HdSettings({
    required this.deviceId,
    required this.deviceName,
    required this.pairingCode,
    this.autoSync = true,
    this.autoStart = true,
    this.receiveDir,
  });

  List<int> get hmacKey => HdConfig.keyFromPairingCode(pairingCode);

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'pairingCode': pairingCode,
        'autoSync': autoSync,
        'autoStart': autoStart,
        'receiveDir': receiveDir,
      };

  static String _randomCode() {
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    String part(int n) => List.generate(n, (_) => chars[r.nextInt(chars.length)]).join();
    return 'HD-${part(4)}-${part(4)}';
  }

  static String _randomId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/hotspotdrop_settings.json');
  }

  static Future<HdSettings> load() async {
    final f = await _file();
    if (await f.exists()) {
      try {
        final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        return HdSettings(
          deviceId: j['deviceId'] as String,
          deviceName: j['deviceName'] as String,
          pairingCode: j['pairingCode'] as String,
          autoSync: (j['autoSync'] as bool?) ?? true,
          autoStart: (j['autoStart'] as bool?) ?? true,
          receiveDir: j['receiveDir'] as String?,
        );
      } catch (_) {
        // fall through to fresh settings
      }
    }
    final s = HdSettings(
      deviceId: _randomId(),
      deviceName: Platform.isAndroid
          ? 'Android Phone'
          : Platform.isWindows
              ? 'Windows PC'
              : 'HotspotDrop Device',
      pairingCode: _randomCode(),
    );
    await s.save();
    return s;
  }

  Future<void> save() async {
    final f = await _file();
    await f.writeAsString(jsonEncode(toJson()), flush: true);
  }

  Future<void> regeneratePairingCode() async {
    pairingCode = _randomCode();
    await save();
  }
}
