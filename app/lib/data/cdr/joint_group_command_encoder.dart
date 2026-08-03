import 'dart:convert';
import 'dart:typed_data';

/// Encodes an `interbotix_xs_msgs/msg/JointGroupCommand` (`string name`,
/// `float32[] cmd`) to a ROS `rmw_zenoh` CDR payload.
///
/// The wire is classic CDR / XCDR1 little-endian (header `00 01 00 00`), the
/// dual of the Slice-1 `CdrReader`: a length-prefixed string (`uint32` length
/// including the trailing null, then the UTF-8 bytes, then the null) followed
/// by a `float32[]` sequence (`uint32` count, then each element as a 4-byte
/// little-endian `float32`). Because `cmd` is `float32` the largest primitive
/// is 4 bytes, so no 8-byte alignment ever arises and the only pad is whatever
/// keeps `uint32`/`float32` fields 4-aligned to the post-header origin.
///
/// Plain Dart — no `package:zenoh_dart`, no I/O.
Uint8List encodeJointGroupCommand({
  required String name,
  required List<double> cmd,
}) {
  return (_CdrWriter()
        ..writeString(name)
        ..writeFloat32Seq(cmd))
      .finish();
}

/// A minimal XCDR1 little-endian CDR writer — the encode dual of the Slice-1
/// reader. Alignment is measured from the post-header origin (the byte after
/// the 4-byte encapsulation header); pad bytes are written as zeros. Only the
/// primitives the `JointGroupCommand` encoder needs are provided.
class _CdrWriter {
  _CdrWriter() {
    // 4-byte XCDR1 little-endian encapsulation header: 00 01 00 00.
    _bytes
      ..add(0x00)
      ..add(0x01)
      ..add(0x00)
      ..add(0x00);
  }

  static const int _headerSize = 4;

  final List<int> _bytes = <int>[];
  final ByteData _scratch = ByteData(4);

  /// Pads with zeros up to the next [n]-aligned offset (origin = post-header).
  void _align(int n) {
    final fromOrigin = _bytes.length - _headerSize;
    final pad = (n - (fromOrigin % n)) % n;
    for (var i = 0; i < pad; i++) {
      _bytes.add(0x00);
    }
  }

  void writeUint32(int value) {
    _align(4);
    _scratch.setUint32(0, value, Endian.little);
    _bytes.addAll(_scratch.buffer.asUint8List(0, 4));
  }

  void writeFloat32(double value) {
    _align(4);
    _scratch.setFloat32(0, value, Endian.little);
    _bytes.addAll(_scratch.buffer.asUint8List(0, 4));
  }

  /// CDR string: `uint32` length (incl. the trailing null) + UTF-8 bytes + a
  /// null terminator.
  void writeString(String value) {
    final utf8Bytes = utf8.encode(value);
    writeUint32(utf8Bytes.length + 1);
    _bytes
      ..addAll(utf8Bytes)
      ..add(0x00);
  }

  /// CDR `float32[]`: `uint32` count + each element as a 4-byte float32.
  void writeFloat32Seq(List<double> seq) {
    writeUint32(seq.length);
    seq.forEach(writeFloat32);
  }

  Uint8List finish() => Uint8List.fromList(_bytes);
}
