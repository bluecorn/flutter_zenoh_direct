import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';
import 'package:flutter_zenoh_direct/data/repositories/robot_repository.dart';
import 'package:flutter_zenoh_direct/data/repositories/settings_repository.dart';
import 'package:flutter_zenoh_direct/data/services/zenoh_service.dart';
import 'package:flutter_zenoh_direct/ui/connection/connection_view_model.dart';
import 'package:flutter_zenoh_direct/ui/control/control_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

// --- Infrastructure ---

/// Provides [SharedPreferences]. Must be overridden in `main()` (and in tests
/// via `SharedPreferences.setMockInitialValues`).
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override in main()'),
);

/// Creates and owns the single [ZenohService] (the `package:zenoh_dart`
/// boundary), disposing it on teardown. Overridden with a fake in view-model
/// tests.
final zenohServiceProvider = Provider<ZenohService>((ref) {
  final service = ZenohService();
  ref.onDispose(service.dispose);
  return service;
});

// --- Repositories ---

/// The direct robot boundary over the (mockable) [ZenohService] — the layer
/// the ViewModels talk to (and the override point in widget tests). Slice 8
/// fleshes out the telemetry stream and the fire-and-forget command path.
final robotRepositoryProvider = Provider<RobotRepository>((ref) {
  return DirectRobotRepository(ref.watch(zenohServiceProvider));
});

/// Settings persistence backed by [SharedPreferences].
final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(sharedPreferencesProvider));
});

// --- ViewModels ---

/// Connection lifecycle view model.
final connectionViewModelProvider =
    NotifierProvider<ConnectionViewModel, ConnectionState>(
      ConnectionViewModel.new,
    );

/// Pose-command view model, gated on the connection status.
final controlViewModelProvider =
    NotifierProvider<ControlViewModel, ControlState>(ControlViewModel.new);

// --- Live readout / freshness ---

/// The live gripper Cartesian readout, derived from the repository's telemetry
/// stream.
///
/// The repository's `telemetry` getter re-subscribes on each read, so it is
/// read EXACTLY ONCE here and cached behind this provider; the screen watches
/// the resulting [AsyncValue] (which holds the last value when the stream goes
/// quiet). Decode/missing-FK-joint frames are already skipped upstream
/// (Slice 8), so a quiet stream simply means the last-good reading is held.
final gripperTelemetryProvider = StreamProvider<GripperXyz>((ref) {
  return ref.watch(robotRepositoryProvider).telemetry;
});

/// How long the control screen waits for a fresh telemetry sample before
/// surfacing the staleness warning (R8).
///
/// Injectable so widget tests override it to a short [Duration] and advance it
/// with `tester.pump` — no real wait. The default is a human-scale window.
final freshnessTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 5),
);
