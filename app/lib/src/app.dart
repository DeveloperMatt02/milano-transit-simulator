import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import 'state/providers.dart';
import 'theme/noorda.dart';
import 'ui/map_screen.dart';

class MilanoTransitApp extends ConsumerWidget {
  const MilanoTransitApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
    debugShowCheckedModeBanner: false,
    theme: noordaTheme(Brightness.light),
    darkTheme: noordaTheme(Brightness.dark),
    themeMode: ref.watch(themeModeProvider),
    // English first: it is the fallback when the system language is neither Italian nor English.
    locale: ref.watch(localeProvider),
    supportedLocales: const [Locale('en'), Locale('it')],
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: const MapScreen(),
  );
}
