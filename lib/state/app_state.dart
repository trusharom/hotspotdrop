import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../core/client.dart';
import '../core/config.dart';
import '../core/db.dart';
import '../core/discovery.dart';
import '../core/platform.dart';
import '../core/server.dart';
import '../core/settings.dart';
import '../core/sync_engine.dart';

class AppState extends ChangeNotifier {
  final SyncEngine engine = SyncEngine(HdDb());

  HdSettings? get settings => engine.settings;
  HdDb get db => engine.db;
  Discovery? get discovery => engine.discovery;
  TransferServer? get server => engine.server;
  TransferClient? get client => engine.client;

  List<Peer> peers = [];
  List<Map<String, dynamic>> outbox = [];
  List<Map<String, dynamic>> inbox = [];
  List<Map<String, dynamic>> activity = [];
  bool ready = false;
  bool get flushing => engine.flushing;
  String statusLine = 'Starting\u2026';
  String? receiveProgress;
  String? sendProgress;

  Peer? get peer => engine.peer;
  bool get peerOnline => peer != null;

  Future<void> init() async {
    engine.onPeersChanged = () {
      peers = engine.discovery?.peers.values.toList() ?? [];
      _updateStatus();
      notifyListeners();
    };
    engine.onReceived = () => refreshLists();
    engine.onSendProgress = (p) {
      sendProgress = p;
      notifyListeners();
    };
    engine.onReceiveProgress = (p) {
      receiveProgress = p;
      notifyListeners();
    };
    engine.onStatusHint = (s) {
      statusLine = s;
      notifyListeners();
    };
    await HdPlatform.acquireMulticastLock();
    await engine.start();
    if (engine.lastError != null) statusLine = engine.lastError!;
    peers = engine.discovery?.peers.values.toList() ?? [];
    await refreshLists();
    ready = true;
    _updateStatus();
    notifyListeners();
    if (settings?.autoStart ?? false) {
      HdPlatform.applyAutoStart(true);
    }
  }

  void _updateStatus() {
    final p = peer;
    statusLine = p != null
        ? 'Connected to ${p.name} (${p.address})'
        : 'Waiting for your other device on this Wi-Fi / hotspot…';
  }

  Future<void> refreshLists() async {
    outbox = await db.outboxAll();
    inbox = await db.inboxAll();
    activity = await db.activityAll();
    notifyListeners();
  }

  // ---- Sending ----
  Future<void> queueLink(String url) async {
    await db.enqueue(kind: 'link', payload: url.trim());
    await db.log('Queued link');
    await refreshLists();
    if (settings!.autoSync) flushQueue();
  }

  Future<void> queueText(String text) async {
    await db.enqueue(kind: 'text', payload: text.trim());
    await db.log('Queued text');
    await refreshLists();
    if (settings!.autoSync) flushQueue();
  }

  Future<void> queueFile(File file) async {
    final name = file.uri.pathSegments.last;
    await db.enqueue(kind: 'file', filePath: file.path, fileName: name, fileSize: await file.length());
    await db.log('Queued file $name');
    await refreshLists();
    if (settings!.autoSync) flushQueue();
  }

  Future<void> flushQueue() async {
    await engine.flushQueue();
    await refreshLists();
  }

  Future<void> retryItem(int id) async {
    await db.setOutboxStatus(id, 'queued');
    await refreshLists();
    flushQueue();
  }

  Future<void> removeOutboxItem(int id) async {
    await db.deleteOutbox(id);
    await refreshLists();
  }

  Future<void> clearSent() async {
    await db.clearSent();
    await refreshLists();
  }

  Future<void> removeInboxItem(int id) async {
    await db.deleteInbox(id);
    await refreshLists();
  }

  // ---- Android share sheet ----
  Future<void> handleSharedContent() async {
    final shared = await HdPlatform.takeSharedContent();
    if (shared == null) return;
    if (shared['type'] == 'file') {
      await queueFile(File(shared['value']!));
    } else {
      final v = shared['value']!.trim();
      if (v.startsWith('http://') || v.startsWith('https://')) {
        await queueLink(v);
      } else {
        await queueText(v);
      }
    }
  }

  // ---- Settings ----
  Future<void> renameDevice(String name) async {
    if (name.trim().isEmpty) return;
    settings!.deviceName = name.trim();
    await settings!.save();
    notifyListeners();
  }

  Future<void> setPairingCode(String code) async {
    final c = code.trim().toUpperCase();
    if (c.length < 6) return;
    settings!.pairingCode = c;
    await settings!.save();
    await db.log('Pairing code updated');
    await refreshLists();
    if (settings!.autoSync) flushQueue();
  }

  Future<void> regeneratePairingCode() async {
    await settings!.regeneratePairingCode();
    await db.log('New pairing code generated');
    await refreshLists();
  }

  Future<void> setReceiveDir(String? path) async {
    settings!.receiveDir = (path != null && path.trim().isNotEmpty) ? path.trim() : null;
    await settings!.save();
    await db.log('Receive folder changed');
    notifyListeners();
  }

  Future<String> receiveDirPath() async {
    try {
      return (await engine.server!.receivedDir()).path;
    } catch (_) {
      return settings?.receiveDir ?? 'Default';
    }
  }

  Future<void> setAutoStart(bool v) async {
    settings!.autoStart = v;
    await settings!.save();
    notifyListeners();
    await HdPlatform.applyAutoStart(v);
  }

  Future<void> setAutoSync(bool v) async {
    settings!.autoSync = v;
    await settings!.save();
    notifyListeners();
    if (v) flushQueue();
  }

  @override
  void dispose() {
    engine.stop();
    HdPlatform.releaseMulticastLock();
    super.dispose();
  }
}
