import 'dart:async';

import 'device_naming.dart';
import 'generated/local.pb.dart';
import 'transport.dart';

enum DeviceProbeOutcome {
  reachable,
  timeout,
  unavailableRoute,
  failed,
  cancelled,
}

class DeviceProbeResult {
  const DeviceProbeResult({
    required this.outcome,
    required this.elapsed,
    this.requestId = '',
    this.peerReturnedProfile = false,
  });

  final DeviceProbeOutcome outcome;
  final Duration elapsed;
  final String requestId;
  final bool peerReturnedProfile;
}

/// Read-only live-channel probe. REQUEST_DEVICE_NAME asks the peer for its
/// current profile and CHECK_DEVICE_NAME reads the local receipt only, so a
/// probe never renames either device and never exposes the peer's name.
class DeviceReachabilityProbe {
  DeviceReachabilityProbe(
    this.transport,
    this.owner, {
    this.localDeviceId = '',
    this.timeout = const Duration(seconds: 20),
    this.pollInterval = const Duration(milliseconds: 500),
    this.readElapsed,
  });

  final LocalTransport transport;
  final String owner;
  final String localDeviceId;
  final Duration timeout;
  final Duration pollInterval;

  /// Optional monotonic clock for deterministic tests; read once at start and
  /// subtracted per call. Defaults to a monotonic [Stopwatch].
  final Duration Function()? readElapsed;

  Future<DeviceProbeResult> check(
    AccountDevice peer, {
    bool Function()? isCancelled,
  }) async {
    if (owner.isEmpty ||
        peer.id.isEmpty ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(peer.hostId) ||
        (localDeviceId.isNotEmpty && peer.id == localDeviceId) ||
        timeout <= Duration.zero) {
      return const DeviceProbeResult(
        outcome: DeviceProbeOutcome.unavailableRoute,
        elapsed: Duration.zero,
      );
    }

    final stopwatch = Stopwatch()..start();
    final clockStart = readElapsed?.call();
    Duration elapsed() =>
        clockStart != null ? readElapsed!() - clockStart : stopwatch.elapsed;
    if (isCancelled?.call() == true) {
      return DeviceProbeResult(
        outcome: DeviceProbeOutcome.cancelled,
        elapsed: elapsed(),
      );
    }

    final client = DeviceNaming(transport, owner);
    DeviceNameResult? initial;
    DeviceProbeOutcome? initialFailure;
    try {
      initial = await client
          .perform(peer, DeviceNameAction.REQUEST_DEVICE_NAME)
          .timeout(timeout);
    } on TimeoutException {
      initialFailure = DeviceProbeOutcome.timeout;
    } on DeviceNameFailure {
      initialFailure = DeviceProbeOutcome.unavailableRoute;
    } on Object {
      initialFailure = DeviceProbeOutcome.failed;
    }

    if (isCancelled?.call() == true) {
      return DeviceProbeResult(
        outcome: DeviceProbeOutcome.cancelled,
        elapsed: elapsed(),
      );
    }
    if (initialFailure != null || initial == null) {
      return DeviceProbeResult(
        outcome: initialFailure ?? DeviceProbeOutcome.failed,
        elapsed: elapsed(),
      );
    }

    final requestId = initial.requestId;
    var state = initial.state;
    while (state == DeviceNameState.NAME_PENDING) {
      if (isCancelled?.call() == true) {
        return DeviceProbeResult(
          outcome: DeviceProbeOutcome.cancelled,
          elapsed: elapsed(),
          requestId: requestId,
        );
      }
      var remaining = timeout - elapsed();
      if (remaining <= Duration.zero) {
        break;
      }
      var delay = pollInterval < remaining ? pollInterval : remaining;
      if (delay < Duration.zero) {
        delay = Duration.zero;
      }
      await Future<void>.delayed(delay);
      if (isCancelled?.call() == true) {
        return DeviceProbeResult(
          outcome: DeviceProbeOutcome.cancelled,
          elapsed: elapsed(),
          requestId: requestId,
        );
      }
      remaining = timeout - elapsed();
      if (remaining <= Duration.zero) {
        break;
      }
      try {
        final checked = await client
            .perform(
              peer,
              DeviceNameAction.CHECK_DEVICE_NAME,
              requestId: requestId,
            )
            .timeout(remaining);
        if (isCancelled?.call() == true) {
          return DeviceProbeResult(
            outcome: DeviceProbeOutcome.cancelled,
            elapsed: elapsed(),
            requestId: requestId,
          );
        }
        state = checked.state;
      } on Object {
        continue;
      }
    }

    if (isCancelled?.call() == true) {
      return DeviceProbeResult(
        outcome: DeviceProbeOutcome.cancelled,
        elapsed: elapsed(),
        requestId: requestId,
      );
    }
    if (state == DeviceNameState.NAME_READY ||
        state == DeviceNameState.NAME_CONFLICT) {
      return DeviceProbeResult(
        outcome: DeviceProbeOutcome.reachable,
        elapsed: elapsed(),
        requestId: requestId,
        peerReturnedProfile: true,
      );
    }
    if (state == DeviceNameState.NAME_UNAVAILABLE) {
      return DeviceProbeResult(
        outcome: DeviceProbeOutcome.reachable,
        elapsed: elapsed(),
        requestId: requestId,
        peerReturnedProfile: false,
      );
    }
    return DeviceProbeResult(
      outcome: DeviceProbeOutcome.timeout,
      elapsed: elapsed(),
      requestId: requestId,
    );
  }
}
