import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/fk/px100_fk.dart';
import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';

void main() {
  // A few-mm tolerance: spike 3b matched tf2_echo to < 0.5 mm, and the
  // tf2_echo ground truth is itself 3-dp rounded.
  const tol = 0.002; // 2 mm

  group('px100GripperFk', () {
    test('Test 1: home all-zeros closed-form', () {
      final xyz = px100GripperFk(
        waist: 0,
        shoulder: 0,
        elbow: 0,
        wristAngle: 0,
      );

      // 3b vs tf2_echo: (0.2486, 0.0000, 0.1931), err < 0.5 mm.
      expect(xyz.x, closeTo(0.2486, tol));
      expect(xyz.y, closeTo(0.0000, tol));
      expect(xyz.z, closeTo(0.1931, tol));
    });

    test('Test 2: waist = +pi/2 (the only waist-axis case, sign-checked)', () {
      final xyz = px100GripperFk(
        waist: math.pi / 2,
        shoulder: 0,
        elbow: 0,
        wristAngle: 0,
      );

      // Rotating the home reach about base Z by +90 deg maps +x reach to +y.
      // The SIGN is load-bearing: this is the ONLY test exercising the waist
      // Z-axis rotation (home and sleep both have waist = 0).
      expect(xyz.y, closeTo(0.2486, tol));
      expect(xyz.y, greaterThan(0), reason: '+pi/2 about +Z must yield +y');
      expect(xyz.x, closeTo(0.0000, tol));
      expect(xyz.z, closeTo(0.1931, tol));
    });

    test('Test 3: sleep pose differs from home', () {
      final sleep = px100GripperFk(
        waist: 0,
        shoulder: -1.88,
        elbow: 1.5,
        wristAngle: 0.8,
      );
      final home = px100GripperFk(
        waist: 0,
        shoulder: 0,
        elbow: 0,
        wristAngle: 0,
      );

      // 3b vs tf2_echo: (0.0907, 0.0000, 0.0868).
      expect(sleep.x, closeTo(0.0907, tol));
      expect(sleep.y, closeTo(0.0000, tol));
      expect(sleep.z, closeTo(0.0868, tol));

      // Proves the readout tracks the arm between poses.
      expect(sleep.x, isNot(closeTo(home.x, tol)));
    });

    test('Test 4 (edge): non-planar elbow offset is honored', () {
      // Isolate the elbow joint at +pi/2. The forearm origin carries a
      // non-planar (0.035, 0, 0.1) offset off the upper arm, so the correct
      // chain yields x ~ +0.035 (the small positive offset rotates into the
      // base frame). A planar 2-link model that collapses the upper arm to a
      // pure-z link would instead rotate the (0.1 + 0.113575) reach downward
      // and produce a clearly NEGATIVE x. Assert the sign + value a planar
      // model gets wrong (guards the gate-1 planar-chain trap).
      final xyz = px100GripperFk(
        waist: 0,
        shoulder: 0,
        elbow: math.pi / 2,
        wristAngle: 0,
      );

      expect(xyz.x, closeTo(0.0350, tol));
      expect(
        xyz.x,
        greaterThan(0),
        reason: 'a planar 2-link approximation would give a negative x here',
      );
      expect(xyz.z, closeTo(-0.0205, tol));
    });
  });

  group('GripperXyz', () {
    test('holds x, y, z as a plain value model', () {
      const xyz = GripperXyz(x: 0.1, y: 0.2, z: 0.3);

      expect(xyz.x, 0.1);
      expect(xyz.y, 0.2);
      expect(xyz.z, 0.3);
    });
  });
}
