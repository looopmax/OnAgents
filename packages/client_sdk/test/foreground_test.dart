import 'dart:async';
import 'dart:typed_data';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:test/test.dart';

Uint8List snapshot(String name) => Reply(
  version: protocolVersion,
  snapshot: Snapshot(member: Member(name: name)),
).writeToBuffer();

class _Host extends ForegroundTransport implements DeviceProfileChangeSource {
  final calls = <Command>[];
  final profileChanges = StreamController<DeviceProfile>.broadcast(sync: true);
  int restarts = 0;
  int timeouts = 0;
  bool stopped = false;
  bool locked = false;
  bool inactive = false;
  Completer<Uint8List>? pending;
  Completer<void>? starting;

  @override
  Stream<DeviceProfile> get deviceProfileChanges => profileChanges.stream;

  void rename(DeviceProfile profile) => profileChanges.add(profile.deepCopy());

  @override
  Future<void> start() async {
    restarts++;
    if (locked) throw const WorkspaceUnavailable();
    stopped = false;
    await starting?.future;
  }

  @override
  Future<Uint8List> exchange(Uint8List body) async {
    final command = Command.fromBuffer(body);
    calls.add(command);
    final wait = pending;
    pending = null;
    if (timeouts > 0) {
      timeouts--;
      throw TimeoutException('binding');
    }
    if (inactive) throw const HarnessInactive();
    if (stopped) throw const HarnessStopped();
    if (locked) throw const WorkspaceUnavailable();
    if (command.operation == Operation.STOP_HOST) stopped = true;
    if (wait != null) return wait.future;
    if (stopped) {
      return Reply(version: protocolVersion, stopping: true).writeToBuffer();
    }
    return snapshot('前台 ${calls.length}');
  }
}

void main() {
  late _Host host;
  late LocalSession session;

  setUp(() {
    host = _Host();
    session = LocalSession(host);
  });
  tearDown(() async {
    session.dispose();
    await host.profileChanges.close();
  });

  test(
    'device profile events require matching install and newer revision',
    () async {
      await session.connect();
      session.view!.device = DeviceProfile(
        id: 'install-a',
        name: '旧名称',
        platform: 'iOS',
        revision: 7,
      );
      var notifications = 0;
      final subscription = session.changes.listen((_) => notifications++);

      host.rename(
        DeviceProfile(
          id: 'install-b',
          name: '其他安装',
          platform: 'iOS',
          revision: 8,
        ),
      );
      host.rename(
        DeviceProfile(
          id: 'install-a',
          name: '旧版本',
          platform: 'iOS',
          revision: 6,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(session.view!.device.name, '旧名称');
      expect(notifications, 0);

      host.rename(
        DeviceProfile(
          id: 'install-a',
          name: '新名称',
          platform: 'iOS',
          revision: 8,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(session.view!.device.name, '新名称');
      expect(session.view!.device.revision, 8);
      expect(notifications, 1);

      await subscription.cancel();
      session.dispose();
      host.rename(
        DeviceProfile(
          id: 'install-a',
          name: '销毁后不更新',
          platform: 'iOS',
          revision: 9,
        ),
      );
      expect(session.view!.device.name, '新名称');
    },
  );

  test('cold bind timeout retries a read, never a write or a launch', () async {
    host.timeouts = 1;
    await session.connect();
    expect(session.online, isTrue);
    host.timeouts = 1;
    expect(await session.submit(Operation.STOP_HOST), isFalse);
    expect(host.calls.map((c) => c.operation), [
      Operation.SYNC,
      Operation.SYNC,
      Operation.STOP_HOST,
    ]);
    expect(host.restarts, 0);
    expect(host.stopped, isFalse);
  });

  test('foreground bind retries are bounded and retire on pause', () async {
    host.timeouts = 9;
    await session.connect();
    expect(session.online || session.connecting, isFalse);
    expect(host.calls, hasLength(3));
    final retry = session.connect();
    await Future<void>.delayed(Duration.zero);
    session.pause();
    await retry;
    expect(host.calls, hasLength(4));
    host.timeouts = 0;
    await session.resume();
    expect(host.calls, hasLength(5));
    expect(host.restarts, 0);
    expect(session.online, isTrue);
  });

  test('only the visible generation can complete a connection', () async {
    final first = host.pending = Completer<Uint8List>();
    final abandoned = session.connect();
    session.pause();
    session.pause();
    await session.connect();
    expect(host.calls, hasLength(1));
    final second = host.pending = Completer<Uint8List>();
    final opening = session.resume();
    await session.resume();
    first.completeError(const FormatException());
    await abandoned;
    expect(session.connecting, isTrue);
    expect(session.error, isEmpty);
    second.complete(snapshot('新实例'));
    await opening;
    expect(session.view!.member.name, '新实例');
    expect(host.calls, hasLength(2));
    expect(host.restarts, 0);
  });

  test(
    'host features are independent of Flutter and foreground scheduling',
    () async {
      await session.connect();
      expect(
        session.supportsInference ||
            session.supportsModels ||
            session.supportsDiscovery,
        isFalse,
      );
      final update = host.pending = Completer<Uint8List>();
      final refresh = session.refresh();
      update.complete(
        Reply(
          version: protocolVersion,
          snapshot: Snapshot(
            capabilities: HostCapabilities(
              inference: true,
              nearbyDiscovery: true,
            ),
            model: Model(stage: InstallStage.READY),
          ),
        ).writeToBuffer(),
      );
      await refresh;
      expect(session.supportsInference && session.ready, isTrue);
      expect(session.supportsModels, isFalse);
      expect(session.supportsDiscovery, isTrue);
    },
  );

  test(
    'writer conflict never launches a second host or bypasses manual stop',
    () async {
      host.locked = true;
      await session.connect();
      expect(session.online, isFalse);
      expect(session.error, contains('工作区'));
      expect(host.restarts, 0);
      host.locked = false;
      await session.connect();
      expect(session.online, isTrue);
      await session.submit(Operation.STOP_HOST);
      host.locked = true;
      await session.connect(restart: true);
      expect(session.stopped, isTrue);
      expect(session.error, contains('工作区'));
      session.pause();
      await session.resume();
      expect(host.restarts, 1);
      host.locked = false;
      await session.connect(restart: true);
      expect(session.online, isTrue);
      expect(host.restarts, 2);
    },
  );

  test('a delayed refresh cannot overwrite a resumed workspace', () async {
    await session.connect();
    final old = host.pending = Completer<Uint8List>();
    final refreshing = session.refresh(page: 40);
    session.pause();
    await session.resume();
    old.complete(snapshot('过期'));
    await refreshing;
    expect(session.view!.member.name, '前台 3');
    expect(session.offset, 0);
    expect(session.online, isTrue);
  });

  test('pausing a write triggers only a read, never a replay', () async {
    await session.connect();
    final old = host.pending = Completer<Uint8List>();
    final saving = session.submit(
      Operation.SAVE_MEMBER,
      member: Member(name: '青禾'),
    );
    session.pause();
    expect(await session.submit(Operation.SAVE_MEMBER), isFalse);
    await session.resume();
    expect(session.error, contains('核对'));
    final current = host.pending = Completer<Uint8List>();
    final later = session.submit(
      Operation.SAVE_MEMBER,
      member: Member(name: '青山'),
    );
    old.complete(snapshot('青禾'));
    expect(await saving, isFalse);
    expect(session.sending, isTrue);
    expect(session.view!.member.name, '前台 3');
    current.complete(snapshot('青山'));
    expect(await later, isTrue);
    expect(session.view!.member.name, '青山');
    expect(host.calls.map((c) => c.operation), [
      Operation.SYNC,
      Operation.SAVE_MEMBER,
      Operation.SYNC,
      Operation.SAVE_MEMBER,
    ]);
    expect(host.calls[1].commandId, isNot(host.calls[3].commandId));
  });

  test(
    'user stop survives resume and replacement of the Dart session',
    () async {
      await session.connect();
      expect(await session.submit(Operation.STOP_HOST), isTrue);
      session.pause();
      await session.resume();
      await session.connect();
      expect(session.stopped, isTrue);
      expect(host.calls, hasLength(2));
      session.dispose();
      session = LocalSession(host);
      await session.connect();
      expect(session.stopped, isTrue);
      expect(host.restarts, 0);
      await Future.wait([
        session.connect(restart: true),
        session.connect(restart: true),
      ]);
      expect(session.online, isTrue);
      expect(session.stopped, isFalse);
      expect(host.restarts, 1);
    },
  );

  test('a stop committed just before pause is learned by SYNC', () async {
    await session.connect();
    final old = host.pending = Completer<Uint8List>();
    final stopping = session.submit(Operation.STOP_HOST);
    session.pause();
    await session.resume();
    expect(session.stopped, isTrue);
    expect(host.restarts, 0);
    old.completeError(const HarnessInactive());
    expect(await stopping, isFalse);
    expect(session.error, isEmpty);
    expect(
      host.calls.where((c) => c.operation == Operation.STOP_HOST),
      hasLength(1),
    );
  });

  test('a restart spanning suspension is reconciled by a read', () async {
    host.stopped = true;
    await session.connect();
    final old = host.starting = Completer<void>();
    final restarting = session.connect(restart: true);
    session.pause();
    await session.resume();
    old.complete();
    await restarting;
    expect(session.online, isTrue);
    expect(session.stopped, isFalse);
    expect(host.restarts, 1);
    expect(host.calls.map((cmd) => cmd.operation), [
      Operation.SYNC,
      Operation.SYNC,
    ]);
  });

  test('a connection before foreground waits for the native owner', () async {
    host.inactive = true;
    await session.connect();
    expect(session.online || session.connecting, isFalse);
    host.inactive = false;
    await session.resume();
    expect(session.online, isTrue);
    expect(host.restarts, 0);
  });
}
