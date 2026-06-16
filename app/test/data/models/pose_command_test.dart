import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';

void main() {
  group('PoseCommand pose -> joint array', () {
    test('Test 3: each pose maps to its app-owned joint array', () {
      // The app (smart client) owns the pose -> joint mapping; there is no
      // gateway to own them (decision 3). Order: waist, shoulder, elbow,
      // wrist_angle.
      expect(PoseCommand.home.cmd, <double>[0, 0, 0, 0]);
      expect(PoseCommand.sleep.cmd, <double>[0, -1.88, 1.5, 0.8]);
    });
  });
}
