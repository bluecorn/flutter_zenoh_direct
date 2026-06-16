/// The px100 gripper (`ee_gripper_link`) Cartesian position in `base_link`,
/// in metres. The forward-kinematics readout's value type — a plain,
/// immutable value model (no IK, no zenoh, no I/O).
class GripperXyz {
  /// Creates a gripper position from its three Cartesian components (metres).
  const GripperXyz({required this.x, required this.y, required this.z});

  /// Forward reach along base_link X (metres).
  final double x;

  /// Lateral position along base_link Y (metres).
  final double y;

  /// Height along base_link Z (metres).
  final double z;
}
