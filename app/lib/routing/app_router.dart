import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zenoh_direct/ui/connection/connection_screen.dart';
import 'package:flutter_zenoh_direct/ui/control/control_screen.dart';
import 'package:go_router/go_router.dart';

/// Provides the app-wide [GoRouter]: the connection screen at `/connect` and
/// the direct control screen at `/control`.
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/connect',
    routes: [
      GoRoute(
        path: '/connect',
        builder: (context, state) => const ConnectionScreen(),
      ),
      GoRoute(
        path: '/control',
        builder: (context, state) => const ControlScreen(),
      ),
    ],
  );
});
