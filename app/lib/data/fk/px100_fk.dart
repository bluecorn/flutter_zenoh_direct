import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';

/// px100 forward kinematics: live joint angles -> gripper Cartesian position.
///
/// Composes the `base_link -> ee_gripper_link` chain of the px100 URDF as 4x4
/// homogeneous transforms, EXACTLY per-joint — NOT a planar 2-link model. The
/// elbow link carries a non-planar `(0.035, 0, 0.1)` offset, so a planar
/// approximation would diverge. Forward-only; no inverse kinematics.
///
/// Constants pinned from the live expanded px100 URDF (spike 3b FINDINGS §3,
/// matched to `tf2_echo base_link -> ee_gripper_link` < 0.5 mm) — do NOT
/// re-derive. Every joint origin is a pure translation (`rpy = 0`):
///
///   base_link     --(0,0,0.05085) waist about Z--> shoulder_link
///   shoulder_link --(0,0,0.04225) shoulder about Y--> upper_arm_link
///   upper_arm_link --(0.035,0,0.1) elbow about Y--> forearm  (non-planar!)
///   forearm_link  --(0.1,0,0) wrist_angle about Y--> gripper_link
///   gripper_link  --(0.113575,0,0) FIXED--> ee_gripper_link
///
/// The four fixed x-offsets after the wrist (0.063 + 0 + 0.023 + 0.027575)
/// collapse to 0.113575 m.
///
/// Droop-agnostic: it consumes whatever live joint angles arrive (real
/// steady-state droop is reflected, never corrected).
GripperXyz px100GripperFk({
  required double waist,
  required double shoulder,
  required double elbow,
  required double wristAngle,
}) {
  final t =
      _Mat4.translation(0, 0, 0.05085) *
      _Mat4.rotZ(waist) *
      _Mat4.translation(0, 0, 0.04225) *
      _Mat4.rotY(shoulder) *
      _Mat4.translation(0.035, 0, 0.1) *
      _Mat4.rotY(elbow) *
      _Mat4.translation(0.1, 0, 0) *
      _Mat4.rotY(wristAngle) *
      _Mat4.translation(0.113575, 0, 0);
  final (x, y, z) = t.position;
  return GripperXyz(x: x, y: y, z: z);
}

/// A 4x4 row-major homogeneous transform (internal FK helper).
class _Mat4 {
  _Mat4(this.m);

  /// The 4x4 identity transform.
  factory _Mat4.identity() {
    final m = Float64List(16);
    m[0] = m[5] = m[10] = m[15] = 1.0;
    return _Mat4(m);
  }

  /// A pure translation by `(x, y, z)`.
  factory _Mat4.translation(double x, double y, double z) {
    final t = _Mat4.identity();
    t.m[3] = x;
    t.m[7] = y;
    t.m[11] = z;
    return t;
  }

  /// A rotation by `a` radians about the Z axis.
  factory _Mat4.rotZ(double a) {
    final c = math.cos(a);
    final s = math.sin(a);
    final r = _Mat4.identity();
    r.m[0] = c;
    r.m[1] = -s;
    r.m[4] = s;
    r.m[5] = c;
    return r;
  }

  /// A rotation by `a` radians about the Y axis.
  factory _Mat4.rotY(double a) {
    final c = math.cos(a);
    final s = math.sin(a);
    final r = _Mat4.identity();
    r.m[0] = c;
    r.m[2] = s;
    r.m[8] = -s;
    r.m[10] = c;
    return r;
  }

  /// 16 entries, row-major.
  final Float64List m;

  _Mat4 operator *(_Mat4 o) {
    final r = Float64List(16);
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        var sum = 0.0;
        for (var k = 0; k < 4; k++) {
          sum += m[i * 4 + k] * o.m[k * 4 + j];
        }
        r[i * 4 + j] = sum;
      }
    }
    return _Mat4(r);
  }

  /// The translation component — this frame's origin in the base frame.
  (double, double, double) get position => (m[3], m[7], m[11]);
}
