import 'dart:io';
import 'package:flutter/services.dart';
import 'background.dart';

/// Android-only platform glue: Wi-Fi MulticastLock (needed for UDP broadcast
/// discovery on many phones) and the system Share Sheet intent receiver.
/// Both are implemented in MainActivity.kt; on Windows these are no-ops.
class HdPlatform {
  static const _wifi = MethodChannel('hotspotdrop/wifi');
  static const _share = MethodChannel('hotspotdrop/share');

  static Future<void> acquireMulticastLock() async {
    if (!Platform.isAndroid) return;
    try {
      await _wifi.invokeMethod('acquireMulticastLock');
    } catch (_) {}
  }

  static Future<void> releaseMulticastLock() async {
    if (!Platform.isAndroid) return;
    try {
      await _wifi.invokeMethod('releaseMulticastLock');
    } catch (_) {}
  }

  /// Applies the Auto-start preference:
  /// - Windows: HKCU Run registry entry launching the exe with --autostart
  ///   (it then starts hidden in the tray, sync engine live).
  /// - Android: starts/stops the foreground sync service, which is also
  ///   registered to auto-start on boot.
  static Future<void> applyAutoStart(bool enable) async {
    try {
      if (Platform.isWindows) {
        const key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
        if (enable) {
          final exe = Platform.resolvedExecutable;
          await Process.run('reg', ['add', key, '/v', 'HotspotDrop', '/t', 'REG_SZ', '/d', '"$exe" --autostart', '/f']);
        } else {
          await Process.run('reg', ['delete', key, '/v', 'HotspotDrop', '/f']);
        }
      } else if (Platform.isAndroid) {
        if (enable) {
          await startBackgroundService();
        } else {
          stopBackgroundService();
        }
      }
    } catch (_) {}
  }

  /// Returns shared content delivered via the Android share sheet:
  /// {type: 'text'|'file', value: String} or null.
  static Future<Map<String, String>?> takeSharedContent() async {
    if (!Platform.isAndroid) return null;
    try {
      final r = await _share.invokeMethod<Map<dynamic, dynamic>>('takeShared');
      if (r == null) return null;
      return {'type': r['type'].toString(), 'value': r['value'].toString()};
    } catch (_) {
      return null;
    }
  }
}
