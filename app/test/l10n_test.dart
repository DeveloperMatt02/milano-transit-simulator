// The ARB files (ported from js/i18n.js) stay in step, like tests/js/i18n.test.js for the Lite app.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/state/providers.dart';

Map<String, dynamic> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, dynamic>;

Set<String> _messages(Map<String, dynamic> arb) => {
  for (final key in arb.keys)
    if (!key.startsWith('@')) key,
};

/// Placeholder names used in a message (plural variable included).
Set<String> _placeholders(String text) => {for (final m in RegExp(r'\{(\w+)[,}]').allMatches(text)) m.group(1)!};

void main() {
  final en = _arb('en');
  final it = _arb('it');

  test('Italian and English have the same messages', () {
    expect(_messages(it), _messages(en));
  });

  test('each message uses the same placeholders in both languages, all declared in the template', () {
    for (final key in _messages(en)) {
      final names = _placeholders(en[key] as String);
      expect(_placeholders(it[key] as String), names, reason: key);
      final declared = ((en['@$key'] as Map<String, dynamic>?)?['placeholders'] as Map<String, dynamic>?)?.keys.toSet();
      expect(declared ?? <String>{}, names, reason: '@$key placeholders');
    }
  });

  test('plural messages define =1 and other in both languages', () {
    for (final arb in [en, it]) {
      for (final key in _messages(arb)) {
        final text = arb[key] as String;
        if (text.contains(', plural,')) {
          expect(text, allOf(contains('=1{'), contains('other{')), reason: key);
        }
      }
    }
  });

  test('ADR 0006 notices are the decided wording', () {
    expect(
      en['noticeAppEstimated'],
      'Official timetable not available: every line shows estimated times (winter 2024-25 service levels).',
    );
    expect(
      it['noticeLineEstimated'],
      "Orari stimati: l'orario ufficiale ATM non copre questa linea oggi. "
      "Passaggi calcolati dalle frequenze dell'orario invernale 2024-25.",
    );
    expect(
      it['noticeAppEstimated'],
      'Orari ufficiali non disponibili: tutte le linee mostrano orari stimati '
      "(frequenze dell'orario invernale 2024-25).",
    );
    expect(
      en['noticeLineEstimated'],
      "Estimated times: ATM's official timetable does not cover this line today. "
      'Departures are computed from the winter 2024-25 service levels.',
    );
  });

  test('?simulation or #simulation (Lite app links) start in simulation', () {
    expect(simulationFromUrl(Uri.parse('https://x.org/?simulation')), isTrue);
    expect(simulationFromUrl(Uri.parse('https://x.org/?lang=it&simulation')), isTrue);
    expect(simulationFromUrl(Uri.parse('https://x.org/#simulation')), isTrue);
    expect(simulationFromUrl(Uri.parse('https://x.org/?lang=it#/settings')), isFalse);
  });

  test('?lang= picks a supported language, anything else follows the system', () {
    expect(localeFromQuery(Uri.parse('https://x.org/?lang=it')), const Locale('it'));
    expect(localeFromQuery(Uri.parse('https://x.org/?lang=EN')), const Locale('en'));
    expect(localeFromQuery(Uri.parse('https://x.org/?lang=de')), isNull);
    expect(localeFromQuery(Uri.parse('https://x.org/')), isNull);
  });
}
