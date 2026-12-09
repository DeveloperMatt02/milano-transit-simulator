// The plain base map style for when OpenFreeMap cannot be reached (F4 Gemini review #7). The
// platform map does not render in widget tests: a stand-in reports creation and load when told.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/map/map_style.dart';
import 'package:milano_transit/src/theme/noorda.dart';

void main() {
  test('the plain style: a background in the theme colour, nothing to download', () {
    for (final p in [noordaLight, noordaDark]) {
      final style = jsonDecode(plainMapStyle(p)) as Map<String, dynamic>;
      expect(style['version'], 8);
      expect(style['sources'], isEmpty);
      expect(style.containsKey('glyphs') || style.containsKey('sprite'), isFalse);
      expect(style['layers'], [
        {
          'id': 'background',
          'type': 'background',
          'paint': {'background-color': cssHex(p.surface2)},
        },
      ]);
    }
  });

  group('MapStyleFallback', () {
    final styles = <String>[];
    late VoidCallback created;
    late VoidCallback loaded;

    Widget host(String remote) => Directionality(
      textDirection: TextDirection.ltr,
      child: MapStyleFallback(
        remote: remote,
        plain: 'plain $remote',
        builder: (context, style, onCreated, onLoaded) {
          styles.add(style);
          created = onCreated;
          loaded = onLoaded;
          return const SizedBox();
        },
      ),
    );

    setUp(styles.clear);

    testWidgets('a style that loads stays', (tester) async {
      await tester.pumpWidget(host('light'));
      created();
      await tester.pump(const Duration(seconds: 5));
      loaded();
      await tester.pump(const Duration(seconds: 30));
      expect(styles.toSet(), {'light'});
    });

    testWidgets('a style not loaded 10 s after the map was created gives way to the plain one', (tester) async {
      await tester.pumpWidget(host('light'));
      await tester.pump(const Duration(seconds: 30)); // no map yet: nothing to replace
      expect(styles.last, 'light');
      created();
      await tester.pump(const Duration(milliseconds: 9900));
      expect(styles.last, 'light');
      await tester.pump(const Duration(milliseconds: 200));
      expect(styles.last, 'plain light');
      created(); // the plain map: no wait for it
      await tester.pump(const Duration(seconds: 30));
      expect(styles.last, 'plain light');
    });

    testWidgets('a theme change tries the new style; a late load of the replaced map does not count', (tester) async {
      await tester.pumpWidget(host('light'));
      created();
      final replacedLoaded = loaded;
      await tester.pumpWidget(host('dark'));
      expect(styles.last, 'dark');
      created();
      replacedLoaded();
      await tester.pump(const Duration(seconds: 10));
      expect(styles.last, 'plain dark');

      await tester.pumpWidget(host('light')); // back to the light theme: OpenFreeMap again
      expect(styles.last, 'light');
    });

    testWidgets('a style that failed is tried again after a theme change and back', (tester) async {
      await tester.pumpWidget(host('light'));
      created();
      await tester.pump(const Duration(seconds: 10));
      expect(styles.last, 'plain light');
      await tester.pumpWidget(host('dark'));
      created();
      loaded();
      await tester.pumpWidget(host('light'));
      expect(styles.last, 'light');
    });
  });
}
