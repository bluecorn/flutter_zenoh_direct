import 'dart:typed_data';

import 'package:flutter_zenoh_direct/data/cdr/cdr_reader.dart';

/// A decoded `sensor_msgs/msg/JointState`.
///
/// Positions are exposed [positionsByName] (zipping `name[i]` → `position[i]`)
/// so callers never assume index order — the px100 message carries 7 entries
/// (4 arm joints + gripper + 2 fingers) and downstream code must address joints
/// by name. `position` values arrive float32-widened (a sim cast) and must be
/// tolerance-compared, never matched against exact decimals.
class JointState {
  /// Creates a decoded JointState. [positionsByName] is derived from [name] and
  /// [position] at construction.
  JointState({
    required this.sec,
    required this.nanosec,
    required this.frameId,
    required this.name,
    required this.position,
    required this.velocity,
    required this.effort,
  }) : positionsByName = _zipByName(name, position);

  static Map<String, double> _zipByName(
    List<String> name,
    List<double> position,
  ) {
    final map = <String, double>{};
    for (var i = 0; i < name.length && i < position.length; i++) {
      map[name[i]] = position[i];
    }
    return map;
  }

  /// `Header.stamp.sec`.
  final int sec;

  /// `Header.stamp.nanosec`.
  final int nanosec;

  /// `Header.frame_id` (typically empty for joint state).
  final String frameId;

  /// Joint names, in wire order.
  final List<String> name;

  /// Joint positions, in wire order (parallel to [name]).
  final List<double> position;

  /// Joint velocities (length 0 in the sim message).
  final List<double> velocity;

  /// Joint efforts (length 0 in the sim message).
  final List<double> effort;

  /// Joint position keyed by joint name (`name[i]` → `position[i]`).
  final Map<String, double> positionsByName;
}

/// Decodes a `sensor_msgs/msg/JointState` CDR payload (including the 4-byte
/// encapsulation header) into a [JointState], building on the Slice-1
/// [CdrReader] primitives.
///
/// Layout (XCDR1 LE, pinned by spike `direct-jointstate-3b`):
/// ```text
/// Header:  int32 sec, uint32 nanosec, string frame_id
/// string[]  name      (uint32 count, then each length-prefixed string)
/// float64[] position  (uint32 count, 8-aligned floats)
/// float64[] velocity
/// float64[] effort
/// ```
/// Alignment pad gaps may carry stale non-zero heap bytes; the reader seeks
/// past them via [CdrReader.align] and never interprets pad bytes as data.
JointState decodeJointState(Uint8List payload, {bool allowMalformed = false}) {
  final reader = CdrReader(payload);

  // std_msgs/Header — Time{int32 sec, uint32 nanosec} then string frame_id.
  final sec = reader.readInt32();
  final nanosec = reader.readUint32();
  final frameId = _readString(reader, allowMalformed: allowMalformed);

  final name = _readStringSeq(reader, allowMalformed: allowMalformed);
  final position = _readFloat64Seq(reader);
  final velocity = _readFloat64Seq(reader);
  final effort = _readFloat64Seq(reader);

  return JointState(
    sec: sec,
    nanosec: nanosec,
    frameId: frameId,
    name: name,
    position: position,
    velocity: velocity,
    effort: effort,
  );
}

/// Defensively decodes a `sensor_msgs/msg/JointState` CDR payload, returning
/// `null` (a skip signal) instead of throwing when the payload is truncated,
/// carries an unsupported encapsulation flavor, or is otherwise malformed.
///
/// This is the decode boundary the repository (Slice 8) consumes: a `null`
/// becomes a logged skip + hold-last-good, never a crash. It catches
/// **broadly** — `RangeError` (bounded-`len` / past-end reads),
/// `FormatException`, and any other error — so a single bad sample can never
/// propagate out of the boundary.
///
/// A valid payload decodes identically to [decodeJointState].
JointState? tryDecodeJointState(Uint8List payload) {
  // Unsupported encapsulation flavors are skipped explicitly — there is no
  // XCDR2 decode path, so non-classic-CDR samples must never claim coverage.
  if (CdrReader(payload).flavor == CdrFlavor.unsupported) {
    return null;
  }
  try {
    // allowMalformed: a single bad UTF-8 name byte yields replacement chars and
    // lets an otherwise-good frame through, rather than dropping it on a skip.
    return decodeJointState(payload, allowMalformed: true);
  } on Object {
    // Truncation (RangeError), malformed UTF-8 (FormatException), and any other
    // decode error collapse to a skip — the repository turns null into a hold.
    return null;
  }
}

/// Reads a CDR string, seeking to its 4-byte-aligned `uint32` length prefix
/// first (the Slice-1 [CdrReader.readString] does not align — pad bytes between
/// fields must be skipped, never read).
String _readString(CdrReader reader, {bool allowMalformed = false}) {
  reader.align(4);
  return reader.readString(allowMalformed: allowMalformed);
}

List<String> _readStringSeq(CdrReader reader, {bool allowMalformed = false}) {
  // The sequence-length is a uint32 on a 4-byte boundary; each element is a
  // 4-aligned length-prefixed string.
  reader.align(4);
  final count = reader.readUint32();
  return List<String>.generate(
    count,
    (_) => _readString(reader, allowMalformed: allowMalformed),
  );
}

List<double> _readFloat64Seq(CdrReader reader) {
  // The sequence-length is a uint32 on a 4-byte boundary; the elements that
  // follow are float64s on an 8-byte boundary.
  reader.align(4);
  final count = reader.readUint32();
  return List<double>.generate(count, (_) {
    reader.align(8);
    return reader.readFloat64();
  });
}
