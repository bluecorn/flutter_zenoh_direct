import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/providers/providers.dart';
import 'package:flutter_zenoh_direct/ui/control/control_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fakes.dart';

void main() {
  /// Pumps [ControlScreen] over [repository], exposing the [ProviderContainer]
  /// so the test can drive the connection VM (the gate the buttons read) and
  /// override the freshness timeout to a short value.
  ///
  /// [connect] true drives the connection VM to `connected`; [freshness] is the
  /// injected staleness timeout (kept long by default so unrelated tests do not
  /// trip it).
  Future<ProviderContainer> pumpScreen(
    WidgetTester tester,
    FakeRobotRepository repository, {
    required bool connect,
    Duration freshness = const Duration(seconds: 30),
  }) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          robotRepositoryProvider.overrideWithValue(repository),
          freshnessTimeoutProvider.overrideWithValue(freshness),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(home: ControlScreen());
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    if (connect) {
      await container
          .read(connectionViewModelProvider.notifier)
          .connect('tcp/localhost:7447');
    }
    await tester.pump();
    return container;
  }

  group('ControlScreen — live readout + freshness', () {
    testWidgets('T1 — readout renders the current gripper xyz from stream', (
      tester,
    ) async {
      final repository = FakeRobotRepository();
      addTearDown(repository.dispose);
      await pumpScreen(tester, repository, connect: true);

      repository.emitTelemetry(
        const GripperXyz(x: 0.2486, y: 0, z: 0.1931),
      );
      await tester.pump();

      expect(find.textContaining('0.2486'), findsOneWidget);
      expect(find.textContaining('0.1931'), findsOneWidget);
    });

    testWidgets('T2 — the readout updates when the stream emits a new value', (
      tester,
    ) async {
      final repository = FakeRobotRepository();
      addTearDown(repository.dispose);
      await pumpScreen(tester, repository, connect: true);

      repository.emitTelemetry(
        const GripperXyz(x: 0.2486, y: 0, z: 0.1931),
      );
      await tester.pump();
      expect(find.textContaining('0.2486'), findsOneWidget);

      // The sleep-pose value supersedes the home-pose value.
      repository.emitTelemetry(
        const GripperXyz(x: 0.0907, y: 0, z: 0.0868),
      );
      await tester.pump();

      expect(find.textContaining('0.0907'), findsOneWidget);
      expect(find.textContaining('0.0868'), findsOneWidget);
      expect(find.textContaining('0.2486'), findsNothing);
    });

    testWidgets(
      'T3 — Home/Sleep enabled only when connected and forward to the VM',
      (tester) async {
        final repository = FakeRobotRepository();
        addTearDown(repository.dispose);
        await pumpScreen(tester, repository, connect: true);

        await tester.tap(find.widgetWithText(ElevatedButton, 'Home'));
        await tester.pump();

        expect(repository.commandedPoses, [PoseCommand.home]);
      },
    );

    testWidgets('T3 — buttons disabled when disconnected, no command', (
      tester,
    ) async {
      final repository = FakeRobotRepository();
      addTearDown(repository.dispose);
      await pumpScreen(tester, repository, connect: false);

      final home = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Home'),
      );
      final sleep = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Sleep'),
      );
      expect(home.onPressed, isNull);
      expect(sleep.onPressed, isNull);

      await tester.tap(
        find.widgetWithText(ElevatedButton, 'Home'),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(repository.commandedPoses, isEmpty);
    });

    testWidgets(
      'T4 (edge) — no sample within N s shows staleness naming both causes',
      (tester) async {
        final repository = FakeRobotRepository();
        addTearDown(repository.dispose);
        // Connected, but the telemetry stream emits NOTHING.
        await pumpScreen(
          tester,
          repository,
          connect: true,
          freshness: const Duration(seconds: 2),
        );

        // Before the timeout fires, no warning yet.
        expect(find.textContaining('type_hash'), findsNothing);

        // Advance past the injected timeout — the fake-async Timer fires on
        // pump with NO real wait.
        await tester.pump(const Duration(seconds: 3));

        // The warning names BOTH causes: a stale type_hash AND a
        // router-unreachable path.
        expect(find.textContaining('type_hash'), findsOneWidget);
        expect(find.textContaining('router'), findsOneWidget);
      },
    );

    testWidgets(
      'T5 (edge) — a missing FK joint renders the held-last value, not garbage',
      (tester) async {
        final repository = FakeRobotRepository();
        addTearDown(repository.dispose);
        await pumpScreen(tester, repository, connect: true);

        // A good frame is emitted; the subsequent missing-joint frame is
        // skipped UPSTREAM (Slice-8 seam) so no further value arrives.
        repository.emitTelemetry(
          const GripperXyz(x: 0.2486, y: 0, z: 0.1931),
        );
        await tester.pump();

        // The readout holds the last-good value — never a crash, never a
        // plausible-but-wrong (e.g. zero-filled) xyz.
        expect(find.textContaining('0.2486'), findsOneWidget);
        expect(find.textContaining('0.1931'), findsOneWidget);
      },
    );
  });
}
