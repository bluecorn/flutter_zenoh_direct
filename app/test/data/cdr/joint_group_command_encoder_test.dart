import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/cdr/joint_group_command_encoder.dart';

void main() {
  group('encodeJointGroupCommand 32-byte goldens', () {
    test('Test 1: home command byte-matches the 32-byte golden', () {
      // 00 01 00 00 | 04 00 00 00 | 61 72 6d 00 | 04 00 00 00 | 00000000 x4
      final golden = Uint8List.fromList([
        0x00, 0x01, 0x00, 0x00, // XCDR1 LE encapsulation header
        0x04, 0x00, 0x00, 0x00, // name length = 4 (incl. null)
        0x61, 0x72, 0x6d, 0x00, // "arm\0" — exactly 4 bytes, no pad gap
        0x04, 0x00, 0x00, 0x00, // cmd count = 4
        0x00, 0x00, 0x00, 0x00, // cmd[0] = 0.0f
        0x00, 0x00, 0x00, 0x00, // cmd[1] = 0.0f
        0x00, 0x00, 0x00, 0x00, // cmd[2] = 0.0f
        0x00, 0x00, 0x00, 0x00, // cmd[3] = 0.0f
      ]);

      final bytes = encodeJointGroupCommand(
        name: 'arm',
        cmd: const [0, 0, 0, 0],
      );

      expect(bytes, golden);
    });

    test('Test 2: sleep command byte-matches the 32-byte golden', () {
      // cmd serialized as float32 LE: 0.0, -1.88, 1.5, 0.8.
      final golden = Uint8List.fromList([
        0x00, 0x01, 0x00, 0x00, // XCDR1 LE encapsulation header
        0x04, 0x00, 0x00, 0x00, // name length = 4 (incl. null)
        0x61, 0x72, 0x6d, 0x00, // "arm\0"
        0x04, 0x00, 0x00, 0x00, // cmd count = 4
        0x00, 0x00, 0x00, 0x00, // 0.0f
        0xd7, 0xa3, 0xf0, 0xbf, // -1.88f
        0x00, 0x00, 0xc0, 0x3f, // 1.5f
        0xcd, 0xcc, 0x4c, 0x3f, // 0.8f
      ]);

      final bytes = encodeJointGroupCommand(
        name: 'arm',
        cmd: const [0, -1.88, 1.5, 0.8],
      );

      expect(bytes, golden);
    });

    test('Test 4: cmd is float32, not float64 (no 8-align)', () {
      // 0.1 has distinct float32 and float64 encodings; either way each cmd
      // element must occupy 4 bytes (float32). Payload = header(4) + name
      // len(4) + "arm\0"(4) + cmd count(4) + 1 x float32(4) = 20 bytes. A
      // float64 encoding would make it 24 (and add 8-alignment behaviour).
      final bytes = encodeJointGroupCommand(name: 'arm', cmd: const [0.1]);

      expect(bytes.length, 20);

      // The single element encodes as float32 LE of 0.1.
      final expected = ByteData(4)..setFloat32(0, 0.1, Endian.little);
      expect(bytes.sublist(16, 20), expected.buffer.asUint8List());
    });
  });
}
