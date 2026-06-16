/// A joint-space pose the app can command the px100 to.
///
/// The app (smart client) owns the pose → joint-array mapping — there is no
/// gateway to own the robot semantics (decision 3). [cmd] is the four-element
/// `arm` joint group, in the order `waist, shoulder, elbow, wrist_angle`
/// (radians), exactly as the `JointGroupCommand` encoder serializes it.
enum PoseCommand {
  /// The all-zeros home pose.
  home(<double>[0, 0, 0, 0]),

  /// The folded sleep pose.
  sleep(<double>[0, -1.88, 1.5, 0.8]);

  const PoseCommand(this.cmd);

  /// The `arm` joint-group command for this pose, in the order
  /// `waist, shoulder, elbow, wrist_angle` (radians).
  final List<double> cmd;
}
