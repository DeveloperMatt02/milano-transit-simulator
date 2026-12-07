/// Routes (go_router, ADR 0001): the map at `/`, the lines list at `/lines`, the settings at
/// `/settings`. On the web the routes live in the hash (`#/settings`), Flutter's default, so
/// GitHub Pages needs no server rewrite and the page's own query (`?lang=it`, `?simulation`, as
/// in the Lite app's links) is left untouched by navigation.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'ui/lines_screen.dart';
import 'ui/map_screen.dart';
import 'ui/settings_screen.dart';

const settingsPath = '/settings';
const linesPath = '/lines';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const MapScreen(),
        routes: [
          GoRoute(path: 'lines', builder: (context, state) => const LinesScreen()),
          GoRoute(path: 'settings', builder: (context, state) => const SettingsScreen()),
        ],
      ),
    ],
    // Unknown locations (an old Lite link such as `#simulation`) open the map.
    redirect: (context, state) => const {'/', linesPath, settingsPath}.contains(state.uri.path) ? null : '/',
  );
  ref.onDispose(router.dispose);
  return router;
});
