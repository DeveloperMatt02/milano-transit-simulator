import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';

/// Settings as in the Lite app (visual style, language), saved between runs, and the brand
/// commitments of PRODUCT.md: simulated positions, not affiliated with ATM, attributions,
/// licences.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final day = ref.watch(serviceDayProvider(ref.watch(serviceDateProvider))).value;
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3);
    final body = TextStyle(fontSize: 14, height: 1.4, color: p.fg2);

    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Semantics(header: true, child: Text(title.toUpperCase(), style: label)),
    );
    Widget paragraph(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Text(text, style: body),
    );

    return Scaffold(
      appBar: AppBar(title: Text(l.settingsTitle)),
      body: ListView(
        children: [
          section(l.settingsTheme),
          RadioGroup<ThemeMode>(
            groupValue: ref.watch(themeModeProvider),
            onChanged: (mode) => ref.read(themeModeProvider.notifier).set(mode ?? ThemeMode.system),
            child: Column(
              children: [
                for (final (mode, title, subtitle) in [
                  (ThemeMode.system, l.themeAuto, l.themeAutoDesc),
                  (ThemeMode.light, l.themeNoordaLight, l.themeNoordaLightDesc),
                  (ThemeMode.dark, l.themeNoordaDark, l.themeNoordaDarkDesc),
                ])
                  RadioListTile<ThemeMode>(value: mode, title: Text(title), subtitle: Text(subtitle)),
              ],
            ),
          ),
          section(l.settingsLanguage),
          RadioGroup<String>(
            groupValue: ref.watch(localeProvider)?.languageCode ?? '',
            onChanged: (code) =>
                ref.read(localeProvider.notifier).set(code == null || code.isEmpty ? null : Locale(code)),
            child: Column(
              children: [
                for (final (code, title) in [
                  ('', l.languageAuto),
                  ('it', l.languageItalian),
                  ('en', l.languageEnglish),
                ])
                  RadioListTile<String>(value: code, title: Text(title)),
              ],
            ),
          ),
          section(l.aboutTitle),
          paragraph(l.aboutDisclaimer),
          if (day?.feedVersion case final release?) paragraph(l.statusOfficialRelease(release)),
          if (day?.feedAttribution case final attribution?) paragraph(attribution),
          paragraph(l.aboutEstimated),
          paragraph(l.aboutMap),
          paragraph(l.aboutSource),
          ListTile(
            title: Text(l.aboutLicenses),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(context: context, applicationName: l.appTitle),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
