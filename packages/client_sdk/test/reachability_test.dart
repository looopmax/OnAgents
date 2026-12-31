import 'dart:async';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';

typedef _Handler = FutureOr<Reply> Function(Command command, int checkIndex);

class _FakeTransport implements LocalTransport {
  _FakeTransport(this.handler);

  final _Handler handler;
  final commands = <Command>[];
  int _checkCount = 0;

  @override
  Future<void> start() async {}

  @override
  Future<Reply> request(Command command) {
    commands.add(command);
    final check =
        command.deviceName.action == DeviceNameAction.CHECK_DEVICE_NAME;
    final checkIndex = check ? _checkCount++ : -1;
    final result = handler(command, checkIndex);
    return result is Future<Reply> ? result : Future<Reply>.value(result);
  }
}

Reply _state(
  Command command,
  DeviceNameState state, {
  String name = '',
  int revision = 0,
}) {
  final op = command.deviceName;
  final check = op.action == DeviceNameAction.CHECK_DEVICE_NAME;
  return Reply(
    version: protocolVersion,
    deviceName: DeviceNameResult(
      deviceId: op.deviceId,
      requestId: check ? op.requestId : command.commandId,
      state: state,
      name: name,
      revision: revision,
    ),
  );
}

Reply _ready(Command command, [String name = '书房']) =>
    _state(command, DeviceNameState.NAME_READY, name: name, revision: 7);

Reply _offlineError(Command command) =>
    Reply(version: protocolVersion, error: '请等待两台设备恢复连接后再试。');

void _expectReadOnlyCommands(
  List<Command> commands, {
  String expectedOwner = 'owner',
}) {
  expect(commands, isNotEmpty);
  expect(
    commands.first.deviceName.action,
    DeviceNameAction.REQUEST_DEVICE_NAME,
  );
  for (final command in commands) {
    expect(command.operation, Operation.DEVICE_NAME);
    expect(command.operation, isNot(Operation.SYNC));
    expect(command.operation, isNot(Operation.INSPECT_HOST));
    expect(command.deviceName.owner, expectedOwner);
    expect(command.deviceName.name, isEmpty);
    expect(command.deviceName.revision, 0);
    expect(command.deviceName.action, isNot(DeviceNameAction.SET_DEVICE_NAME));
    expect(
      command.deviceName.action,
      anyOf(
        DeviceNameAction.REQUEST_DEVICE_NAME,
        DeviceNameAction.CHECK_DEVICE_NAME,
      ),
    );
    expect(command.commandId, isNot(command.deviceName.requestId));
  }
  expect(
    commands.where(
      (c) => c.deviceName.action == DeviceNameAction.REQUEST_DEVICE_NAME,
    ),
    hasLength(1),
  );
}

void main() {
  final peer = AccountDevice(id: 'peer-1', hostId: 'a' * 64);

  test(
    'REQUEST pending, two CHECK pending, then CHECK NAME_READY is reachable and read-only',
    () async {
      const peerName = '客厅秘密称呼';
      final transport = _FakeTransport((command, checkIndex) {
        if (checkIndex < 2) {
          return _state(command, DeviceNameState.NAME_PENDING);
        }
        return _ready(command, peerName);
      });
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(seconds: 5),
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.reachable);
      expect(result.peerReturnedProfile, isTrue);
      final initialId = transport.commands.first.commandId;
      expect(result.requestId, initialId);
      expect(result.elapsed, greaterThanOrEqualTo(Duration.zero));
      expect(result.elapsed, lessThan(const Duration(seconds: 5)));
      _expectReadOnlyCommands(transport.commands);
      expect(transport.commands.map((c) => c.deviceName.action), [
        DeviceNameAction.REQUEST_DEVICE_NAME,
        DeviceNameAction.CHECK_DEVICE_NAME,
        DeviceNameAction.CHECK_DEVICE_NAME,
        DeviceNameAction.CHECK_DEVICE_NAME,
      ]);
      expect(
        transport.commands.map((c) => c.commandId).toSet(),
        hasLength(transport.commands.length),
      );
      for (final check in transport.commands.skip(1)) {
        expect(check.deviceName.requestId, initialId);
        expect(check.commandId, isNot(initialId));
      }
      expect(result.toString(), isNot(contains(peerName)));
      expect(result.requestId, isNot(contains(peerName)));
    },
  );

  test(
    'NAME_UNAVAILABLE via CHECK is reachable without peer profile',
    () async {
      final transport = _FakeTransport(
        (command, checkIndex) => checkIndex < 0
            ? _state(command, DeviceNameState.NAME_PENDING)
            : _state(command, DeviceNameState.NAME_UNAVAILABLE),
      );
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.reachable);
      expect(result.peerReturnedProfile, isFalse);
      expect(result.requestId, transport.commands.first.commandId);
      _expectReadOnlyCommands(transport.commands);
      expect(transport.commands, hasLength(2));
    },
  );

  test(
    'synchronous initial NAME_UNAVAILABLE or NAME_READY is reachable without polling',
    () async {
      for (final state in [
        DeviceNameState.NAME_UNAVAILABLE,
        DeviceNameState.NAME_READY,
      ]) {
        final transport = _FakeTransport(
          (command, checkIndex) => state == DeviceNameState.NAME_READY
              ? _ready(command)
              : _state(command, state),
        );
        final probe = DeviceReachabilityProbe(
          transport,
          'owner',
          pollInterval: const Duration(milliseconds: 50),
        );

        final result = await probe.check(peer);

        expect(result.outcome, DeviceProbeOutcome.reachable);
        expect(result.peerReturnedProfile, state == DeviceNameState.NAME_READY);
        expect(result.requestId, transport.commands.single.commandId);
        _expectReadOnlyCommands(transport.commands);
      }
    },
  );

  test(
    'NAME_CONFLICT proves round-trip and maps peerReturnedProfile true',
    () async {
      final transport = _FakeTransport(
        (command, checkIndex) => checkIndex < 0
            ? _state(command, DeviceNameState.NAME_PENDING)
            : _state(
                command,
                DeviceNameState.NAME_CONFLICT,
                name: '冲突名称',
                revision: 3,
              ),
      );
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.reachable);
      expect(result.peerReturnedProfile, isTrue);
      _expectReadOnlyCommands(transport.commands);
    },
  );

  test(
    'initial reply.error offline message yields unavailableRoute with one command and no polling',
    () async {
      final transport = _FakeTransport(
        (command, checkIndex) => _offlineError(command),
      );
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.unavailableRoute);
      expect(result.peerReturnedProfile, isFalse);
      expect(transport.commands, hasLength(1));
      expect(
        transport.commands.single.deviceName.action,
        DeviceNameAction.REQUEST_DEVICE_NAME,
      );
      expect(transport.commands.single.operation, Operation.DEVICE_NAME);
    },
  );

  test(
    'transient CHECK DeviceNameFailure, transport throw and TimeoutException still reach NAME_READY',
    () async {
      final transport = _FakeTransport((command, checkIndex) {
        switch (checkIndex) {
          case -1:
            return _state(command, DeviceNameState.NAME_PENDING);
          case 0:
            return _offlineError(command);
          case 1:
            throw StateError('transport dipped');
          case 2:
            throw TimeoutException('local receipt slow');
          default:
            return _ready(command);
        }
      });
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(seconds: 5),
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.reachable);
      expect(result.peerReturnedProfile, isTrue);
      expect(result.requestId, transport.commands.first.commandId);
      _expectReadOnlyCommands(transport.commands);
      final checks = transport.commands.where(
        (c) => c.deviceName.action == DeviceNameAction.CHECK_DEVICE_NAME,
      );
      expect(checks, hasLength(4));
      for (final check in checks) {
        expect(check.deviceName.requestId, result.requestId);
        expect(check.commandId, isNot(check.deviceName.requestId));
      }
    },
  );

  test(
    'always pending times out with shared requestId, no extra REQUEST and bounded elapsed',
    () async {
      final transport = _FakeTransport(
        (command, checkIndex) => _state(command, DeviceNameState.NAME_PENDING),
      );
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(milliseconds: 70),
        pollInterval: const Duration(milliseconds: 10),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.timeout);
      expect(result.peerReturnedProfile, isFalse);
      expect(result.elapsed, lessThan(const Duration(seconds: 1)));
      _expectReadOnlyCommands(transport.commands);
      expect(result.requestId, transport.commands.first.commandId);
      final checks = transport.commands.where(
        (c) => c.deviceName.action == DeviceNameAction.CHECK_DEVICE_NAME,
      );
      expect(checks, isNotEmpty);
      for (final check in checks) {
        expect(check.deviceName.requestId, result.requestId);
        expect(check.commandId, isNot(result.requestId));
      }
    },
  );

  test(
    'synchronously throwing CHECK transport terminates at timeout without busy spinning',
    () async {
      final transport = _FakeTransport((command, checkIndex) {
        if (checkIndex < 0) {
          return _state(command, DeviceNameState.NAME_PENDING);
        }
        throw StateError('synchronous CHECK failure');
      });
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(milliseconds: 60),
        pollInterval: const Duration(milliseconds: 10),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.timeout);
      expect(result.elapsed, lessThan(const Duration(seconds: 1)));
      expect(result.requestId, transport.commands.first.commandId);
      _expectReadOnlyCommands(transport.commands);
      final checks = transport.commands.where(
        (c) => c.deviceName.action == DeviceNameAction.CHECK_DEVICE_NAME,
      );
      expect(checks.length, lessThan(20));
    },
  );

  test(
    'hung CHECK future is bounded by remaining timeout and loop exits',
    () async {
      final never = Completer<Reply>();
      final transport = _FakeTransport((command, checkIndex) {
        if (checkIndex < 0) {
          return _state(command, DeviceNameState.NAME_PENDING);
        }
        return never.future;
      });
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(milliseconds: 60),
        pollInterval: const Duration(milliseconds: 10),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.timeout);
      expect(result.elapsed, lessThan(const Duration(seconds: 1)));
      expect(transport.commands, hasLength(2));
      _expectReadOnlyCommands(transport.commands);
    },
  );

  test(
    'initial REQUEST timeout returns timeout with empty requestId and no CHECKs',
    () async {
      final never = Completer<Reply>();
      final transport = _FakeTransport((command, checkIndex) => never.future);
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(milliseconds: 40),
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.timeout);
      expect(result.requestId, isEmpty);
      expect(transport.commands, hasLength(1));
      _expectReadOnlyCommands(transport.commands);
    },
  );

  test(
    'initial non-DeviceNameFailure transport exception maps to failed',
    () async {
      final transport = _FakeTransport((command, checkIndex) {
        throw StateError('ipc pipe broken');
      });
      final probe = DeviceReachabilityProbe(transport, 'owner');

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.failed);
      expect(result.peerReturnedProfile, isFalse);
      expect(transport.commands, hasLength(1));
    },
  );

  test('NAME_EXPIRED on initial REQUEST or CHECK maps to timeout', () async {
    final initialExpired = _FakeTransport(
      (command, checkIndex) => _state(command, DeviceNameState.NAME_EXPIRED),
    );
    final probe1 = DeviceReachabilityProbe(
      initialExpired,
      'owner',
      pollInterval: const Duration(milliseconds: 5),
    );
    final result1 = await probe1.check(peer);
    expect(result1.outcome, DeviceProbeOutcome.timeout);
    expect(initialExpired.commands, hasLength(1));

    final pollExpired = _FakeTransport(
      (command, checkIndex) => checkIndex < 0
          ? _state(command, DeviceNameState.NAME_PENDING)
          : _state(command, DeviceNameState.NAME_EXPIRED),
    );
    final probe2 = DeviceReachabilityProbe(
      pollExpired,
      'owner',
      pollInterval: const Duration(milliseconds: 5),
    );
    final result2 = await probe2.check(peer);
    expect(result2.outcome, DeviceProbeOutcome.timeout);
    expect(result2.requestId, pollExpired.commands.first.commandId);
    _expectReadOnlyCommands(pollExpired.commands);
    expect(pollExpired.commands, hasLength(2));
  });

  test(
    'invalid local or target parameters return unavailableRoute with zero commands and zero elapsed',
    () async {
      final cases =
          <
            ({
              String owner,
              AccountDevice peer,
              String localDeviceId,
              Duration timeout,
            })
          >[
            (
              owner: 'owner',
              peer: AccountDevice(id: 'peer-1', hostId: 'not-hex'),
              localDeviceId: '',
              timeout: const Duration(seconds: 1),
            ),
            (
              owner: 'owner',
              peer: AccountDevice(id: 'peer-1', hostId: 'A' * 64),
              localDeviceId: '',
              timeout: const Duration(seconds: 1),
            ),
            (
              owner: 'owner',
              peer: AccountDevice(id: 'peer-1', hostId: ''),
              localDeviceId: '',
              timeout: const Duration(seconds: 1),
            ),
            (
              owner: 'owner',
              peer: AccountDevice(id: 'self-id', hostId: 'b' * 64),
              localDeviceId: 'self-id',
              timeout: const Duration(seconds: 1),
            ),
            (
              owner: '',
              peer: peer,
              localDeviceId: '',
              timeout: const Duration(seconds: 1),
            ),
            (
              owner: 'owner',
              peer: AccountDevice(id: '', hostId: 'b' * 64),
              localDeviceId: '',
              timeout: const Duration(seconds: 1),
            ),
            (
              owner: 'owner',
              peer: peer,
              localDeviceId: '',
              timeout: Duration.zero,
            ),
            (
              owner: 'owner',
              peer: peer,
              localDeviceId: '',
              timeout: const Duration(milliseconds: -1),
            ),
          ];

      for (final c in cases) {
        final transport = _FakeTransport(
          (command, checkIndex) => _ready(command),
        );
        final probe = DeviceReachabilityProbe(
          transport,
          c.owner,
          localDeviceId: c.localDeviceId,
          timeout: c.timeout,
        );

        final result = await probe.check(c.peer);

        expect(result.outcome, DeviceProbeOutcome.unavailableRoute);
        expect(result.elapsed, Duration.zero);
        expect(result.requestId, isEmpty);
        expect(result.peerReturnedProfile, isFalse);
        expect(transport.commands, isEmpty);
      }
    },
  );

  test('different non-empty localDeviceId is allowed', () async {
    final transport = _FakeTransport((command, checkIndex) => _ready(command));
    final probe = DeviceReachabilityProbe(
      transport,
      'owner',
      localDeviceId: 'local-self-id',
      timeout: const Duration(seconds: 1),
    );

    final result = await probe.check(peer);

    expect(result.outcome, DeviceProbeOutcome.reachable);
    expect(transport.commands, hasLength(1));
  });

  test(
    'cancellation flips true after first CHECK stops further requests at recorded count',
    () async {
      var cancelled = false;
      var countAtCancel = -1;
      late final _FakeTransport transport;
      transport = _FakeTransport((command, checkIndex) {
        if (checkIndex == 0 && !cancelled) {
          cancelled = true;
          countAtCancel = transport.commands.length;
        }
        return _state(command, DeviceNameState.NAME_PENDING);
      });
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(seconds: 5),
        pollInterval: const Duration(milliseconds: 5),
      );

      final result = await probe.check(peer, isCancelled: () => cancelled);

      expect(result.outcome, DeviceProbeOutcome.cancelled);
      expect(countAtCancel, 2);
      expect(transport.commands.length, countAtCancel);
      _expectReadOnlyCommands(transport.commands);
    },
  );

  test(
    'cancellation during poll delay is observed after delay before CHECK',
    () async {
      var cancelled = false;
      final transport = _FakeTransport(
        (command, checkIndex) => _state(command, DeviceNameState.NAME_PENDING),
      );
      final probe = DeviceReachabilityProbe(
        transport,
        'owner',
        timeout: const Duration(seconds: 5),
        pollInterval: const Duration(milliseconds: 80),
      );
      final timer = Timer(const Duration(milliseconds: 10), () {
        cancelled = true;
      });

      final result = await probe.check(peer, isCancelled: () => cancelled);
      timer.cancel();

      expect(result.outcome, DeviceProbeOutcome.cancelled);
      expect(transport.commands, hasLength(1));
      expect(
        transport.commands.single.deviceName.action,
        DeviceNameAction.REQUEST_DEVICE_NAME,
      );
    },
  );

  test(
    'already cancelled at start or right after initial REQUEST sends no further commands',
    () async {
      final transport1 = _FakeTransport(
        (command, checkIndex) => _ready(command),
      );
      final probe1 = DeviceReachabilityProbe(transport1, 'owner');
      final result1 = await probe1.check(peer, isCancelled: () => true);
      expect(result1.outcome, DeviceProbeOutcome.cancelled);
      expect(transport1.commands, isEmpty);

      final transport2 = _FakeTransport(
        (command, checkIndex) => _state(command, DeviceNameState.NAME_PENDING),
      );
      final probe2 = DeviceReachabilityProbe(
        transport2,
        'owner',
        pollInterval: const Duration(milliseconds: 10),
      );
      final result2 = await probe2.check(
        peer,
        isCancelled: () => transport2.commands.isNotEmpty,
      );
      expect(result2.outcome, DeviceProbeOutcome.cancelled);
      expect(transport2.commands, hasLength(1));
      _expectReadOnlyCommands(transport2.commands);
    },
  );

  test('peer name is never exposed anywhere on DeviceProbeResult', () async {
    const secretName = '绝不外泄的昵称-Zx91';
    for (final state in [
      DeviceNameState.NAME_READY,
      DeviceNameState.NAME_CONFLICT,
    ]) {
      final transport = _FakeTransport(
        (command, checkIndex) =>
            _state(command, state, name: secretName, revision: 11),
      );
      final probe = DeviceReachabilityProbe(transport, 'owner');

      final result = await probe.check(peer);

      expect(result.outcome, DeviceProbeOutcome.reachable);
      expect(result.peerReturnedProfile, isTrue);
      expect(result.requestId, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(result.requestId, isNot(contains(secretName)));
      expect(result.toString(), isNot(contains(secretName)));
    }
  });
}
