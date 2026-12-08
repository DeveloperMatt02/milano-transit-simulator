// Noorda light and dark (ported from tests/js/themes.test.js) and the automatic switch.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/theme/noorda.dart';
import 'package:transit_core/transit_core.dart';

const _white = Color(0xFFFFFFFF);

void main() {
  const themes = {'light': noordaLight, 'dark': noordaDark};

  test('every theme has an OpenFreeMap style and colours for all metro lines and surface modes', () {
    for (final MapEntry(key: id, value: p) in themes.entries) {
      expect(p.mapStyle, matches(RegExp(r'^https://tiles\.openfreemap\.org/styles/\w+$')), reason: id);
      expect(p.lineColors.keys, containsAll(['M1', 'M2', 'M3', 'M4', 'M5']), reason: id);
      expect(p.modeColors.keys, containsAll(TransitMode.values), reason: id);
    }
  });

  test('line badge text meets WCAG AA (4.5:1) in every theme', () {
    for (final MapEntry(key: id, value: p) in themes.entries) {
      for (final color in [...p.lineColors.values, ...p.modeColors.values]) {
        final ratio = contrastRatio(color, badgeTextOn(color));
        expect(ratio, greaterThanOrEqualTo(4.5), reason: '$id: ${cssHex(color)} ${ratio.toStringAsFixed(2)}:1');
      }
    }
    expect(badgeTextOn(noordaLight.lineColors['M3']!), isNot(_white)); // yellow M3: dark text
    expect(badgeTextOn(noordaLight.lineColors['M1']!), _white);
  });

  test('panel text, clock and notices meet WCAG AA on the panel', () {
    for (final MapEntry(key: id, value: p) in themes.entries) {
      for (final (name, color) in [
        ('fg', p.fg),
        ('fg2', p.fg2),
        ('fg3', p.fg3),
        ('clock', p.clock),
        ('warn', p.warn),
        ('ok', p.ok),
        ('accent', p.accent),
      ]) {
        final ratio = contrastRatio(color, p.panel);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: '$id $name ${ratio.toStringAsFixed(2)}:1');
      }
    }
  });

  test('text on the accent in Material widgets (date picker, switches) meets WCAG AA', () {
    // F4 review (Gemini #13): white on the dark theme's accent is 3.29:1.
    for (final brightness in Brightness.values) {
      final s = noordaTheme(brightness).colorScheme;
      for (final (name, on, color) in [
        ('onPrimary', s.onPrimary, s.primary),
        ('onSecondary', s.onSecondary, s.secondary),
        ('onError', s.onError, s.error),
      ]) {
        expect(contrastRatio(on, color), greaterThanOrEqualTo(4.5), reason: '$brightness $name');
      }
    }
  });

  test('cssHex and contrastRatio', () {
    expect(cssHex(const Color(0xFFE2231A)), '#E2231A');
    expect(cssHex(const Color(0x80010203)), '#010203');
    expect(contrastRatio(_white, const Color(0xFF000000)), closeTo(21, 1e-9));
  });

  test('ThemeData carries the palette and the bundled fonts', () {
    for (final brightness in Brightness.values) {
      final theme = noordaTheme(brightness);
      expect(theme.brightness, brightness);
      expect(theme.extension<TransitPalette>(), brightness == Brightness.dark ? noordaDark : noordaLight);
      expect(theme.textTheme.bodyMedium?.fontFamily, fontArchivo);
    }
  });

  test('keyboard focus: a 2 px ring in the focus blue on icon buttons and chips, as on the Lite app', () {
    for (final brightness in Brightness.values) {
      final theme = noordaTheme(brightness);
      final p = theme.extension<TransitPalette>()!;
      final side = theme.iconButtonTheme.style!.side!;
      expect(side.resolve({WidgetState.focused}), BorderSide(color: p.focus, width: 2));
      expect(side.resolve({}), isNull); // Material's own look otherwise
    }
  });

  testWidgets('chip focus ring only when focused', (tester) async {
    late WidgetStateBorderSide ring;
    await tester.pumpWidget(
      MaterialApp(
        theme: noordaTheme(Brightness.dark),
        home: Builder(
          builder: (context) {
            ring = chipFocusRing(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(ring.resolve({WidgetState.focused}), BorderSide(color: noordaDark.focus, width: 2));
    expect(ring.resolve({WidgetState.selected}), isNull);
  });
}
