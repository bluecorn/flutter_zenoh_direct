import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/data/repositories/robot_repository.dart';
import 'package:flutter_zenoh_direct/data/services/zenoh_service.dart';

/// One recorded `publishWithAttachment` call from [FakeZenohService] — the
/// inputs the repository minted (the key, CDR bytes, and node-identity fields).
class RecordedPublish {
  /// Records the arguments of a single publish.
  RecordedPublish({
    required this.key,
    required this.bytes,
    required this.seq,
    required this.sourceTimestamp,
    required this.gid,
  });

  /// The key expression the repository published on.
  final String key;

  /// The CDR payload bytes.
  final Uint8List bytes;

  /// The `seq` the repository minted (monotonic from 1).
  final int seq;

  /// The `source_timestamp` the repository stamped (monotonic).
  final int sourceTimestamp;

  /// The 16-byte session gid (stable within a repository instance).
  final Uint8List gid;
}

/// A DUMB double of [ZenohService] for the repository tests — it RECORDS and
/// REPLAYS, it reimplements no robot semantics. Uses `implements` (never the
/// real ctor) so no FFI / `package:zenoh_dart` is touched.
///
/// `subscribe` records the subscribed key and returns a caller-controllable
/// stream (push CDR frames with [pushFrame]); `publishWithAttachment` records
/// each call as a [RecordedPublish], and throws when not connected so the
/// fire-and-forget transport-throw path (W6) is exercised.
class FakeZenohService implements ZenohService {
  /// Keys passed to [subscribe], in call order.
  final List<String> subscribedKeys = <String>[];

  /// Every recorded [publishWithAttachment] call, in order.
  final List<RecordedPublish> publishCalls = <RecordedPublish>[];

  final StreamController<Uint8List> _frames =
      StreamController<Uint8List>.broadcast();

  bool _connected = false;

  @override
  bool get isConnected => _connected;

  @override
  void connect(String endpoint) => _connected = true;

  /// Pushes a CDR frame onto the subscribed telemetry stream.
  void pushFrame(Uint8List bytes) => _frames.add(bytes);

  @override
  Stream<Uint8List> subscribe(String keyExpr) {
    subscribedKeys.add(keyExpr);
    return _frames.stream;
  }

  @override
  void publishWithAttachment(
    String keyExpr,
    Uint8List bytes, {
    required int seq,
    required int sourceTimestamp,
    required Uint8List gid,
  }) {
    if (!_connected) {
      throw StateError('Not connected: cannot publish.');
    }
    publishCalls.add(
      RecordedPublish(
        key: keyExpr,
        bytes: bytes,
        seq: seq,
        sourceTimestamp: sourceTimestamp,
        gid: gid,
      ),
    );
  }

  @override
  void dispose() {
    _connected = false;
    unawaited(_frames.close());
  }
}

/// Fake [RobotRepository] that records calls — the fake the connection-layer
/// tests sit on (one layer below the VMs, per the layered-fake strategy).
///
/// Slice 0 seeds only the connection lifecycle; Slice 8 grows this fake (and
/// adds the dumb streaming / command doubles) as the direct read/write path
/// lands.
class FakeRobotRepository implements RobotRepository {
  /// Creates a [FakeRobotRepository]; set [throwOnCommand] to exercise the
  /// transport-throw path of a *connected* repository (the connection gate is
  /// driven by the connection VM, not this fake's [isConnected]).
  FakeRobotRepository({this.throwOnCommand = false});

  /// When true, [commandPose] throws — a connected fake whose transport fails.
  final bool throwOnCommand;

  /// Endpoints passed to [connect], in call order.
  final List<String> connectCalls = [];

  /// Number of [disconnect] calls.
  int disconnectCalls = 0;

  /// Settable connection state (driven by [connect]/[disconnect] too).
  @override
  bool isConnected = false;

  /// Poses passed to [commandPose], in call order.
  final List<PoseCommand> commandedPoses = <PoseCommand>[];

  final StreamController<GripperXyz> _telemetry =
      StreamController<GripperXyz>.broadcast();

  /// Pushes a [GripperXyz] onto the controllable [telemetry] stream — Slice 9
  /// VMs drive the readout this way.
  void emitTelemetry(GripperXyz xyz) => _telemetry.add(xyz);

  @override
  Stream<GripperXyz> get telemetry => _telemetry.stream;

  @override
  void connect(String endpoint) {
    connectCalls.add(endpoint);
    isConnected = true;
  }

  @override
  void disconnect() {
    disconnectCalls++;
    isConnected = false;
  }

  @override
  void commandPose(PoseCommand pose) {
    if (throwOnCommand) {
      throw StateError('commandPose failed');
    }
    commandedPoses.add(pose);
  }

  /// Closes the telemetry stream — call from a test teardown if needed.
  void dispose() => unawaited(_telemetry.close());
}

/// [RobotRepository] whose [connect] always throws — for the error path.
class ThrowingFakeRobotRepository implements RobotRepository {
  @override
  bool get isConnected => false;

  @override
  void connect(String endpoint) => throw StateError('connect failed');

  @override
  void disconnect() {}

  @override
  Stream<GripperXyz> get telemetry => const Stream<GripperXyz>.empty();

  @override
  void commandPose(PoseCommand pose) => throw StateError('commandPose failed');
}
