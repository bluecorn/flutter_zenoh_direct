import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';
import 'package:flutter_zenoh_direct/data/models/pose_command.dart';
import 'package:flutter_zenoh_direct/data/repositories/robot_repository.dart';

import '../../helpers/fakes.dart';

/// The 196-byte HOME `sensor_msgs/msg/JointState` CDR golden, reused verbatim
/// from the Slice-2 decoder test (captured from the px100 `rmw_zenoh` wire in
/// spike `direct-jointstate-3b`). It decodes to the four arm joints at HOME
/// (≈ 0), so the end-to-end subscribe → decode → FK pipeline must emit the HOME
/// gripper position ≈ (0.2486, 0, 0.1931).
const String _homeGoldenHex = '''
00 01 00 00 14 a2 2b 6a 0d e9 32 21 01 00 00 00
00 70 78 31 07 00 00 00 06 00 00 00 77 61 69 73
74 00 20 20 09 00 00 00 73 68 6f 75 6c 64 65 72
00 5f 64 65 06 00 00 00 65 6c 62 6f 77 00 04 00
0c 00 00 00 77 72 69 73 74 5f 61 6e 67 6c 65 00
08 00 00 00 67 72 69 70 70 65 72 00 0c 00 00 00
6c 65 66 74 5f 66 69 6e 67 65 72 00 0d 00 00 00
72 69 67 68 74 5f 66 69 6e 67 65 72 00 3d 3d 3d
07 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
00 00 00 00 00 00 00 00 00 00 00 00 41 45 9d 97
20 f6 93 3f 41 45 9d 97 20 f6 93 bf 00 00 00 00
00 00 00 00
''';

/// The pinned read/write keys the repository must own (decision 5). Duplicated
/// here so the test asserts the EXACT wire keys by construction, not by reading
/// the implementation's constants.
const String _readKey =
    '0/px100/joint_states/sensor_msgs::msg::dds_::JointState_/'
    'RIHS01_a13ee3a330e346c9d87b5aa18d24e11690752bd33a0350f11c5882bc9179260e';
const String _writeKey =
    '0/px100/commands/joint_group/'
    'interbotix_xs_msgs::msg::dds_::JointGroupCommand_/'
    'RIHS01_c43821d89bd439eeca1db1f2b48778277e465bde9daad1b0839077bcfbdb3e3b';

Uint8List _hexToBytes(String hex) {
  final tokens = hex.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
  return Uint8List.fromList(
    tokens.map((t) => int.parse(t, radix: 16)).toList(),
  );
}

/// Hand-crafts an XCDR1-LE `JointState` payload with the given joint [names]
/// and matching float64 [position] array, empty velocity/effort. Used to craft
/// a frame that DECODES CLEANLY but omits an FK joint (Test 6). Honors the CDR
/// alignment rules the decoder applies (origin = post-4-byte-header).
Uint8List _craftJointState({
  required List<String> names,
  required List<double> position,
}) {
  final out = BytesBuilder();

  void u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    out.add(b.buffer.asUint8List());
  }

  void alignTo(int n) {
    while ((out.length - 4) % n != 0) {
      out.add(<int>[0x00]);
    }
  }

  void f64(double v) {
    final b = ByteData(8)..setFloat64(0, v, Endian.little);
    out.add(b.buffer.asUint8List());
  }

  void cdrString(String s) {
    final bytes = utf8.encode(s);
    u32(bytes.length + 1);
    out
      ..add(bytes)
      ..add(<int>[0x00]);
  }

  void floatSeq(List<double> values) {
    alignTo(4);
    u32(values.length);
    if (values.isNotEmpty) {
      alignTo(8);
      values.forEach(f64);
    }
  }

  out.add(<int>[0x00, 0x01, 0x00, 0x00]); // XCDR1 LE header
  u32(0); // sec
  u32(0); // nanosec
  cdrString(''); // frame_id

  alignTo(4);
  u32(names.length);
  for (final n in names) {
    alignTo(4);
    cdrString(n);
  }

  floatSeq(position);
  floatSeq(<double>[]); // velocity
  floatSeq(<double>[]); // effort

  return out.toBytes();
}

void main() {
  late Uint8List homeGolden;

  setUp(() {
    homeGolden = _hexToBytes(_homeGoldenHex);
  });

  group('DirectRobotRepository — telemetry (read leg)', () {
    test('Test 1: telemetry decodes frames and applies FK', () async {
      final service = FakeZenohService()..connect('tcp/robot:7447');
      final repo = DirectRobotRepository(service);

      final next = repo.telemetry.first;
      service.pushFrame(homeGolden);

      final xyz = await next;
      expect(xyz.x, closeTo(0.2486, 1e-3));
      expect(xyz.y, closeTo(0, 1e-3));
      expect(xyz.z, closeTo(0.1931, 1e-3));
    });

    test('Test 7: telemetry subscribes on the pinned joint_states key', () {
      final service = FakeZenohService()..connect('tcp/robot:7447');
      final repo = DirectRobotRepository(service);

      // Subscribing happens when the telemetry stream is listened to.
      final sub = repo.telemetry.listen((_) {});
      addTearDown(sub.cancel);

      expect(service.subscribedKeys, contains(_readKey));
    });

    test(
      'Test 4: a skipped (undecodable) frame holds last-good, never crashes',
      () async {
        final service = FakeZenohService()..connect('tcp/robot:7447');
        final repo = DirectRobotRepository(service);

        final emitted = <GripperXyz>[];
        final sub = repo.telemetry.listen(emitted.add);
        addTearDown(sub.cancel);

        final sleep = _craftJointState(
          names: <String>['waist', 'shoulder', 'elbow', 'wrist_angle'],
          position: <double>[0, -1.88, 1.5, 0.8],
        );

        service
          ..pushFrame(homeGolden)
          ..pushFrame(Uint8List.sublistView(homeGolden, 0, 20)) // truncated
          ..pushFrame(sleep);

        // Let the stream drain.
        await Future<void>.delayed(Duration.zero);

        // The truncated frame is skipped: exactly two emissions, HOME then
        // SLEEP, with NO wrong value in between (the readout holds HOME until
        // SLEEP arrives).
        expect(emitted.length, 2);
        expect(emitted[0].x, closeTo(0.2486, 1e-3));
        // SLEEP differs from HOME — a real reading, not a held duplicate.
        expect(emitted[1].x, isNot(closeTo(emitted[0].x, 1e-3)));
      },
    );

    test(
      "Test 6 (CRITICAL): a frame missing an FK joint is NOT FK'd",
      () async {
        final service = FakeZenohService()..connect('tcp/robot:7447');
        final repo = DirectRobotRepository(service);

        final emitted = <GripperXyz>[];
        final sub = repo.telemetry.listen(emitted.add);
        addTearDown(sub.cancel);

        // A clean-decoding frame whose by-name map omits `waist`.
        final missingWaist = _craftJointState(
          names: <String>['shoulder', 'elbow', 'wrist_angle', 'gripper'],
          position: <double>[0, 0, 0, 0],
        );

        service
          ..pushFrame(homeGolden) // good — establishes HOME as last-good
          ..pushFrame(missingWaist); // missing waist — must NOT FK

        await Future<void>.delayed(Duration.zero);

        // Only the HOME frame produced an emission; the partial frame held the
        // last-good and produced NO (wrong) xyz.
        expect(emitted.length, 1);
        expect(emitted[0].x, closeTo(0.2486, 1e-3));
      },
    );
  });

  group('DirectRobotRepository — commandPose (write leg)', () {
    test(
      'Test 2: commandPose publishes the right key, CDR, and attachment',
      () {
        final service = FakeZenohService()..connect('tcp/robot:7447');
        DirectRobotRepository(service).commandPose(PoseCommand.sleep);

        expect(service.publishCalls.length, 1);
        final call = service.publishCalls.single;
        expect(call.key, _writeKey);
        expect(call.bytes.length, 32); // sleep JointGroupCommand CDR
        expect(call.gid.length, 16);
        expect(call.seq, isPositive);
      },
    );

    test('Test 3: seq increments and gid is stable within a session', () {
      final service = FakeZenohService()..connect('tcp/robot:7447');
      DirectRobotRepository(service)
        ..commandPose(PoseCommand.home)
        ..commandPose(PoseCommand.sleep)
        ..commandPose(PoseCommand.home);

      final calls = service.publishCalls;
      expect(calls.length, 3);
      expect(calls.map((c) => c.seq).toList(), <int>[1, 2, 3]);

      final gids = calls.map((c) => c.gid).toList();
      expect(gids[1], gids[0]);
      expect(gids[2], gids[0]);
    });

    test(
      'Test 5: commandPose before connect surfaces a transport throw',
      () {
        final service = FakeZenohService(); // not connected
        final repo = DirectRobotRepository(service);

        expect(() => repo.commandPose(PoseCommand.home), throwsStateError);
      },
    );
  });
}
