import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_zenoh_direct/data/models/gripper_xyz.dart';
import 'package:flutter_zenoh_direct/providers/providers.dart';

/// The live gripper `(x, y, z)` Cartesian readout plus a freshness/staleness
/// indicator (R8).
///
/// Watches [gripperTelemetryProvider] (an [AsyncValue] that HOLDS its last data
/// when the stream goes quiet) and renders the held-last value. A [Timer],
/// reset on every sample and on connect, fires after the injected
/// [freshnessTimeoutProvider]; when it does, a staleness warning is shown that
/// names BOTH causes — a stale `type_hash` (re-capture needed) and a
/// router-unreachable path (the docker-bridge-per-network caveat) — so a
/// stopped stream never freezes silently.
class GripperReadout extends ConsumerStatefulWidget {
  /// Creates a [GripperReadout].
  const GripperReadout({super.key});

  @override
  ConsumerState<GripperReadout> createState() => _GripperReadoutState();
}

class _GripperReadoutState extends ConsumerState<GripperReadout> {
  Timer? _freshnessTimer;
  bool _stale = false;

  /// (Re)starts the freshness countdown; an arriving sample clears any
  /// staleness and arms a fresh timer from the injected timeout.
  void _resetFreshness() {
    _freshnessTimer?.cancel();
    if (_stale) {
      setState(() => _stale = false);
    }
    final timeout = ref.read(freshnessTimeoutProvider);
    _freshnessTimer = Timer(timeout, () {
      if (mounted) {
        setState(() => _stale = true);
      }
    });
  }

  @override
  void initState() {
    super.initState();
    // Arm the timer after first build so the injected timeout is available.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _resetFreshness();
      }
    });
  }

  @override
  void dispose() {
    _freshnessTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Reset freshness whenever a NEW sample arrives (AsyncData re-emits).
    ref.listen(gripperTelemetryProvider, (previous, next) {
      if (next is AsyncData<GripperXyz>) {
        _resetFreshness();
      }
    });

    final telemetry = ref.watch(gripperTelemetryProvider);
    final xyz = telemetry.asData?.value;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          xyz == null ? 'Gripper: —' : _formatXyz(xyz),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
        if (_stale) ...[
          const SizedBox(height: 8),
          const Text(
            'No telemetry — the stream is stale. Check for a stale '
            'type_hash (re-capture the keys) or a router-unreachable path '
            '(the docker-bridge-per-network caveat).',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.orange),
          ),
        ],
      ],
    );
  }

  String _formatXyz(GripperXyz xyz) {
    String f(double v) => v.toStringAsFixed(4);
    return 'Gripper (m): x=${f(xyz.x)}  y=${f(xyz.y)}  z=${f(xyz.z)}';
  }
}
