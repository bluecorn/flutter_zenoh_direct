import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/cdr/cdr_reader.dart';

void main() {
  group('CdrReader encapsulation header', () {
    test('Test 1: XCDR1 little-endian header is recognized', () {
      // 00 01 00 00 => classic CDR little-endian.
      final buffer = Uint8List.fromList([0x00, 0x01, 0x00, 0x00, 0xAA, 0xBB]);

      final reader = CdrReader(buffer);

      expect(reader.flavor, CdrFlavor.xcdr1Le);
      // Cursor sits past the 4-byte header (post-header origin for alignment).
      expect(reader.offset, 4);
    });

    test('Test 4: big-endian XCDR1 header is recognized', () {
      // 00 00 00 00 => classic CDR big-endian (no XCDR2 implied).
      final buffer = Uint8List.fromList([0x00, 0x00, 0x00, 0x00]);

      final reader = CdrReader(buffer);

      expect(reader.flavor, CdrFlavor.xcdr1Be);
    });

    test('Test 5: a non-XCDR1 flavor byte is reported unsupported', () {
      // 00 02 .. => delimited / XCDR2 marker, not classic CDR.
      final buffer = Uint8List.fromList([0x00, 0x02, 0x00, 0x00]);

      final reader = CdrReader(buffer);

      expect(reader.flavor, CdrFlavor.unsupported);
    });
  });

  group('CdrReader primitive reads', () {
    test('Test 2: float64 reads from an 8-aligned offset (computed seek)', () {
      // Header (4) + one uint32 (4) => post-header offset = 4, which is NOT
      // 8-aligned. Two stale pad bytes precede the 8-aligned float64.
      // Post-header positions: uint32 occupies [0..3], pad occupies [4..7]
      // (post-header origin 4 -> 8), float64 occupies [8..15].
      const value = 6.5; // 0x401A000000000000 big-endian.
      final floatBytes = ByteData(8)..setFloat64(0, value, Endian.little);

      final builder = BytesBuilder()
        ..add([0x00, 0x01, 0x00, 0x00]) // XCDR1 LE header
        ..add([0x01, 0x02, 0x03, 0x04]) // a uint32 we skip past
        ..add([0xDE, 0xAD, 0xBE, 0xEF]) // STALE non-zero pad bytes
        ..add(floatBytes.buffer.asUint8List());
      final buffer = builder.toBytes();

      final reader = CdrReader(buffer)
        ..readUint32()
        // Cursor is now at post-header offset 4 (absolute 8) — not 8-aligned.
        ..align(8);
      final result = reader.readFloat64();

      expect(result, value);
      // The stale pad bytes were never interpreted as data.
      expect(reader.offset, buffer.length);
    });

    test('Test 3: length-prefixed string with bounded length', () {
      // length-incl-null prefix, then the bytes, then a null terminator.
      const text = 'arm';
      final bytes = Uint8List.fromList(text.codeUnits);
      final len = bytes.length + 1; // include the trailing null

      final lenBytes = ByteData(4)..setUint32(0, len, Endian.little);
      final builder = BytesBuilder()
        ..add([0x00, 0x01, 0x00, 0x00]) // XCDR1 LE header
        ..add(lenBytes.buffer.asUint8List())
        ..add(bytes)
        ..add([0x00]) // null terminator
        ..add([0x99]); // a trailing sentinel byte that must remain unread
      final buffer = builder.toBytes();

      final reader = CdrReader(buffer);
      final result = reader.readString();

      expect(result, text);
      // Advanced past exactly `len` bytes (the null is consumed, not returned).
      expect(reader.offset, 4 + 4 + len);
    });

    test('Test 6: a bounded length past end is rejected, not over-read', () {
      // length prefix claims 99 bytes but only a couple remain.
      final lenBytes = ByteData(4)..setUint32(0, 99, Endian.little);
      final builder = BytesBuilder()
        ..add([0x00, 0x01, 0x00, 0x00]) // XCDR1 LE header
        ..add(lenBytes.buffer.asUint8List())
        ..add([0x41, 0x42]); // only 2 bytes of payload
      final buffer = builder.toBytes();

      final reader = CdrReader(buffer);

      expect(
        reader.readString,
        throwsA(anyOf(isRangeError, isFormatException)),
      );
    });
  });
}
