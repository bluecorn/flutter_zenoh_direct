import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zenoh_direct/data/services/zenoh_service.dart';
import 'package:zenoh_dart/zenoh.dart';

/// Real two-session zenoh integration for [ZenohService]'s DIRECT seam
/// (Slice 7): `subscribe(keyExpr) → Stream<Uint8List>` and
/// `publishWithAttachment(keyExpr, bytes, {seq, ts, gid})`.
///
/// App-1 inverted two-session pattern: an in-test PEER listens on a unique
/// local port (`tcp/127.0.0.1:19450` — NOT 7447, NOT App 1's 19448/19449);
/// the [ZenohService] under test connects as a CLIENT. A ~1 s link delay is
/// allowed before publishing (a bare put before the link is up is dropped).
/// Teardown is idempotent.
void main() {
  const endpoint = 'tcp/127.0.0.1:19450';
  const key = 'px100/cmd/test';

  group('ZenohService direct seam (real zenoh)', () {
    late Session peer;
    late ZenohService service;

    setUp(() {
      Zenoh.initLog('error');
      final cfg = Config()
        ..insertJson5('mode', '"peer"')
        ..insertJson5('listen/endpoints', '["$endpoint"]');
      peer = Session.open(config: cfg);
      service = ZenohService();
    });

    tearDown(() {
      // Idempotent: each dispose/close is a no-op the second time.
      service.dispose();
      peer.close();
    });

    /// The 33-byte rmw_zenoh attachment expected for [seq]/[ts]/[gid]:
    /// int64 seq (8 LE) + int64 ts (8 LE) + 0x10 (varint seq-length 16) + gid.
    Uint8List le64(int v) =>
        (ByteData(8)..setInt64(0, v, Endian.little)).buffer.asUint8List();

    Uint8List expectedAttachment(int seq, int ts, Uint8List gid) {
      return (BytesBuilder()
            ..add(le64(seq))
            ..add(le64(ts))
            ..addByte(0x10)
            ..add(gid))
          .toBytes();
    }

    test(
      'T1 — subscribe surfaces published payload bytes as plain Dart',
      () async {
        // Non-trivial bytes (interior NUL + high byte) to prove no
        // re-encoding; the service must surface raw Uint8List, no Sample leak.
        final payload = Uint8List.fromList([0x00, 0x01, 0xfe, 0x7f]);

        service.connect(endpoint);
        // subscribe's return type IS Stream<Uint8List> — plain Dart, no leak.
        final stream = service.subscribe(key);

        final received = stream
            .take(1)
            .toList()
            .timeout(
              const Duration(seconds: 5),
            );
        await Future<void>.delayed(const Duration(seconds: 1));
        peer.putBytes(key, ZBytes.fromUint8List(payload));

        final got = await received;
        expect(got.single, payload);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'T2 — publishWithAttachment mints the byte-exact 33-byte attachment',
      () async {
        const seq = 1;
        // A distinctive ts spanning several non-zero bytes (exact in JS too).
        const ts = 0x0000123456abcdef;
        final gid = Uint8List.fromList(
          List<int>.generate(16, (i) => 0xa0 + i),
        );
        final cdr = Uint8List.fromList([0x00, 0x01, 0x00, 0x00, 0xde, 0xad]);

        final capturedAttachment = Completer<Uint8List?>();
        final sub = peer.declareSubscriber(key);
        final listen = sub.stream.listen((sample) {
          if (!capturedAttachment.isCompleted) {
            capturedAttachment.complete(sample.attachmentBytes);
          }
        });

        service.connect(endpoint);
        await Future<void>.delayed(const Duration(seconds: 1));
        service.publishWithAttachment(
          key,
          cdr,
          seq: seq,
          sourceTimestamp: ts,
          gid: gid,
        );

        final att = await capturedAttachment.future.timeout(
          const Duration(seconds: 5),
        );
        expect(att, isNotNull);
        expect(att, expectedAttachment(seq, ts, gid));
        expect(att, hasLength(33));

        await listen.cancel();
        sub.close();
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'T3 — dispose closes the subscriber (undeclare), idempotently',
      () async {
        // Establish a subscription, then dispose.
        service
          ..connect(endpoint)
          ..subscribe(key);
        await Future<void>.delayed(const Duration(seconds: 1));

        expect(service.dispose, returnsNormally);
        expect(service.isConnected, isFalse);
        // Second dispose is a no-op and must not throw.
        expect(service.dispose, returnsNormally);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'T4 (edge) — publishWithAttachment before connect throws StateError',
      () {
        expect(
          () => service.publishWithAttachment(
            key,
            Uint8List.fromList([0x01]),
            seq: 1,
            sourceTimestamp: 0,
            gid: Uint8List(16),
          ),
          throwsStateError,
        );
        expect(service.isConnected, isFalse);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test(
      'T5 (edge) — subscribe before connect throws StateError',
      () {
        expect(() => service.subscribe(key), throwsStateError);
        expect(service.isConnected, isFalse);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  });
}
