import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'config.dart';
import 'settings.dart';

class Peer {
  final String id;
  String name;
  String platform;
  String address;
  int httpPort;
  DateTime lastSeen;

  Peer({
    required this.id,
    required this.name,
    required this.platform,
    required this.address,
    required this.httpPort,
    required this.lastSeen,
  });

  bool get isOnline => DateTime.now().difference(lastSeen) < const Duration(seconds: 7);
}

/// UDP broadcast discovery: every device beacons on [HdConfig.discoveryPort]
/// and listens for peers running the same protocol. No server, no cloud.
class Discovery {
  final HdSettings settings;
  RawDatagramSocket? _socket;
  Timer? _beaconTimer;
  final Map<String, Peer> peers = {};
  final _peersCtrl = StreamController<List<Peer>>.broadcast();
  Stream<List<Peer>> get peersStream => _peersCtrl.stream;
  void Function(Peer peer)? onPeerSeen;
  bool running = false;

  Discovery(this.settings);

  Map<String, dynamic> _beacon() => {
        'magic': HdConfig.beaconMagic,
        'app': HdConfig.appId,
        'v': HdConfig.protocolVersion,
        'id': settings.deviceId,
        'name': settings.deviceName,
        'platform': Platform.operatingSystem,
        'httpPort': HdConfig.httpPort,
        'ts': DateTime.now().millisecondsSinceEpoch,
      };

  Future<void> start() async {
    if (running) return;
    // NOTE: reusePort is unsupported on Windows and makes bind() throw there,
    // which silently killed discovery on Windows while Android worked fine.
    try {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, HdConfig.discoveryPort,
          reuseAddress: true, reusePort: !Platform.isWindows);
    } catch (_) {
      _socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, HdConfig.discoveryPort);
    }
    _socket!.broadcastEnabled = true;
    running = true;
    _socket!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = _socket!.receive();
      if (dg == null) return;
      try {
        final j = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
        if (j['magic'] != HdConfig.beaconMagic || j['id'] == settings.deviceId) return;
        final id = j['id'] as String;
        final peer = Peer(
          id: id,
          name: (j['name'] as String?) ?? 'Unknown device',
          platform: (j['platform'] as String?) ?? '',
          address: dg.address.address,
          httpPort: (j['httpPort'] as int?) ?? HdConfig.httpPort,
          lastSeen: DateTime.now(),
        );
        peers[id] = peer;
        _peersCtrl.add(peers.values.toList());
        onPeerSeen?.call(peer);
      } catch (_) {
        // Not one of our beacons — ignore.
      }
    });
    _sendBeacon();
    _beaconTimer = Timer.periodic(const Duration(seconds: 2), (_) => _sendBeacon());
    // Prune stale peers from the visible list.
    Timer.periodic(const Duration(seconds: 5), (_) {
      final before = peers.length;
      peers.removeWhere((_, p) => DateTime.now().difference(p.lastSeen) > const Duration(seconds: 30));
      if (peers.length != before) _peersCtrl.add(peers.values.toList());
    });
  }

  List<InternetAddress> _broadcastTargets = [InternetAddress('255.255.255.255')];
  DateTime _targetsFetchedAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _refreshTargets() async {
    if (DateTime.now().difference(_targetsFetchedAt) < const Duration(seconds: 30)) return;
    _targetsFetchedAt = DateTime.now();
    try {
      final targets = <String>{'255.255.255.255'};
      final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4, includeLoopback: false);
      for (final iface in ifaces) {
        for (final addr in iface.addresses) {
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            // Subnet-directed broadcast (assumes /24, true for home/hotspot LANs).
            targets.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
          }
        }
      }
      _broadcastTargets = targets.map(InternetAddress.new).toList();
    } catch (_) {}
  }

  void _sendBeacon() {
    final s = _socket;
    if (s == null) return;
    final data = utf8.encode(jsonEncode(_beacon()));
    _refreshTargets();
    // Global broadcast alone is often dropped on Windows / multi-adapter
    // laptops, so beacon on every interface's subnet broadcast too.
    for (final target in _broadcastTargets) {
      try {
        s.send(data, target, HdConfig.discoveryPort);
      } catch (_) {}
    }
  }

  /// Registers a peer that announced itself over HTTP (see
  /// TransferClient.announceTo) - used when UDP beacons don't reach us.
  void registerExternalPeer({
    required String id,
    required String name,
    required String platform,
    required String address,
    required int httpPort,
  }) {
    if (id == settings.deviceId) return;
    peers[id] = Peer(
      id: id,
      name: name,
      platform: platform,
      address: address,
      httpPort: httpPort,
      lastSeen: DateTime.now(),
    );
    _peersCtrl.add(peers.values.toList());
  }

  /// The peer we should sync to: most recently seen online peer.
  Peer? get bestPeer {
    final online = peers.values.where((p) => p.isOnline).toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
    return online.isEmpty ? null : online.first;
  }

  Future<void> stop() async {
    _beaconTimer?.cancel();
    _socket?.close();
    running = false;
  }
}
