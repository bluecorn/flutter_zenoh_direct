import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/providers/providers.dart';
import 'package:flutter_zenoh_direct/ui/connection/connection_view_model.dart';

/// The transient feedback shown after a (fire-and-forget) pose command.
///
/// There is NO ack state machine (W6): the live Cartesian readout (Slice 10)
/// is the real confirmation. `sent`/`error` are momentary feedback, superseded
/// by the next action or connection change — the live readout does the rest.
enum SendStatus {
  /// No command in flight / nothing to report.
  idle,

  /// A pose was just published (fire-and-forget — not a delivery ack).
  sent,

  /// The transport failed to publish the last pose.
  error,
}

/// Immutable control state: the connection-derived [canSend] gate plus the
/// transient [sendStatus] feedback.
class ControlState {
  /// Creates a [ControlState].
  const ControlState({
    this.canSend = false,
    this.sendStatus = SendStatus.idle,
  });

  /// Whether pose commands may be issued (true only when connected).
  final bool canSend;

  /// The transient feedback for the last command attempt.
  final SendStatus sendStatus;

  /// Returns a copy with the given fields replaced.
  ControlState copyWith({bool? canSend, SendStatus? sendStatus}) {
    return ControlState(
      canSend: canSend ?? this.canSend,
      sendStatus: sendStatus ?? this.sendStatus,
    );
  }
}

/// Fire-and-forget pose-command view model, gated on the connection status.
///
/// `build()` is sync: it watches the connection VM and exposes
/// [ControlState.canSend]. [commandPose] publishes through the repository
/// (never the service) and sets a transient [SendStatus] — there is no
/// delivered/rejected/error-ack path.
class ControlViewModel extends Notifier<ControlState> {
  @override
  ControlState build() {
    final connection = ref.watch(connectionViewModelProvider);
    final connected = connection.status == ConnectionStatus.connected;
    return ControlState(canSend: connected);
  }

  /// Commands the arm to [pose], fire-and-forget. A no-op when not connected;
  /// otherwise publishes via the repository and shows a transient "sent"
  /// (or "error" if the transport throws).
  void commandPose(PoseCommand pose) {
    if (!state.canSend) {
      return;
    }
    try {
      ref.read(robotRepositoryProvider).commandPose(pose);
      state = state.copyWith(sendStatus: SendStatus.sent);
    } on Object {
      state = state.copyWith(sendStatus: SendStatus.error);
    }
  }
}
