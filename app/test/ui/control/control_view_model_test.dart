import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/data/repositories/robot_repository.dart';
import 'package:flutter_zenoh_direct/providers/providers.dart';
import 'package:flutter_zenoh_direct/ui/control/control_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fakes.dart';

void main() {
  /// Builds a container over the given repository fake and freshly-read
  /// mocked prefs (call `SharedPreferences.setMockInitialValues` first).
  Future<ProviderContainer> makeContainer(RobotRepository repository) async {
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        robotRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Drives the connection VM to `connected` so the control VM's [canSend]
  /// gate opens (the gate derives from the connection VM, not the repository).
  Future<void> connectVm(ProviderContainer container) async {
    await container
        .read(connectionViewModelProvider.notifier)
        .connect('tcp/robot:7447');
  }

  group('ControlViewModel', () {
    test(
      'T1 — a tap when connected sends the pose and shows transient "sent"',
      () async {
        SharedPreferences.setMockInitialValues({});
        final repository = FakeRobotRepository();
        final container = await makeContainer(repository);
        await connectVm(container);

        final vm = container.read(controlViewModelProvider.notifier);
        expect(container.read(controlViewModelProvider).canSend, isTrue);

        vm.commandPose(PoseCommand.home);

        expect(repository.commandedPoses, [PoseCommand.home]);
        expect(
          container.read(controlViewModelProvider).sendStatus,
          SendStatus.sent,
        );
      },
    );

    test('T2 — a tap when disconnected is a no-op', () async {
      SharedPreferences.setMockInitialValues({});
      final repository = FakeRobotRepository();
      final container = await makeContainer(repository);

      final vm = container.read(controlViewModelProvider.notifier);
      expect(container.read(controlViewModelProvider).canSend, isFalse);

      vm.commandPose(PoseCommand.home);

      expect(repository.commandedPoses, isEmpty);
      expect(
        container.read(controlViewModelProvider).sendStatus,
        SendStatus.idle,
      );
    });

    test(
      'T3 (edge) — a transport throw surfaces a transient error, not a reject',
      () async {
        SharedPreferences.setMockInitialValues({});
        // Connected (so canSend == true) yet the transport throws on command.
        final repository = FakeRobotRepository(throwOnCommand: true);
        final container = await makeContainer(repository);
        await connectVm(container);

        final vm = container.read(controlViewModelProvider.notifier);
        expect(container.read(controlViewModelProvider).canSend, isTrue);

        vm.commandPose(PoseCommand.home);

        expect(
          container.read(controlViewModelProvider).sendStatus,
          SendStatus.error,
        );
      },
    );
  });
}
