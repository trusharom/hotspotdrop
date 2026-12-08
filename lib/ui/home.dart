import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:open_filex/open_filex.dart';
import 'package:url_launcher/url_launcher.dart';
import '../state/app_state.dart';

String fmtSize(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String fmtTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final now = DateTime.now();
  final sameDay = d.year == now.year && d.month == now.month && d.day == now.day;
  final hh = d.hour.toString().padLeft(2, '0');
  final mm = d.minute.toString().padLeft(2, '0');
  return sameDay ? '$hh:$mm' : '${d.day}/${d.month} $hh:$mm';
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      context.read<AppState>().handleSharedContent();
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    if (!app.ready) {
      return const Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Starting HotspotDrop…'),
          ]),
        ),
      );
    }
    final wide = MediaQuery.of(context).size.width >= 840;
    final pages = [
      const DashboardTab(),
      const InboxTab(),
      const QueueTab(),
      const PairingTab(),
    ];
    final destinations = [
      const NavigationDestination(icon: Icon(Icons.radar_outlined), selectedIcon: Icon(Icons.radar), label: 'Drop'),
      NavigationDestination(
        icon: Badge(label: Text('${app.inbox.length}'), isLabelVisible: app.inbox.isNotEmpty, child: const Icon(Icons.inbox_outlined)),
        selectedIcon: const Icon(Icons.inbox),
        label: 'Inbox',
      ),
      NavigationDestination(
        icon: Badge(label: Text('${app.outbox.where((o) => o['status'] != 'sent').length}'), isLabelVisible: app.outbox.any((o) => o['status'] != 'sent'), child: const Icon(Icons.outbox_outlined)),
        selectedIcon: const Icon(Icons.outbox),
        label: 'Queue',
      ),
      const NavigationDestination(icon: Icon(Icons.link_outlined), selectedIcon: Icon(Icons.link), label: 'Pairing'),
    ];

    final body = IndexedStack(index: _tab, children: pages);

    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            labelType: NavigationRailLabelType.all,
            backgroundColor: const Color(0xFF070F1D),
            leading: const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Icon(Icons.wifi_tethering, color: Color(0xFF22D3EE), size: 30),
            ),
            destinations: destinations
                .map((d) => NavigationRailDestination(icon: d.icon, selectedIcon: d.selectedIcon ?? d.icon, label: Text(d.label)))
                .toList(),
          ),
          const VerticalDivider(width: 1, color: Color(0xFF12263C)),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: destinations,
      ),
    );
  }
}

// ---------------- Dashboard ----------------

class DashboardTab extends StatefulWidget {
  const DashboardTab({super.key});
  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  final _linkCtrl = TextEditingController();
  final _textCtrl = TextEditingController();

  @override
  void dispose() {
    _pulse.dispose();
    _linkCtrl.dispose();
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final peer = app.peer;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(children: [
            const Icon(Icons.wifi_tethering, color: Color(0xFF22D3EE), size: 28),
            const SizedBox(width: 10),
            const Text('HotspotDrop', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 0.4)),
            const Spacer(),
            _StatusPill(online: app.peerOnline),
          ]),
          const SizedBox(height: 4),
          Text(app.settings?.deviceName ?? '', style: const TextStyle(color: Color(0xFF8FB3D9))),
          const SizedBox(height: 18),
          // Radar card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, __) => CustomPaint(
                    size: const Size(86, 86),
                    painter: _RadarPainter(_pulse.value, online: app.peerOnline),
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      peer != null ? peer.name : 'No device in range',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(app.statusLine, style: const TextStyle(color: Color(0xFF8FB3D9))),
                    if (app.receiveProgress != null) ...[
                      const SizedBox(height: 8),
                      Text('Receiving: ${app.receiveProgress}', style: const TextStyle(color: Color(0xFF34D399))),
                    ],
                    if (app.sendProgress != null) ...[
                      const SizedBox(height: 8),
                      Text('Sending: ${app.sendProgress}', style: const TextStyle(color: Color(0xFF34D399))),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
          if (app.peers.isNotEmpty) ...[
            const SizedBox(height: 10),
            ...app.peers.map((p) => ListTile(
                  dense: true,
                  leading: Icon(p.platform == 'android' ? Icons.phone_android : Icons.computer,
                      color: p.isOnline ? const Color(0xFF34D399) : const Color(0xFF5B7A99)),
                  title: Text(p.name),
                  subtitle: Text('${p.address} · ${p.isOnline ? 'online' : 'last seen ${fmtTime(p.lastSeen.millisecondsSinceEpoch)}'}'),
                )),
          ],
          const SizedBox(height: 14),
          // Send a file — the hero action
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () async {
                final result = await FilePicker.platform.pickFiles(allowMultiple: true);
                if (result == null) return;
                for (final f in result.files) {
                  if (f.path != null) await app.queueFile(File(f.path!));
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(app.peerOnline ? 'Sending…' : 'Queued — will auto-send when your device connects'),
                  ));
                }
              },
              icon: const Icon(Icons.upload_file),
              label: const Text('Send files'),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
            ),
          ),
          const SizedBox(height: 16),
          // Send link / text
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Drop a link or text', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 10),
                TextField(
                  controller: _linkCtrl,
                  decoration: const InputDecoration(hintText: 'Paste a link — https://…', prefixIcon: Icon(Icons.link)),
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final data = await Clipboard.getData(Clipboard.kTextPlain);
                        if (data?.text != null) _linkCtrl.text = data!.text!;
                      },
                      icon: const Icon(Icons.paste),
                      label: const Text('Paste'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        final v = _linkCtrl.text.trim();
                        if (v.isEmpty) return;
                        if (v.startsWith('http://') || v.startsWith('https://')) {
                          await app.queueLink(v);
                        } else {
                          await app.queueText(v);
                        }
                        _linkCtrl.clear();
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(app.peerOnline ? 'Sent' : 'Queued for later sync')));
                        }
                      },
                      child: const Text('Drop it'),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                TextField(
                  controller: _textCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(hintText: 'Or type a quick note…', prefixIcon: Icon(Icons.notes)),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      final v = _textCtrl.text.trim();
                      if (v.isEmpty) return;
                      await app.queueText(v);
                      _textCtrl.clear();
                    },
                    icon: const Icon(Icons.send),
                    label: const Text('Send note'),
                  ),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          // Activity
          const Text('Activity', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 8),
          if (app.activity.isEmpty)
            const Text('Nothing yet. Drops and syncs will show here.', style: TextStyle(color: Color(0xFF8FB3D9)))
          else
            ...app.activity.take(12).map((a) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    const Icon(Icons.fiber_manual_record, size: 8, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(a['message'] as String)),
                    Text(fmtTime(a['at'] as int), style: const TextStyle(color: Color(0xFF5B7A99), fontSize: 12)),
                  ]),
                )),
          const SizedBox(height: 8),
          const Text(
            'Works on the same Wi-Fi or phone hotspot. No internet, no cloud, no account.',
            style: TextStyle(color: Color(0xFF5B7A99), fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final bool online;
  const _StatusPill({required this.online});
  @override
  Widget build(BuildContext context) {
    final color = online ? const Color(0xFF34D399) : const Color(0xFFF59E0B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 9, color: color),
        const SizedBox(width: 6),
        Text(online ? 'LINKED' : 'SEARCHING', style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 1.2)),
      ]),
    );
  }
}

class _RadarPainter extends CustomPainter {
  final double t;
  final bool online;
  _RadarPainter(this.t, {required this.online});
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final ringColor = (online ? const Color(0xFF34D399) : const Color(0xFF22D3EE));
    for (var i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ringColor.withValues(alpha: (1 - p) * 0.7);
      canvas.drawCircle(center, 8 + p * 34, paint);
    }
    final core = Paint()..color = ringColor;
    canvas.drawCircle(center, 7, core);
  }

  @override
  bool shouldRepaint(covariant _RadarPainter old) => old.t != t || old.online != online;
}

// ---------------- Inbox ----------------

class InboxTab extends StatelessWidget {
  const InboxTab({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('Inbox', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Everything received from your other device.', style: TextStyle(color: Color(0xFF8FB3D9))),
          const SizedBox(height: 14),
          if (app.inbox.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: Text('Nothing received yet.', style: TextStyle(color: Color(0xFF8FB3D9)))),
            )
          else
            ...app.inbox.map((item) {
              final kind = item['kind'] as String;
              final icon = kind == 'file' ? Icons.insert_drive_file : kind == 'link' ? Icons.link : Icons.notes;
              final title = kind == 'file' ? (item['file_name'] ?? 'file') : (item['payload'] ?? '');
              final sub = [
                if (item['from_name'] != null) 'from ${item['from_name']}',
                if (kind == 'file') fmtSize((item['file_size'] as int?) ?? 0),
                fmtTime(item['received_at'] as int),
              ].join(' · ');
              return Card(
                child: ListTile(
                  leading: Icon(icon, color: const Color(0xFF22D3EE)),
                  title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(sub),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'open') {
                        if (kind == 'link') {
                          final uri = Uri.tryParse(item['payload'] as String);
                          if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                        } else if (kind == 'file' && item['file_path'] != null) {
                          final r = await OpenFilex.open(item['file_path'] as String);
                          if (r.type != ResultType.done && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not open file: ${r.message}')));
                          }
                        } else {
                          await Clipboard.setData(ClipboardData(text: item['payload'] as String? ?? ''));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
                          }
                        }
                      } else if (v == 'copy') {
                        await Clipboard.setData(ClipboardData(text: (item['payload'] ?? item['file_path'] ?? '') as String));
                      } else if (v == 'share' && item['file_path'] != null) {
                        try {
                          await Share.shareXFiles([XFile(item['file_path'] as String)]);
                        } catch (e) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Share failed on this device: $e')));
                          }
                        }
                      } else if (v == 'delete') {
                        await app.removeInboxItem(item['id'] as int);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'open', child: Text(kind == 'file' ? 'Open / share' : kind == 'link' ? 'Open link' : 'Copy text')),
                      if (kind != 'file') const PopupMenuItem(value: 'copy', child: Text('Copy')),
                      if (kind == 'file') const PopupMenuItem(value: 'share', child: Text('Share file')),
                      const PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}

// ---------------- Queue ----------------

class QueueTab extends StatelessWidget {
  const QueueTab({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(children: [
            const Text('Sync queue', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const Spacer(),
            TextButton.icon(onPressed: app.flushQueue, icon: const Icon(Icons.sync), label: const Text('Sync now')),
            TextButton(onPressed: app.clearSent, child: const Text('Clear sent')),
          ]),
          const Text(
            'Drops made while your other device is away wait here and send automatically, in order, when it comes back.',
            style: TextStyle(color: Color(0xFF8FB3D9)),
          ),
          const SizedBox(height: 14),
          if (app.outbox.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(child: Text('Queue is empty.', style: TextStyle(color: Color(0xFF8FB3D9)))),
            )
          else
            ...app.outbox.map((item) {
              final kind = item['kind'] as String;
              final status = item['status'] as String;
              final title = kind == 'file' ? (item['file_name'] ?? 'file') : (item['payload'] ?? '');
              final color = status == 'sent'
                  ? const Color(0xFF34D399)
                  : status == 'failed'
                      ? const Color(0xFFEF4444)
                      : status == 'sending'
                          ? const Color(0xFF22D3EE)
                          : const Color(0xFFF59E0B);
              return Card(
                child: ListTile(
                  leading: Icon(kind == 'file' ? Icons.insert_drive_file : kind == 'link' ? Icons.link : Icons.notes,
                      color: const Color(0xFF22D3EE)),
                  title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text([
                    status.toUpperCase(),
                    if (kind == 'file') fmtSize((item['file_size'] as int?) ?? 0),
                    fmtTime(item['created_at'] as int),
                    if (item['last_error'] != null) '${item['last_error']}',
                  ].join(' · ')),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                    PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'retry') await app.retryItem(item['id'] as int);
                        if (v == 'delete') await app.removeOutboxItem(item['id'] as int);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'retry', child: Text('Retry')),
                        PopupMenuItem(value: 'delete', child: Text('Remove')),
                      ],
                    ),
                  ]),
                ),
              );
            }),
        ],
      ),
    );
  }
}

// ---------------- Pairing ----------------

class PairingTab extends StatefulWidget {
  const PairingTab({super.key});
  @override
  State<PairingTab> createState() => _PairingTabState();
}

class _PairingTabState extends State<PairingTab> {
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final s = app.settings!;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text('Pairing & settings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Your pairing code', style: TextStyle(color: Color(0xFF8FB3D9))),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: SelectableText(
                      s.pairingCode,
                      style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 2, color: Color(0xFF22D3EE)),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: s.pairingCode));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pairing code copied')));
                      }
                    },
                  ),
                  IconButton(icon: const Icon(Icons.refresh), onPressed: app.regeneratePairingCode),
                ]),
                const SizedBox(height: 8),
                const Text(
                  'Enter this same code on your other device. Transfers are HMAC-signed with a key derived from this code — devices without it are rejected, and nothing leaves your local network.',
                  style: TextStyle(color: Color(0xFF8FB3D9)),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _codeCtrl,
                  decoration: const InputDecoration(hintText: 'Enter the code shown on your other device', prefixIcon: Icon(Icons.vpn_key)),
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () async {
                    await app.setPairingCode(_codeCtrl.text);
                    _codeCtrl.clear();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pairing code saved')));
                    }
                  },
                  child: const Text('Use this code'),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('This device', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 10),
                TextField(
                  controller: _nameCtrl..text = _nameCtrl.text.isEmpty ? s.deviceName : _nameCtrl.text,
                  decoration: const InputDecoration(hintText: 'Device name', prefixIcon: Icon(Icons.badge)),
                  onSubmitted: app.renameDevice,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(onPressed: () => app.renameDevice(_nameCtrl.text), child: const Text('Save name')),
                ),
                SwitchListTile(
                  title: const Text('Auto-sync queue'),
                  subtitle: const Text('Send queued drops automatically when your device appears'),
                  value: s.autoSync,
                  onChanged: app.setAutoSync,
                ),
                FutureBuilder<String>(
                  future: app.receiveDirPath(),
                  builder: (context, snap) => ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: const Text('Received files folder'),
                    subtitle: Text(snap.data ?? '...', maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (s.receiveDir != null)
                        IconButton(
                          icon: const Icon(Icons.restore),
                          tooltip: 'Reset to default',
                          onPressed: () => app.setReceiveDir(null),
                        ),
                      TextButton(
                        onPressed: () async {
                          final dir = await FilePicker.platform.getDirectoryPath();
                          if (dir != null) await app.setReceiveDir(dir);
                        },
                        child: const Text('Change'),
                      ),
                    ]),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Auto-start'),
                  subtitle: const Text('Start HotspotDrop automatically (Windows login / phone boot) so both devices sync as soon as they meet'),
                  value: s.autoStart,
                  onChanged: app.setAutoStart,
                ),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('How it works', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                SizedBox(height: 8),
                Text(
                  '1. Connect both devices to the same Wi-Fi or phone hotspot.\n'
                  '2. Open HotspotDrop on both and match the pairing code.\n'
                  '3. Drop files, links or notes — they stream directly device-to-device.\n'
                  '4. Device away? Drops wait in the queue and sync when it returns.\n\n'
                  'On Android you can also use the system Share menu → HotspotDrop from any app.',
                  style: TextStyle(color: Color(0xFF8FB3D9), height: 1.5),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}
