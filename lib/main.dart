import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'state/app_state.dart';
import 'ui/home.dart';

class _TrayHandler with TrayListener {
  final bool startHidden;
  _TrayHandler(this.startHidden);

  @override
  void onTrayIconMouseDown() {
    windowManager.show();
    windowManager.focus();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (menuItem.key == 'show') {
      windowManager.show();
      windowManager.focus();
    } else if (menuItem.key == 'quit') {
      windowManager.destroy();
    }
  }
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final startHidden = Platform.isWindows && args.contains('--autostart');
  if (Platform.isWindows) {
    try {
      await windowManager.ensureInitialized();
      const options = WindowOptions(
        size: Size(1060, 720),
        minimumSize: Size(420, 620),
        center: true,
        title: 'HotspotDrop',
        backgroundColor: Color(0xFF050B14),
      );
      await windowManager.waitUntilReadyToShow(options, () async {
        if (startHidden) {
          // Launched at login via --autostart: stay in the tray, engine live.
          await windowManager.hide();
        } else {
          await windowManager.show();
          await windowManager.focus();
        }
      });
      trayManager.addListener(_TrayHandler(startHidden));
      await trayManager.setIcon('assets/tray_icon.ico');
      await trayManager.setToolTip('HotspotDrop — peer-to-peer drop');
      final menu = Menu(items: [
        MenuItem(key: 'show', label: 'Open HotspotDrop'),
        MenuItem.separator(),
        MenuItem(key: 'quit', label: 'Quit'),
      ]);
      await trayManager.setContextMenu(menu);
    } catch (_) {
      // Tray/window niceties are optional — the app must still run.
    }
  }
  final state = AppState();
  runApp(ChangeNotifierProvider.value(value: state, child: const HotspotDropApp()));
  state.init();
}

class HotspotDropApp extends StatelessWidget {
  const HotspotDropApp({super.key});

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF050B14);
    const surface = Color(0xFF0B1626);
    const accent = Color(0xFF22D3EE);
    return MaterialApp(
      title: 'HotspotDrop',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: const ColorScheme.dark(
          primary: accent,
          secondary: Color(0xFF34D399),
          surface: surface,
          onSurface: Color(0xFFE6F1FF),
        ),
        cardTheme: CardThemeData(
          color: surface,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF16324A)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0A1424),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF16324A)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF16324A)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: accent, width: 1.6),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: const Color(0xFF04222B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
