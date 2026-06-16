import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/cdr/joint_state_decoder.dart';

/// The 196-byte HOME `sensor_msgs/msg/JointState` CDR golden, captured from the
/// px100 `rmw_zenoh` wire in spike `direct-jointstate-3b` and cross-checked
/// against `ros2 topic echo`. Committed verbatim as a fixed fixture (XCDR1 LE).
///
/// It decodes to 7 named joints with the four arm joints (`waist/shoulder/
/// elbow/wrist_angle`) at HOME (≈ 0) and the two fingers float32-widened.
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

Uint8List _hexToBytes(String hex) {
  final tokens = hex.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
  return Uint8List.fromList(
    tokens.map((t) => int.parse(t, radix: 16)).toList(),
  );
}

void main() {
  late Uint8List homeGolden;

  setUp(() {
    homeGolden = _hexToBytes(_homeGoldenHex);
  });

  test('golden fixture is exactly 196 bytes', () {
    expect(homeGolden.length, 196);
  });

  group('JointStateDecoder', () {
    test('Test 1: golden HOME vector decodes to expected named positions', () {
      final state = decodeJointState(homeGolden);

      expect(
        state.name,
        <String>[
          'waist',
          'shoulder',
          'elbow',
          'wrist_angle',
          'gripper',
          'left_finger',
          'right_finger',
        ],
      );
      expect(state.name.length, 7);

      expect(state.positionsByName['waist'], closeTo(0, 1e-6));
      expect(state.positionsByName['shoulder'], closeTo(0, 1e-6));
      expect(state.positionsByName['elbow'], closeTo(0, 1e-6));
      expect(state.positionsByName['wrist_angle'], closeTo(0, 1e-6));
    });

    test('Test 2: positions are mapped by name, not by index', () {
      final state = decodeJointState(homeGolden);

      // The caller reaches positions by joint name, never by array index, so a
      // reordering or an extra entry cannot misassign a value to a joint.
      expect(state.positionsByName.containsKey('shoulder'), isTrue);
      expect(state.positionsByName['shoulder'], closeTo(0, 1e-6));
      expect(state.positionsByName['gripper'], isNotNull);
      expect(state.positionsByName.length, 7);
    });

    test('Test 3: float32-widened values are tolerance-comparable', () {
      final state = decodeJointState(homeGolden);

      // left_finger arrives float32-widened (≈ 0.0194923…), NOT a clean
      // decimal — assert within a tolerance, never an exact-decimal equals.
      expect(state.positionsByName['left_finger'], closeTo(0.019492, 1e-4));
      expect(state.positionsByName['right_finger'], closeTo(-0.019492, 1e-4));
    });

    test('Test 4: stale alignment padding is skipped, not trusted', () {
      final state = decodeJointState(homeGolden);

      // The pad gaps in the golden carry stale heap bytes ("px1", "===", "_de",
      // "  "). If the decoder read pad bytes instead of seeking past them, the
      // names would be corrupted. Exact name decode proves the seek is correct.
      expect(state.frameId, '');
      expect(
        state.name,
        <String>[
          'waist',
          'shoulder',
          'elbow',
          'wrist_angle',
          'gripper',
          'left_finger',
          'right_finger',
        ],
      );
    });

    test('Test 5: empty velocity/effort decode cleanly', () {
      final state = decodeJointState(homeGolden);

      // velocity and effort are length 0 in the sim message; position must be
      // fully populated (decode order: position before velocity/effort).
      expect(state.velocity, isEmpty);
      expect(state.effort, isEmpty);
      expect(state.position.length, 7);
    });
  });

  group('crafted non-empty velocity/effort fixture (R9)', () {
    test(
      'Test 1: non-empty position/velocity/effort all decode in order',
      () {
        // Three named joints, each array length 3 with distinct value bands
        // so a mis-frame (one array bleeding into the next) would be obvious.
        final payload = _craftJointState(
          names: <String>['waist', 'shoulder', 'elbow'],
          position: <double>[1, 2, 3],
          velocity: <double>[10, 20, 30],
          effort: <double>[100, 200, 300],
        );

        final state = decodeJointState(payload);

        expect(state.name, <String>['waist', 'shoulder', 'elbow']);
        expect(state.position, <double>[1, 2, 3]);
        expect(state.velocity, <double>[10, 20, 30]);
        expect(state.effort, <double>[100, 200, 300]);

        // position correct regardless of the later arrays — by-name access too.
        expect(state.positionsByName['waist'], 1.0);
        expect(state.positionsByName['shoulder'], 2.0);
        expect(state.positionsByName['elbow'], 3.0);
      },
    );

    test(
      'Test 2 (edge): empty velocity then non-empty effort frames correctly',
      () {
        // The empty-then-populated boundary is the risky one: the velocity
        // sequence is just a 0 count (no 8-align, no floats), and effort must
        // still align and decode immediately after.
        final payload = _craftJointState(
          names: <String>['waist', 'shoulder'],
          position: <double>[4, 5],
          velocity: <double>[],
          effort: <double>[7, 8],
        );

        final state = decodeJointState(payload);

        expect(state.position, <double>[4, 5]);
        expect(state.velocity, isEmpty);
        expect(state.effort, <double>[7, 8]);
      },
    );
  });

  group('tryDecodeJointState (defensive decode-or-skip)', () {
    test('the golden HOME vector still decodes identically', () {
      // The defensive surface must not weaken the happy path: a valid payload
      // decodes byte-for-byte the same as the strict decoder.
      final state = tryDecodeJointState(homeGolden);

      expect(state, isNotNull);
      expect(state!.name.length, 7);
      expect(state.positionsByName['waist'], closeTo(0, 1e-6));
      expect(state.positionsByName['left_finger'], closeTo(0.019492, 1e-4));
    });

    test('Test 1: a truncated golden skips (null), never crashes', () {
      // The HOME golden sliced to ~20 bytes truncates mid-message: a string or
      // sequence length will run past the buffer end. The strict decoder throws
      // a RangeError; the defensive surface must catch it and return null.
      final truncated = Uint8List.sublistView(homeGolden, 0, 20);

      expect(() => decodeJointState(truncated), throwsA(anything));
      expect(tryDecodeJointState(truncated), isNull);
    });

    test('Test 2: malformed UTF-8 in a name field does not crash', () {
      // Craft a minimal XCDR1-LE JointState whose single name field carries an
      // invalid UTF-8 byte sequence (0xff 0xfe). With allowMalformed the bytes
      // become replacement chars and decode proceeds; either way the only hard
      // requirement is that no exception escapes the boundary.
      final payload = _craftSingleNamePayload(<int>[0xff, 0xfe]);

      expect(() => tryDecodeJointState(payload), returnsNormally);
    });

    test('Test 3: an unsupported flavor payload skips (null)', () {
      // Header 00 02 00 00 is neither XCDR1 BE (00 00) nor LE (00 01) — it must
      // skip with no XCDR2 false coverage.
      final unsupported = Uint8List.fromList(<int>[
        0x00, 0x02, 0x00, 0x00, // unsupported encapsulation header
        ...homeGolden.sublist(4),
      ]);

      expect(tryDecodeJointState(unsupported), isNull);
    });
  });
}

/// Hand-crafts a full XCDR1-LE `JointState` CDR payload (no encoder exists yet
/// — Slice 6 builds the writer) with [names] joints and the three given float64
/// arrays. Honors the CDR alignment rules the `CdrReader` applies: the
/// alignment origin is the post-4-byte-header position; `uint32`/string-length
/// fields align to 4; each `float64` array aligns to 8 before its first element
/// (only when the array is non-empty). Used to confirm sequence framing stays
/// correct when `velocity`/`effort` carry data (R9) — the sim emits length-0
/// arrays so no captured golden exists.
Uint8List _craftJointState({
  required List<String> names,
  required List<double> position,
  required List<double> velocity,
  required List<double> effort,
}) {
  final out = BytesBuilder();

  void u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    out.add(b.buffer.asUint8List());
  }

  // Pad bytes are computed from the post-header origin (offset 4), matching
  // CdrReader.align.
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
    u32(bytes.length + 1); // length includes trailing null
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
  floatSeq(velocity);
  floatSeq(effort);

  return out.toBytes();
}

/// Builds a minimal XCDR1-LE `JointState` payload with a single name whose
/// bytes are exactly [nameBytes] (used to inject malformed UTF-8), and empty
/// position/velocity/effort sequences.
Uint8List _craftSingleNamePayload(List<int> nameBytes) {
  final out = BytesBuilder();
  void u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    out.add(b.buffer.asUint8List());
  }

  out.add(<int>[0x00, 0x01, 0x00, 0x00]); // XCDR1 LE header
  u32(0); // sec
  u32(0); // nanosec
  u32(1); // frame_id length (just the trailing null)
  out.add(<int>[0x00]); // frame_id null terminator
  // align to 4 for the name-sequence count
  while ((out.length - 4) % 4 != 0) {
    out.add(<int>[0x00]);
  }
  u32(1); // name count = 1
  // single string: length (content + null), then bytes, then null
  u32(nameBytes.length + 1);
  out.add(<int>[...nameBytes, 0x00]);
  // align to 4 for position count
  while ((out.length - 4) % 4 != 0) {
    out.add(<int>[0x00]);
  }
  u32(0); // position count
  u32(0); // velocity count
  u32(0); // effort count
  return out.toBytes();
}
