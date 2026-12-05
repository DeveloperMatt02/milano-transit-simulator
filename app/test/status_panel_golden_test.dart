// Golden of the status panel in its four states (Flutter's test font: the layout, not the glyphs).
// Regenerate with Flutter 3.47.7: flutter test --update-goldens test/status_panel_golden_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:transit_core/transit_core.dart';

void main() {
  testWidgets('status panel: loading, official, estimated, failed', (tester) async {
    tester.view.physicalSize = const Size(400, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final date = CivilDate(2026, 12, 9);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: const Color(0xFF1C6DD0)),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final status in TimetableStatus.values) ...[
                  StatusPanel(simTime: 8 * 3600 + 5, date: date, status: status, feedVersion: '426'),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // The loading indicator animates: stop at a fixed frame.
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/status_panel.png'));
  });
}
