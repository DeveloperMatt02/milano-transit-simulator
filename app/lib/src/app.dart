import 'package:flutter/material.dart';

import 'ui/map_screen.dart';

class MilanoTransitApp extends StatelessWidget {
  const MilanoTransitApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Milano Transit Simulator',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF1C6DD0)),
    home: const MapScreen(),
  );
}
