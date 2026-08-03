import 'dart:typed_data';

import 'package:zenoh_dart/zenoh.dart';

/// The single `package:zenoh_dart` boundary for the app — pure transport.
///
/// Connects to the robot's Zenoh router as a CLIENT. It owns no keys, no
/// serialization, and no domain types: every public signature exposes only
/// plain Dart, so the layers above this stay FFI-free and unit-testable
/// without zenoh.
///
/// Slice 0 seeds only the connection lifecycle (`connect`/`isConnected`/
/// `dispose`); the direct read/write seam (`subscribe` +
/// `publishWithAttachment`) is added test-first in Slice 7.
class ZenohService {
  /// Creates the service, initialising zenoh logging once per process.
  ZenohService() {
    if (!_logInitialised) {
      Zenoh.initLog('error');
      _logInitialised = true;
    }
  }

  /// Guards [Zenoh.initLog] so repeated construction does not re-init.
  static bool _logInitialised = false;

  Session? _session;

  /// Subscribers declared via [subscribe], retained so [dispose] can undeclare
  /// them — session close alone does NOT undeclare (confirmed required).
  final List<Subscriber> _subscribers = <Subscriber>[];

  /// Whether a zenoh session is currently open.
  bool get isConnected => _session != null;

  /// Opens a CLIENT session that connects to [endpoint] (e.g.
  /// `tcp/127.0.0.1:7447`).
  ///
  /// `Session.open` is synchronous in the binding, so this is sync. If already
  /// connected, this is a no-op.
  void connect(String endpoint) {
    if (_session != null) return;

    final config = Config()
      ..insertJson5('mode', '"client"')
      ..insertJson5('connect/endpoints', '["$endpoint"]');

    _session = Session.open(config: config);
  }

  /// Subscribes to [keyExpr], surfacing each received payload as plain Dart
  /// bytes ([Uint8List]) — no zenoh [Sample]/[ZBytes] type leaks past the
  /// service. The created [Subscriber] is retained and undeclared on
  /// [dispose].
  ///
  /// Throws [StateError] if not connected.
  Stream<Uint8List> subscribe(String keyExpr) {
    final session = _session;
    if (session == null) {
      throw StateError('Not connected: call connect() before subscribe().');
    }
    final subscriber = session.declareSubscriber(keyExpr);
    _subscribers.add(subscriber);
    return subscriber.stream.map((sample) => sample.payloadBytes);
  }

  /// Publishes [bytes] on [keyExpr] with the 33-byte rmw_zenoh attachment
  /// minted in-service via [ZSerializer]: `int64 seq` + `int64 sourceTimestamp`
  /// + a 16-byte [gid] sequence (varint length 0x10 + raw bytes). The node
  /// identity ([seq]/[sourceTimestamp]/[gid]) flows in as plain Dart — it is
  /// owned upstream — so the no-leak boundary holds.
  ///
  /// Throws [StateError] if not connected.
  void publishWithAttachment(
    String keyExpr,
    Uint8List bytes, {
    required int seq,
    required int sourceTimestamp,
    required Uint8List gid,
  }) {
    final session = _session;
    if (session == null) {
      throw StateError(
        'Not connected: call connect() before publishWithAttachment().',
      );
    }
    final serializer = ZSerializer()
      ..serializeInt64(seq)
      ..serializeInt64(sourceTimestamp)
      ..serializeSequenceLength(gid.length);
    gid.forEach(serializer.serializeUint8);
    session.putBytes(
      keyExpr,
      ZBytes.fromUint8List(bytes),
      attachment: serializer.finish(),
    );
  }

  /// Closes the session, undeclares any retained subscribers, and releases
  /// resources. Idempotent — a second call is a no-op and does not throw.
  void dispose() {
    for (final subscriber in _subscribers) {
      subscriber.close();
    }
    _subscribers.clear();
    _session?.close();
    _session = null;
  }
}
