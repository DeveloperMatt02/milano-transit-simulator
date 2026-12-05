// Goldens of the status panel in its states, Noorda light and dark, with the bundled fonts.
// Regenerate with Flutter 3.47.7 only: flutter test --update-goldens test/status_panel_golden_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/theme/noorda.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final brightness in Brightness.values) {
    testWidgets('status panel, Noorda ${brightness.name}', (tester) async {
      tester.view.physicalSize = const Size(400, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final date = CivilDate(2026, 12, 9);
      Widget panel(TimetableStatus status, {List<String> estimated = const []}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: StatusPanel(
          simTime: 8 * 3600 + 5,
          date: date,
          status: status,
          feedVersion: '426',
          estimatedLines: estimated,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: noordaTheme(brightness),
          home: Scaffold(
            backgroundColor: brightness == Brightness.dark ? const Color(0xFF111316) : const Color(0xFFEEF0F1),
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  panel(TimetableStatus.loading),
                  panel(TimetableStatus.official),
                  panel(TimetableStatus.official, estimated: ['M1', 'M3']),
                  panel(TimetableStatus.estimated),
                  panel(TimetableStatus.failed),
                ],
              ),
            ),
          ),
        ),
      );
      // The loading indicator animates: stop at a fixed frame.
      await tester.pump(const Duration(milliseconds: 100));
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/status_panel_${brightness.name}.png'));
    });
  }
}
