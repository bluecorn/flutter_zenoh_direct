import 'dart:convert';
import 'dart:typed_data';

/// The CDR encapsulation flavor parsed from the 4-byte header.
///
/// Only classic (XCDR1) big- and little-endian are decodable here; any other
/// representation id (e.g. PL_CDR / delimited-XCDR2 markers) is [unsupported]
/// and the caller is expected to skip the sample.
enum CdrFlavor {
  /// Classic CDR, little-endian (`00 01` representation id).
  xcdr1Le,

  /// Classic CDR, big-endian (`00 00` representation id).
  xcdr1Be,

  /// Any non-classic-CDR representation id — not decodable here.
  unsupported,
}

/// A plain-Dart reader over a ROS `rmw_zenoh` CDR payload.
///
/// Parses the 4-byte encapsulation header into a [flavor], then reads
/// primitives honoring that flavor's endianness. Alignment is performed by a
/// computed `align` seek — pad bytes are never interpreted as data. The CDR
/// alignment origin is the post-header position, so the 4 header bytes are not
/// counted when computing pad.
class CdrReader {
  /// Parses the encapsulation header of `buffer` and positions the cursor at
  /// the post-header origin (offset 4).
  CdrReader(this._buffer)
    : _data = ByteData.sublistView(_buffer),
      flavor = _parseFlavor(_buffer) {
    _offset = _headerSize;
  }

  static const int _headerSize = 4;

  final Uint8List _buffer;
  final ByteData _data;

  /// The encapsulation flavor parsed from the header.
  final CdrFlavor flavor;

  late int _offset;

  /// The current absolute read cursor (including the 4-byte header).
  int get offset => _offset;

  Endian get _endian =>
      flavor == CdrFlavor.xcdr1Be ? Endian.big : Endian.little;

  static CdrFlavor _parseFlavor(Uint8List buffer) {
    if (buffer.length < _headerSize) return CdrFlavor.unsupported;
    final representationId = (buffer[0] << 8) | buffer[1];
    switch (representationId) {
      case 0x0000:
        return CdrFlavor.xcdr1Be;
      case 0x0001:
        return CdrFlavor.xcdr1Le;
      default:
        return CdrFlavor.unsupported;
    }
  }

  /// Seeks the cursor to the next [n]-aligned offset, computing the pad from
  /// the post-header origin. Pad bytes are skipped, never read.
  void align(int n) {
    final fromOrigin = _offset - _headerSize;
    final pad = (n - (fromOrigin % n)) % n;
    _offset += pad;
  }

  /// Reads a 32-bit unsigned integer at the current cursor.
  int readUint32() {
    final value = _data.getUint32(_offset, _endian);
    _offset += 4;
    return value;
  }

  /// Reads a 32-bit signed integer at the current cursor.
  int readInt32() {
    final value = _data.getInt32(_offset, _endian);
    _offset += 4;
    return value;
  }

  /// Reads a 64-bit IEEE-754 double at the current cursor.
  double readFloat64() {
    final value = _data.getFloat64(_offset, _endian);
    _offset += 8;
    return value;
  }

  /// Reads a CDR string: a `uint32` length (including the trailing null)
  /// followed by that many bytes. Returns the text without the trailing null.
  ///
  /// Throws a [RangeError] if the declared length runs past the buffer end —
  /// the bounded-`len` guard that keeps a malformed length from reading past
  /// the buffer. When [allowMalformed] is `true`, invalid UTF-8 byte sequences
  /// are replaced with the Unicode replacement character instead of throwing a
  /// [FormatException]; valid UTF-8 decodes identically either way.
  String readString({bool allowMalformed = false}) {
    final len = readUint32();
    if (len < 0 || _offset + len > _buffer.length) {
      throw RangeError(
        'CDR string length $len exceeds remaining ${_buffer.length - _offset} '
        'bytes',
      );
    }
    // The declared length includes the trailing null; exclude it from output.
    final contentLen = len > 0 ? len - 1 : 0;
    final bytes = _buffer.sublist(_offset, _offset + contentLen);
    _offset += len;
    return utf8.decode(bytes, allowMalformed: allowMalformed);
  }
}
