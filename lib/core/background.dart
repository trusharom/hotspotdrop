import 'dart:ui';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'db.dart';
import 'sync_engine.dart';

/// Android foreground service entrypoint: runs the same SyncEngine as the
/// UI, so the phone stays discoverable and auto-syncs even with the app
/// closed. Configured to auto-start on boot (after the app's first run).
@pragma('vm:entry-point')
Future<void> hotspotDropOnStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  final engine = SyncEngine(HdDb());
  await engine.start();
  service.on('stopService').listen((_) async {
    await engine.stop();
    await service.stopSelf();
  });
}

@pragma('vm:entry-point')
Future<bool> hotspotDropOnIosBackground(ServiceInstance service) async => true;

Future<void> initBackgroundService() async {
  final service = FlutterBackgroundService();
  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: hotspotDropOnStart,
      autoStart: true,
      isForegroundMode: true,
      autoStartOnBoot: true,
      foregroundServiceNotificationId: 888,
      initialNotificationTitle: 'HotspotDrop is on',
      initialNotificationContent: 'Ready to sync with your other device',
      foregroundServiceTypes: const [AndroidForegroundType.dataSync],
    ),
    iosConfiguration: IosConfiguration(
      autoStart: false,
      onForeground: hotspotDropOnStart,
      onBackground: hotspotDropOnIosBackground,
    ),
  );
}

Future<void> startBackgroundService() async {
  await initBackgroundService();
  final service = FlutterBackgroundService();
  if (!await service.isRunning()) {
    await service.startService();
  }
}

void stopBackgroundService() {
  FlutterBackgroundService().invoke('stopService');
}
