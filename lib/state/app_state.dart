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

class AppState extends ChangeNotifier {
  HdSettings? settings;
  final HdDb db = HdDb();
  Discovery? discovery;
  TransferServer? server;
  TransferClient? client;

  List<Peer> peers = [];
  List<Map<String, dynamic>> outbox = [];
  List<Map<String, dynamic>> inbox = [];
  List<Map<String, dynamic>> activity = [];
  bool ready = false;
  bool flushing = false;
  String statusLine = 'Starting…';
  String? receiveProgress; // "file.mp4 — 42%"
  String? sendProgress;

  StreamSubscription? _peerSub;
  StreamSubscription? _recvSub;
  Timer? _flushTimer;

  Peer? get peer => discovery?.bestPeer;
  bool get peerOnline => peer != null;

  Future<void> init() async {
    settings = await HdSettings.load();
    discovery = Discovery(settings!);
    server = TransferServer(settings!, db);
    client = TransferClient(settings!);
    server!.onFileProgress = (name, got, total) {
      if (total > 0) {
        receiveProgress = '$name — ${(got * 100 ~/ total)}%';
        notifyListeners();
      }
    };
    // Announce-back wiring: when we see a peer's beacon, we announce
    // ourselves to it over HTTP (throttled), and when a peer announces to
    // us, we register it - so discovery works even if one side's inbound
    // UDP is firewalled.
    final lastAnnounce = <String, DateTime>{};
    discovery!.onPeerSeen = (peer) {
      final now = DateTime.now();
      final last = lastAnnounce[peer.id];
      if (last == null || now.difference(last) > const Duration(seconds: 20)) {
        lastAnnounce[peer.id] = now;
        client!.announceTo(peer);
      }
    };
    server!.onAnnounce = (info, remoteAddress) {
      discovery!.registerExternalPeer(
        id: info['id'] as String,
        name: (info['name'] as String?) ?? 'Unknown device',
        platform: (info['platform'] as String?) ?? '',
        address: remoteAddress,
        httpPort: (info['httpPort'] as int?) ?? HdConfig.httpPort,
      );
    };
    await HdPlatform.acquireMulticastLock();
    try {
      await server!.start();
    } catch (e) {
      statusLine = 'Transfer server failed to start: $e';
    }
    try {
      await discovery!.start();
    } catch (e) {
      statusLine = 'Discovery failed to start: $e';
    }
    _peerSub = discovery!.peersStream.listen((list) {
      peers = list;
      _updateStatus();
      notifyListeners();
      if (settings!.autoSync) flushQueue();
    });
    _recvSub = server!.events.listen((_) async {
      receiveProgress = null;
      await refreshLists();
    });
    _flushTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (settings?.autoSync ?? false) flushQueue();
    });
    await db.log('HotspotDrop started on ${settings!.deviceName}');
    await refreshLists();
    ready = true;
    _updateStatus();
    notifyListeners();
    await handleSharedContent();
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

  /// FIFO flusher: sends queued items in order while a paired peer is online.
  Future<void> flushQueue() async {
    if (flushing || !ready) return;
    final p = peer;
    if (p == null) return;
    flushing = true;
    try {
      if (!await client!.ping(p)) {
        statusLine = '${p.name} found, but pairing code does not match — check Pairing on both devices.';
        notifyListeners();
        return;
      }
      _updateStatus();
      final items = await db.queued();
      for (final item in items) {
        final id = item['id'] as int;
        await db.setOutboxStatus(id, 'sending', bumpAttempt: true);
        try {
          switch (item['kind']) {
            case 'link':
              await client!.sendLink(p, item['payload'] as String);
              break;
            case 'text':
              await client!.sendText(p, item['payload'] as String);
              break;
            case 'file':
              final f = File(item['file_path'] as String);
              if (!await f.exists()) throw Exception('file no longer exists');
              await client!.sendFile(p, f, item['file_name'] as String, onProgress: (sent, total) {
                if (total > 0) {
                  sendProgress = '${item['file_name']} — ${(sent * 100 ~/ total)}%';
                  notifyListeners();
                }
              });
              sendProgress = null;
              break;
          }
          await db.setOutboxStatus(id, 'sent');
          await db.log('Sent ${item['kind']} to ${p.name}');
        } catch (e) {
          await db.setOutboxStatus(id, 'failed', error: e.toString());
          await db.log('Failed ${item['kind']}: $e');
          break; // keep FIFO order; retry on next pass
        }
      }
    } finally {
      flushing = false;
      await refreshLists();
    }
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

  Future<void> setAutoSync(bool v) async {
    settings!.autoSync = v;
    await settings!.save();
    notifyListeners();
    if (v) flushQueue();
  }

  @override
  void dispose() {
    _peerSub?.cancel();
    _recvSub?.cancel();
    _flushTimer?.cancel();
    discovery?.stop();
    server?.stop();
    HdPlatform.releaseMulticastLock();
    super.dispose();
  }
}
