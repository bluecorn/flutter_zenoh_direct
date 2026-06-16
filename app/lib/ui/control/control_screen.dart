import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/providers/providers.dart';
import 'package:flutter_zenoh_direct/ui/control/control_view_model.dart';
import 'package:flutter_zenoh_direct/ui/control/gripper_readout.dart';
import 'package:flutter_zenoh_direct/ui/core/widgets/status_text.dart';
import 'package:go_router/go_router.dart';

/// Control screen: Home and Sleep pose buttons (fire-and-forget via the
/// Slice-9 VM), the live gripper `(x, y, z)` readout with a freshness/staleness
/// indicator (Slice 10), a transient "sent" indicator, and a Disconnect action.
class ControlScreen extends ConsumerWidget {
  /// Creates a [ControlScreen].
  const ControlScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final control = ref.watch(controlViewModelProvider);
    final status = ref.watch(connectionViewModelProvider).status;
    final canTap = control.canSend;

    void disconnect() {
      ref.read(connectionViewModelProvider.notifier).disconnect();
      context.go('/connect');
    }

    void command(PoseCommand pose) {
      ref.read(controlViewModelProvider.notifier).commandPose(pose);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Control'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Disconnect',
            onPressed: disconnect,
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ElevatedButton(
              onPressed: canTap ? () => command(PoseCommand.home) : null,
              child: const Text('Home'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: canTap ? () => command(PoseCommand.sleep) : null,
              child: const Text('Sleep'),
            ),
            const SizedBox(height: 16),
            _SendIndicator(status: control.sendStatus),
            const SizedBox(height: 24),
            const GripperReadout(),
            const SizedBox(height: 24),
            StatusText(status: status, errorText: 'Error: not connected'),
          ],
        ),
      ),
    );
  }
}

/// Transient feedback for the last (fire-and-forget) pose command.
class _SendIndicator extends StatelessWidget {
  const _SendIndicator({required this.status});

  final SendStatus status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case SendStatus.idle:
        return const SizedBox.shrink();
      case SendStatus.sent:
        return const Text('Sent', style: TextStyle(color: Colors.green));
      case SendStatus.error:
        return const Text(
          'Error: send failed',
          style: TextStyle(color: Colors.red),
        );
    }
  }
}
