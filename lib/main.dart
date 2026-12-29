import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'services/update_service.dart';
import 'splash.dart';
import 'theme.dart';
import 'widgets/fx.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.init();
  runApp(ChangeNotifierProvider.value(value: state, child: const MeterApp()));
  unawaited(state.checkUpdateQuietly());
  // a korábban letöltött frissítő APK törlése (telepítés után az új verzió első indításakor)
  unawaited(UpdateService.cleanup());
}

class MeterApp extends StatelessWidget {
  const MeterApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Csak a megjelenés beállításainak változására építjük újra a MaterialApp-ot.
    context.select<AppState, String>((a) {
      final s = a.settings;
      return '${s.themeMode}|${s.themeId}|${s.styleId}|${s.amoled}|${s.effects}';
    });
    final s = context.read<AppState>().settings;

    return MaterialApp(
      title: 'Óraleolvasó',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(s, Brightness.light),
      darkTheme: buildTheme(s, Brightness.dark),
      themeMode: switch (s.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      builder: (context, child) => FxScope(enabled: s.effects, child: child!),
      home: const SplashGate(),
    );
  }
}
