import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_zenoh_direct/data/cdr/joint_group_command_encoder.dart';
import 'package:flutter_zenoh_direct/data/cdr/joint_state_decoder.dart';
import 'package:flutter_zenoh_direct/data/fk/px100_fk.dart';
import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/data/services/zenoh_service.dart';

/// The robot boundary the ViewModels talk to.
///
/// Plain Dart only — no `package:zenoh_dart`. It owns BOTH direct legs: a
/// telemetry read stream (subscribe → CDR decode → FK → [GripperXyz]) and a
/// fire-and-forget [commandPose] write (encode → publish with the rmw_zenoh
/// node-identity attachment).
abstract class RobotRepository {
  /// Whether the underlying transport is connected.
  bool get isConnected;

  /// The live gripper Cartesian readout, one [GripperXyz] per decoded
  /// JointState frame that carries all four FK joints. Frames that fail to
  /// decode, or omit an FK joint, are SKIPPED (the last-good reading is held —
  /// no wrong value is emitted), never crashed on.
  Stream<GripperXyz> get telemetry;

  /// Connects the transport to [endpoint] (e.g. `tcp/robot:7447`).
  void connect(String endpoint);

  /// Disconnects and releases the transport. Idempotent.
  void disconnect();

  /// Commands the arm to [pose], fire-and-forget: the joint-group CDR is
  /// published with the rmw_zenoh node-identity attachment and there is NO
  /// business ack (W6). A transport failure (e.g. not connected) propagates.
  void commandPose(PoseCommand pose);
}

/// [RobotRepository] over the direct [ZenohService] — the smart client that
/// joins the robot's own `rmw_zenoh` wire as a peer.
///
/// It owns the pinned key expressions and the node identity (a per-session gid,
/// a monotonic `seq` from 1, and a monotonic `source_timestamp`); the service
/// below it is pure byte transport.
class DirectRobotRepository implements RobotRepository {
  /// Creates a repository over [_service], minting a fresh per-session gid.
  DirectRobotRepository(this._service) : _gid = _randomGid();

  // --- Pinned wire keys (decision 5) ---------------------------------------
  //
  // VERSION-BRITTLE: the `RIHS01_…` type_hash is bound to the ROS message
  // toolchain that built the stack image. If the `px100-robot` image is rebuilt
  // on a new distro the hashes can change — RE-CAPTURE both keys from the live
  // `@ros2_lv` liveliness tokens then, do NOT hand-edit.

  /// The `sensor_msgs/msg/JointState` topic key we subscribe to for telemetry.
  static const String readKey =
      '0/px100/joint_states/sensor_msgs::msg::dds_::JointState_/'
      'RIHS01_a13ee3a330e346c9d87b5aa18d24e11690752bd33a0350f11c5882bc9179260e';

  /// The `interbotix_xs_msgs/msg/JointGroupCommand` key we publish poses on.
  static const String writeKey =
      '0/px100/commands/joint_group/'
      'interbotix_xs_msgs::msg::dds_::JointGroupCommand_/'
      'RIHS01_c43821d89bd439eeca1db1f2b48778277e465bde9daad1b0839077bcfbdb3e3b';

  /// The four arm joints FK requires — a frame missing any of these is held,
  /// never FK'd on a partial/zero-filled map.
  static const List<String> _fkJoints = <String>[
    'waist',
    'shoulder',
    'elbow',
    'wrist_angle',
  ];

  final ZenohService _service;

  /// The stable per-session node id (16 bytes), generated once per instance.
  final Uint8List _gid;

  /// Monotonic publish counter — starts at 1, never backwards under [_gid].
  int _seq = 0;

  /// Last `source_timestamp` stamped — kept monotonic (non-decreasing).
  int _lastTimestamp = 0;

  @override
  bool get isConnected => _service.isConnected;

  @override
  Stream<GripperXyz> get telemetry => _service
      .subscribe(readKey)
      .map(_frameToGripperXyz)
      .where((xyz) => xyz != null)
      .cast<GripperXyz>();

  /// Decodes a CDR frame and applies FK, or returns `null` to SKIP (hold
  /// last-good) when the frame fails to decode or omits an FK joint. Never FKs
  /// a partial/zero-filled map.
  GripperXyz? _frameToGripperXyz(Uint8List frame) {
    final state = tryDecodeJointState(frame);
    if (state == null) {
      return null;
    }
    final positions = state.positionsByName;
    for (final joint in _fkJoints) {
      if (!positions.containsKey(joint)) {
        return null;
      }
    }
    return px100GripperFk(
      waist: positions['waist']!,
      shoulder: positions['shoulder']!,
      elbow: positions['elbow']!,
      wristAngle: positions['wrist_angle']!,
    );
  }

  @override
  void connect(String endpoint) => _service.connect(endpoint);

  @override
  void disconnect() => _service.dispose();

  @override
  void commandPose(PoseCommand pose) {
    final cdr = encodeJointGroupCommand(name: 'arm', cmd: pose.cmd);
    _service.publishWithAttachment(
      writeKey,
      cdr,
      seq: ++_seq,
      sourceTimestamp: _nextTimestamp(),
      gid: _gid,
    );
  }

  /// A monotonic (non-decreasing) microsecond-since-epoch timestamp; if the
  /// clock has not advanced since the last publish, reuse the last value so the
  /// stamp never goes backwards.
  int _nextTimestamp() {
    final now = DateTime.now().microsecondsSinceEpoch;
    if (now > _lastTimestamp) {
      _lastTimestamp = now;
    }
    return _lastTimestamp;
  }

  static Uint8List _randomGid() {
    final rng = Random();
    final gid = Uint8List(16);
    for (var i = 0; i < gid.length; i++) {
      gid[i] = rng.nextInt(256);
    }
    return gid;
  }
}
