import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'state/providers.dart';
import 'theme/noorda.dart';
import 'ui/map_screen.dart';

class MilanoTransitApp extends ConsumerWidget {
  const MilanoTransitApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: 'Milano Transit Simulator',
    debugShowCheckedModeBanner: false,
    theme: noordaTheme(Brightness.light),
    darkTheme: noordaTheme(Brightness.dark),
    themeMode: ref.watch(themeModeProvider),
    home: const MapScreen(),
  );
}
