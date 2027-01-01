import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/account_link.dart';

class _Harness extends AccountTransport {
  @override
  NearbyMac? nearby;

  LinkState? Function(LinkFrame)? nearbyReply;
  final frames = <LinkFrame>[];
  final wire = <Uint8List>[];
  final sent = Completer<void>();
  bool legacy = false;
  String endpoint = 'http://127.0.0.1:9';
  final directory = Completer<void>();
  final paused = Completer<void>();
  bool post = true;
  Completer<void>? delaySnapshot;
  DeviceProfile profile = DeviceProfile(
    id: 'phone',
    name: '平板',
    platform: 'Android',
    revision: 3,
  );
  DeviceProfile? renameOnPoll;
  Completer<void>? renameEventSent;
  bool _sentRename = false;

  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> exchange(Uint8List body) async {
    wire.add(body);
    final c = Command.fromBuffer(body);
    if (c.operation == Operation.SYNC) {
      final profile = this.profile.deepCopy();
      await delaySnapshot?.future;
      return Reply(
        version: 3,
        snapshot: Snapshot(
          capabilities: HostCapabilities(accountLink: true),
          device: profile,
        ),
      ).writeToBuffer();
    }
    final frame = c.accountLink;
    frames.add(frame);
    final view =
        nearbyReply?.call(frame) ??
        LinkState(
          lease: 'lease-${frame.owner}',
          localDeviceId: 'phone',
          cursor: '32',
        );
    if (frame.action == LinkAction.LINK_OPEN) {
      if (!legacy) view.irohEndpointId = 'a' * 64;
      view.fingerprint = 'ab' * 32;
      view.publicKey = base64.encode(List.filled(32, 1));
    }
    if (frame.action == LinkAction.LINK_DIRECTORY &&
        !frame.more &&
        !directory.isCompleted) {
      directory.complete();
    }
    if (frame.action == LinkAction.LINK_DIRECTORY_PAUSED &&
        !paused.isCompleted) {
      paused.complete();
    }
    if (frame.action == LinkAction.LINK_POLL_LIVE && post) {
      view.outgoing.add(
        LinkDelivery(
          deliveryId: 'd1',
          toDeviceId: 'office',
          kind: 'agent-chat-v1',
          sealed: [1, 2, 3],
          ttl: 60,
        ),
      );
      // Simulate an unacknowledged, still pending native delivery.
    }
    if (frame.action == LinkAction.LINK_POLL_LIVE &&
        renameOnPoll != null &&
        !_sentRename) {
      view.renamedDevice = renameOnPoll!.deepCopy();
      _sentRename = true;
      if (renameEventSent != null && !renameEventSent!.isCompleted) {
        renameEventSent!.complete();
      }
    }
    if (frame.action == LinkAction.LINK_SENT && !sent.isCompleted) {
      sent.complete();
    }
    return Reply(version: 3, accountLink: view).writeToBuffer();
  }

  void attach(http.Client client, {String owner = 'user'}) {
    bindAccount(
      owner: owner,
      url: endpoint,
      publishable: 'sb_publishable_unit',
      access: () => 'credential-$owner',
      client: () => client,
    );
  }
}

const wait = Duration(seconds: 5);

void main() {
  for (final platform in ['iOS', 'Android']) {
    test('$platform registers only the signed iroh public binding', () async {
      final port = _Harness()..profile.platform = platform;
      addTearDown(port.unbindAccount);
      final published = Completer<http.Request>();
      port.nearbyReply = (frame) {
        if (frame.action == LinkAction.LINK_DIRECTORY) {
          return LinkState(
            lease: frame.lease,
            localDeviceId: 'phone',
            irohEndpointId: 'a' * 64,
            irohBindingSig: 'signed',
            irohKeyVersion: 1,
          );
        }
        return null;
      };
      port.attach(
        MockClient((r) async {
          if (r.method == 'PATCH') {
            if (!published.isCompleted) published.complete(r);
            return http.Response('[{"id":"phone"}]', 200);
          }
          if (r.method == 'GET' && r.url.path == '/rest/v1/devices') {
            expect(
              r.url.queryParameters['select'],
              contains('iroh_endpoint_id,iroh_binding_sig,iroh_key_version'),
            );
          }
          return http.Response('[]', 200);
        }),
      );
      await port.request(Command(version: 3));
      final patch = await published.future.timeout(wait);
      expect(patch.url.queryParameters, {
        'select': 'id',
        'id': 'eq.phone',
        'user_id': 'eq.user',
        'cert_sha256': 'eq.${'ab' * 32}',
        'revoked_at': 'is.null',
      });
      expect(jsonDecode(patch.body), {
        'iroh_endpoint_id': 'a' * 64,
        'iroh_binding_sig': 'signed',
        'iroh_key_version': 1,
      });
      port.pauseSync();
      await port.paused.future.timeout(wait);
      for (final frame in port.frames) {
        expect(
          latin1.decode(frame.writeToBuffer()),
          isNot(contains('credential-')),
        );
      }
    });
  }

  test(
    'current nearby rejection reports fallback without redialling cached matches',
    () async {
      final attempts = <String>[];
      final lan = NearbyMac((op, [arg]) async {
        if (op == 'connect') {
          attempts.add(arg as String);
          return false;
        }
        return true;
      });
      final port = _Harness()
        ..post = false
        ..nearby = lan;
      addTearDown(port.unbindAccount);
      final match = AccountDevice(id: 'mac', hostId: 'a' * 64);
      final rematched = Completer<void>();
      port.nearbyReply = (frame) {
        if (frame.action != LinkAction.LINK_NEAR_MATCH) return null;
        if (attempts.isNotEmpty && !rematched.isCompleted) rematched.complete();
        return LinkState(
          lease: 'lease-user',
          localDeviceId: 'phone',
          nearbyPeer: match,
        );
      };
      port.attach(MockClient((_) async => http.Response('[]', 200)));
      await port.request(Command(version: 3));
      await port.directory.future.timeout(wait);
      lan.browse();
      await lan.event('route', {
        'generation': 0,
        'status': 'watching',
        'names': ['mac'],
      });
      await lan.changes
          .firstWhere((_) => lan.peers.containsKey('mac'))
          .timeout(wait);
      lan.choose('mac');
      await rematched.future.timeout(wait);
      await Future<void>.delayed(Duration.zero);
      expect(attempts, ['mac']);
      expect(lan.status, contains('局域网暂不可用'));
      expect(lan.selected, isFalse);
    },
  );

  for (final success in [true, false]) {
    test(
      'a late nearby write ($success) cannot acknowledge or count the next Mac frame',
      () async {
        final oldWrite = Completer<bool>();
        final writing = Completer<void>();
        final sent = <int>[];
        final lan = NearbyMac((op, [arg]) async {
          if (op == 'write') {
            sent.add((arg as Uint8List).single);
            if (sent.last == 1 && !writing.isCompleted) {
              writing.complete();
              return oldWrite.future;
            }
          }
          return true;
        });
        final port = _Harness()
          ..post = false
          ..nearby = lan;
        addTearDown(port.unbindAccount);
        final matched = Completer<void>();
        final processed = <int>[];
        final hosts = {
          for (final k in ['a', 'b'])
            k: AccountDevice(id: k, hostId: k * 64, name: k),
        };
        port.nearbyReply = (frame) {
          if (frame.action == LinkAction.LINK_NEAR_MATCH) {
            final key = utf8.decode(frame.block);
            if (key == 'b' && !matched.isCompleted) matched.complete();
            return LinkState(
              lease: 'lease-user',
              localDeviceId: 'phone',
              nearbyPeer: hosts[key],
            );
          }
          final open = frame.action == LinkAction.LINK_NEAR_OPEN;
          if (!open && frame.action != LinkAction.LINK_NEAR_FRAME) return null;
          if (!open) processed.add(frame.block.single);
          final key = open
              ? utf8.decode(frame.block).split('/').first
              : (frame.block.single == 1 ? 'a' : 'b');
          return LinkState(
            lease: 'lease-user',
            localDeviceId: 'phone',
            nearbyPeer: hosts[key],
            nearbyVerified: !open,
            outgoing: [
              for (final byte in open ? [0] : [frame.block.single, 9])
                LinkDelivery(nearby: true, sealed: [byte]),
            ],
          );
        };
        port.attach(MockClient((_) async => http.Response('[]', 200)));
        await port.request(Command(version: 3));
        await port.directory.future.timeout(wait);
        lan.browse();
        await lan.event('route', {
          'status': 'watching',
          'generation': 0,
          'names': ['a', 'b'],
        });
        await matched.future.timeout(wait);
        await Future<void>.delayed(Duration.zero);
        Future<bool> receive(String name, int id) async {
          lan.choose(name);
          await lan.event('route', {
            'status': 'connected',
            'generation': id,
            'selected': name,
          });
          return lan.event('frame', {
            'generation': id,
            'data': Uint8List.fromList([id]),
          });
        }

        final first = receive('a', 1);
        await writing.future.timeout(wait);
        final second = receive('b', 2);
        expect(await first, isFalse);
        oldWrite.complete(success);
        expect(await second.timeout(wait), isTrue);
        expect(processed, [1, 2]);
        expect(sent, [0, 1, 0, 2, 9]);
        expect(lan.framesSent, 2);
        expect(lan.verified, isTrue);
      },
    );
  }

  for (final code in ['42703', 'PGRST204', 'other']) {
    test(
      'device activity columns only fall back on a schema mismatch ($code)',
      () async {
        final port = _Harness()..post = false;
        addTearDown(port.unbindAccount);
        final queries = <String>[];
        port.attach(
          MockClient((r) async {
            if (r.method == 'GET' && r.url.path == '/rest/v1/devices') {
              final fields = r.url.queryParameters['select']!;
              queries.add(fields);
              if (fields.contains('activity_at')) {
                return http.Response(jsonEncode({'code': code}), 400);
              }
            }
            return http.Response('[]', 200);
          }),
        );
        await port.request(Command(version: 3));
        if (code == 'other') {
          await port.paused.future.timeout(wait);
          expect(queries, hasLength(1));
          expect(port.directory.isCompleted, isFalse);
        } else {
          await port.directory.future.timeout(wait);
          expect(queries, hasLength(2));
          expect(queries[0], '${queries[1]},activity,activity_at');
          expect(queries[1], contains('relay_pubkey'));
          expect(port.paused.isCompleted, isFalse);
        }
      },
    );
  }

  test(
    'foreground worker never opens a separate websocket or acknowledges mail',
    () async {
      final service = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => service.close(force: true));
      final attempts = <String>[];
      service.listen((r) {
        attempts.add(r.uri.path);
        r.response.close();
      });
      final port = _Harness()..endpoint = 'http://127.0.0.1:${service.port}';
      addTearDown(port.unbindAccount);
      port.attach(MockClient((r) async => http.Response('[]', 200)));
      await port.request(Command(version: 3));
      await port.directory.future.timeout(wait);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(port.frames.last.action, LinkAction.LINK_POLL_LIVE);
      expect(attempts, isEmpty);
      expect(port.sent.isCompleted, isFalse);
    },
  );

  test('old handshake cannot trigger REST or legacy sends', () async {
    final port = _Harness()..legacy = true;
    addTearDown(port.unbindAccount);
    final paths = <String>[];
    port.attach(
      MockClient((r) async {
        paths.add(r.url.path);
        return http.Response('[]', 200);
      }),
    );
    await port.request(Command(version: 3));
    await expectLater(
      port.request(
        Command(
          version: 3,
          operation: Operation.CONVERSATION,
          conversation: ConversationCommand(owner: 'user'),
        ),
      ),
      throwsFormatException,
    );
    expect(paths, isEmpty);
    expect(port.sent.isCompleted, isFalse);
  });

  test('directory outage pauses this lease until a complete refresh', () async {
    final port = _Harness()..post = false;
    addTearDown(port.unbindAccount);
    var offline = true;
    port.attach(
      MockClient((request) async {
        if (offline &&
            request.method == 'GET' &&
            request.url.path == '/rest/v1/agents') {
          return http.Response('{}', 503);
        }
        return http.Response('[]', 200);
      }),
    );
    await port.request(Command(version: 3));
    await port.paused.future.timeout(wait);
    expect(port.frames.last.lease, 'lease-user');
    expect(port.frames.map((f) => f.action), [
      LinkAction.LINK_OPEN,
      LinkAction.LINK_DIRECTORY_PAUSED,
    ]);
    offline = false;
    await port.directory.future.timeout(wait);
    expect(
      port.frames.where((f) => f.action == LinkAction.LINK_OPEN),
      hasLength(1),
    );
    expect(
      port.frames
          .firstWhere((f) => f.action == LinkAction.LINK_DIRECTORY)
          .lease,
      'lease-user',
    );
  });

  test(
    'foreground restarts discovery, drops the old route and waits for fresh account identity',
    () async {
      final calls = <String>[];
      final lan = NearbyMac((op, [value]) async {
        calls.add(op);
        return true;
      });
      final port = _Harness()..nearby = lan;
      addTearDown(port.unbindAccount);
      port.attach(MockClient((_) async => http.Response('[]', 200)));
      await port.request(Command(version: 3));
      await port.directory.future.timeout(wait);
      lan.browse();
      lan.peers['synthetic'] = AccountDevice(
        id: 'mac',
        name: '合成设备',
        hostId: 'a' * 64,
      );
      lan.choose('synthetic');
      port.pauseSync();
      expect(lan.active, isFalse);
      expect(lan.verified, isFalse);
      expect(lan.peers, isEmpty);
      expect(lan.selected, isTrue);
      port.resumeSync();
      await port.request(Command(version: 3));
      expect(lan.active, isTrue);
      expect(lan.verified, isFalse);
      expect(calls, ['browse', 'connect', 'stop', 'browse']);
      expect(
        await lan.event('frame', {'generation': 1, 'data': Uint8List(10)}),
        isFalse,
      );
      await port.unbindAccount();
      expect(lan.selected, isFalse);
      expect(lan.peers, isEmpty);
    },
  );

  test('a pre-suspension reply cannot reopen account polling', () async {
    final delay = Completer<void>();
    final port = _Harness()..delaySnapshot = delay;
    addTearDown(port.unbindAccount);
    port.attach(MockClient((_) async => http.Response('[]', 200)));
    final stale = port.request(Command(version: 3));
    port.pauseSync();
    await expectLater(
      port.request(Command(version: 3)),
      throwsA(isA<HarnessInactive>()),
    );
    port.resumeSync();
    delay.complete();
    await expectLater(stale, throwsA(isA<HarnessInactive>()));
    await Future<void>.delayed(Duration.zero);
    expect(port.frames, isEmpty);
    await port.request(Command(version: 3));
    await port.directory.future.timeout(wait);
  });

  test(
    'a live rename updates the snapshot used by later sync replies',
    () async {
      final port = _Harness()
        ..post = false
        ..renameOnPoll = DeviceProfile(
          id: 'phone',
          name: '随身设备',
          platform: 'Android',
          revision: 4,
        )
        ..renameEventSent = Completer<void>();
      addTearDown(port.unbindAccount);
      final renamedHeartbeat = Completer<void>();
      port.attach(
        MockClient((request) async {
          if (request.method == 'POST' &&
              request.url.path == '/rest/v1/devices' &&
              (jsonDecode(request.body) as Map)['name'] == '随身设备' &&
              !renamedHeartbeat.isCompleted) {
            renamedHeartbeat.complete();
          }
          return http.Response('[]', 200);
        }),
      );

      await port.request(Command(version: 3));
      await port.renameEventSent!.future.timeout(wait);
      await renamedHeartbeat.future.timeout(wait);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final reply = await port.request(Command(version: 3));

      expect(reply.snapshot.device.name, '随身设备');
      expect(reply.snapshot.device.revision, 4);
    },
  );

  test(
    'a delayed reply from the previous account cannot seed a new worker',
    () async {
      final delay = Completer<void>();
      final port = _Harness()..delaySnapshot = delay;
      addTearDown(port.unbindAccount);
      final client = MockClient((_) async => http.Response('[]', 200));
      port.profile = DeviceProfile(
        id: 'old-phone',
        name: '旧设备',
        platform: 'Android',
        revision: 8,
      );
      port.attach(client, owner: 'old-user');
      final stale = port.request(Command(version: 3));

      port.profile = DeviceProfile(
        id: 'new-phone',
        name: '新设备',
        platform: 'Android',
        revision: 1,
      );
      port.attach(client, owner: 'new-user');
      delay.complete();
      await expectLater(stale, throwsA(isA<HarnessInactive>()));

      final fresh = await port.request(Command(version: 3));
      expect(fresh.snapshot.device.id, 'new-phone');
      expect(fresh.snapshot.device.name, '新设备');
    },
  );

  test(
    'a token change keeps one lease and uses the current credential',
    () async {
      final port = _Harness()..post = false;
      addTearDown(port.unbindAccount);
      final refreshed = Completer<void>();
      final client = MockClient((request) async {
        if (request.headers['Authorization'] == 'Bearer second' &&
            !refreshed.isCompleted) {
          refreshed.complete();
        }
        return http.Response('[]', 200);
      });
      port.attach(client);
      await port.request(Command(version: 3));
      await port.directory.future.timeout(wait);
      port.bindAccount(
        owner: 'user',
        url: port.endpoint,
        publishable: 'sb_publishable_unit',
        access: () => 'second',
        client: () => client,
      );
      await refreshed.future.timeout(wait);
      expect(
        port.frames.where((f) => f.action == LinkAction.LINK_OPEN),
        hasLength(1),
      );
    },
  );

  test(
    'fixed directory endpoints, bounded chunks and no server mailbox',
    () async {
      final port = _Harness();
      addTearDown(port.unbindAccount);
      final httpRequests = <http.Request>[];
      port.attach(
        MockClient((r) async {
          httpRequests.add(r);
          if (r.url.path == '/rest/v1/agents') {
            return http.Response(
              jsonEncode([
                {'name': 'a' * 100000},
              ]),
              200,
            );
          }
          return http.Response('[]', 200);
        }),
      );
      await port.request(Command(version: 3));
      await port.directory.future.timeout(wait);
      expect(
        httpRequests,
        everyElement(
          isA<http.Request>()
              .having((r) => r.url.origin, 'origin', port.endpoint)
              .having((r) => r.followRedirects, 'redirect', false)
              .having(
                (r) => r.headers['Authorization'],
                'auth',
                'Bearer credential-user',
              ),
        ),
      );
      expect(httpRequests.first.url.path, '/rest/v1/devices');
      expect(
        jsonDecode(utf8.decode(httpRequests.first.bodyBytes)),
        containsPair('name', '平板'),
      );
      expect(httpRequests.map((r) => r.url.path).toSet(), {
        '/rest/v1/devices',
        '/rest/v1/agents',
      });
      expect(port.sent.isCompleted, isFalse);
      final parts = port.frames
          .where((f) => f.action == LinkAction.LINK_DIRECTORY)
          .toList();
      expect(parts.map((f) => f.offset), [0, 49152, 98304]);
      expect(parts.map((f) => f.more), [true, true, false]);
      for (final body in port.wire) {
        expect(body.length, lessThanOrEqualTo(maxCommandBytes));
        expect(latin1.decode(body), isNot(contains('credential-')));
      }
      await expectLater(
        port.request(Command(version: 3, operation: Operation.ACCOUNT_LINK)),
        throwsFormatException,
      );
    },
  );

  test(
    'an HTTP response from the previous login cannot bind the new directory',
    () async {
      final port = _Harness()..post = false;
      addTearDown(port.unbindAccount);
      final started = Completer<void>();
      final pending = Completer<http.Response>();
      port.attach(
        MockClient((r) async {
          started.complete();
          return pending.future;
        }),
      );
      await port.request(Command(version: 3));
      await started.future.timeout(wait);
      final second = MockClient((r) async => http.Response('[]', 200));
      port.attach(second, owner: 'new');
      await port.request(Command(version: 3));
      pending.complete(http.Response('[]', 200));
      await port.directory.future.timeout(wait);
      expect(
        port.frames
            .where((f) => f.action == LinkAction.LINK_DIRECTORY)
            .map((f) => f.owner),
        ['new'],
      );
      final op = Command(
        version: 3,
        operation: Operation.CONVERSATION,
        conversation: ConversationCommand(owner: 'user'),
      );
      await expectLater(port.request(op), throwsA(isA<HarnessInactive>()));
      final status = Command(
        version: 3,
        operation: Operation.INSPECT_HOST,
        inspection: InspectionCommand(owner: 'user'),
      );
      await expectLater(port.request(status), throwsA(isA<HarnessInactive>()));
      port.pauseSync();
      status.inspection.owner = 'new';
      await expectLater(port.request(status), throwsA(isA<HarnessInactive>()));
      op.conversation.owner = 'new';
      await expectLater(port.request(op), throwsA(isA<HarnessInactive>()));
    },
  );
}
