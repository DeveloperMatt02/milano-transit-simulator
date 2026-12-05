import 'package:flutter/material.dart';

class MilanoTransitApp extends StatelessWidget {
  const MilanoTransitApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    title: 'Milano Transit Simulator',
    home: Scaffold(body: Center(child: Text('Milano Transit Simulator'))),
  );
}
