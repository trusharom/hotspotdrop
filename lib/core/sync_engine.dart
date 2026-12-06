import 'dart:async';
import 'dart:io';
import 'client.dart';
import 'config.dart';
import 'db.dart';
import 'discovery.dart';
import 'server.dart';
import 'settings.dart';

/// The sync brain: discovery + transfer server + client + FIFO outbox
/// flusher, with the two-way announce wiring. Used by the UI (AppState)
/// and by the Android background service, so both behave identically.
class SyncEngine {
  final HdDb db;
  HdSettings? settings;
  Discovery? discovery;
  TransferServer? server;
  TransferClient? client;

  bool running = false;
  Timer? _flushTimer;
  bool flushing = false;
  String? lastError;

  void Function()? onPeersChanged;
  void Function(String status)? onStatusHint;
  void Function()? onReceived;
  void Function(String? progress)? onSendProgress;
  void Function(String? progress)? onReceiveProgress;

  SyncEngine(this.db);

  Peer? get peer => discovery?.bestPeer;

  Future<void> start() async {
    if (running) return;
    settings = await HdSettings.load();
    discovery = Discovery(settings!);
    server = TransferServer(settings!, db);
    client = TransferClient(settings!);
    server!.onFileProgress = (name, got, total) {
      if (total > 0) onReceiveProgress?.call('$name - ${(got * 100 ~/ total)}%');
    };
    // Announce-back: when we see a peer's beacon we announce ourselves over
    // HTTP (throttled), and peers that announce to us get registered - so
    // discovery works even if one side's inbound UDP is firewalled.
    final lastAnnounce = <String, DateTime>{};
    discovery!.onPeerSeen = (p) {
      final now = DateTime.now();
      final last = lastAnnounce[p.id];
      if (last == null || now.difference(last) > const Duration(seconds: 20)) {
        lastAnnounce[p.id] = now;
        client!.announceTo(p);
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
    try {
      await server!.start();
    } catch (e) {
      lastError = 'Transfer server failed to start: $e';
    }
    try {
      await discovery!.start();
    } catch (e) {
      lastError = 'Discovery failed to start: $e';
    }
    discovery!.peersStream.listen((_) {
      onPeersChanged?.call();
      if (settings!.autoSync) flushQueue();
    });
    server!.events.listen((_) {
      onReceiveProgress?.call(null);
      onReceived?.call();
    });
    _flushTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (settings?.autoSync ?? false) flushQueue();
    });
    await db.log('HotspotDrop engine started on ${settings!.deviceName}');
    running = true;
    flushQueue();
  }

  Future<void> stop() async {
    _flushTimer?.cancel();
    await discovery?.stop();
    await server?.stop();
    running = false;
  }

  /// FIFO flusher: sends queued items in order while a paired peer is online.
  Future<void> flushQueue() async {
    if (flushing || !running) return;
    final p = peer;
    if (p == null) return;
    flushing = true;
    try {
      if (!await client!.ping(p)) {
        onStatusHint?.call('${p.name} found, but pairing code does not match - check Pairing on both devices.');
        return;
      }
      final items = await db.queued();
      for (final item in items) {
        final id = item['id'] as int;
        // Re-read right before sending: another engine instance (UI +
        // background service) may already be handling this item.
        final fresh = await db.outboxItem(id);
        if (fresh == null || fresh['status'] != 'queued') continue;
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
                if (total > 0) onSendProgress?.call('${item['file_name']} - ${(sent * 100 ~/ total)}%');
              });
              onSendProgress?.call(null);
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
    }
  }
}
