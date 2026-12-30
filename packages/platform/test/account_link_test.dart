import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/account_link.dart';

class _Harness extends AccountTransport {
  final frames = <LinkFrame>[];
  final wire = <Uint8List>[];
  final sent = Completer<void>();
  final directory = Completer<void>();
  final paused = Completer<void>();
  bool post = true;
  Completer<void>? delaySnapshot;

  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> exchange(Uint8List body) async {
    wire.add(body);
    final c = Command.fromBuffer(body);
    if (c.operation == Operation.SYNC) {
      await delaySnapshot?.future;
      return Reply(
        version: 3,
        snapshot: Snapshot(
          capabilities: HostCapabilities(accountLink: true),
          device: DeviceProfile(name: '平板', platform: 'Android', revision: 3),
        ),
      ).writeToBuffer();
    }
    final frame = c.accountLink;
    frames.add(frame);
    final view = LinkState(
      lease: 'lease-${frame.owner}',
      localDeviceId: 'phone',
      cursor: '32',
    );
    if (frame.action == LinkAction.LINK_OPEN) {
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
    if (frame.action == LinkAction.LINK_TICK && post) {
      view.outgoing.add(
        LinkDelivery(
          deliveryId: 'd1',
          toDeviceId: 'office',
          kind: 'agent-chat-v1',
          sealed: [1, 2, 3],
          ttl: 60,
        ),
      );
      post = false;
    }
    if (frame.action == LinkAction.LINK_SENT && !sent.isCompleted) {
      sent.complete();
    }
    return Reply(version: 3, accountLink: view).writeToBuffer();
  }

  void attach(http.Client client, {String owner = 'user'}) {
    bindAccount(
      owner: owner,
      url: 'https://unit.supabase.co',
      publishable: 'sb_publishable_unit',
      access: () => 'credential-$owner',
      client: () => client,
    );
  }
}

const wait = Duration(seconds: 5);

void main() {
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
    'lost relay receipt drops the route before retrying a pending delivery',
    () async {
      final port = _Harness();
      addTearDown(port.unbindAccount);
      final sequence = <String>[];
      var number = 0;
      port.bindAccount(
        owner: 'user',
        url: 'https://unit.supabase.co',
        publishable: 'sb_publishable_unit',
        access: () => 'credential-user',
        client: () {
          final channel = ++number;
          return MockClient((request) async {
            if (request.url.path == '/functions/v1/coordinator') {
              final envelope = jsonDecode(request.body) as Map;
              sequence.add('send $channel ${envelope['envelope_id']}');
              if (channel == 1) {
                // The native outbox still owns the unconfirmed message.
                port.post = true;
                throw http.ClientException('lost connection');
              }
              return http.Response(
                '{"ok":true,"id":7,"deduplicated":true}',
                200,
              );
            }
            if (request.url.path == '/rest/v1/devices') {
              sequence.add('${request.method} $channel');
            }
            return http.Response('[]', 200);
          });
        },
      );
      await port.request(Command(version: 3));
      await port.paused.future.timeout(wait);
      expect(port.sent.isCompleted, isFalse);
      await port.sent.future.timeout(wait);
      expect(sequence, [
        'POST 1',
        'GET 1',
        'send 1 d1',
        'POST 2',
        'GET 2',
        'send 2 d1',
      ]);
      final actions = port.frames.map((f) => f.action);
      expect(actions.where((a) => a == LinkAction.LINK_OPEN), hasLength(1));
      expect(
        actions.where((a) => a == LinkAction.LINK_DIRECTORY_PAUSED),
        hasLength(1),
      );
      expect(actions.where((a) => a == LinkAction.LINK_SENT), hasLength(1));
      expect(port.frames.last.deliveryId, 'd1');
    },
  );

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
        url: 'https://unit.supabase.co',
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
    'fixed endpoint, bounded chunks, ciphertext only and positive receipts',
    () async {
      final port = _Harness();
      addTearDown(port.unbindAccount);
      final httpRequests = <http.Request>[];
      port.attach(
        MockClient((r) async {
          httpRequests.add(r);
          if (r.url.path == '/functions/v1/coordinator') {
            return http.Response('{"ok":true,"id":44}', 201);
          }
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
      await port.sent.future.timeout(wait);
      expect(
        httpRequests,
        everyElement(
          isA<http.Request>()
              .having((r) => r.url.origin, 'origin', 'https://unit.supabase.co')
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
      final post = jsonDecode(httpRequests.last.body) as Map;
      expect(post['action'], 'relay.push');
      expect(post['payload_b64'], 'AQID');
      expect(post['to_device_id'], 'office');
      expect(port.frames.last.deliveryId, 'd1');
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

  test(
    'redirects and negative or unconfirmed sends never acknowledge a delivery',
    () async {
      for (final code in [302, 401, 503, 200]) {
        final port = _Harness();
        final attempted = Completer<void>();
        final targets = <String>[];
        port.attach(
          MockClient((r) async {
            targets.add(r.url.host);
            if (r.url.path != '/functions/v1/coordinator') {
              return http.Response('[]', 200);
            }
            attempted.complete();
            return http.Response(
              '{"ok":false}',
              code,
              headers: {'location': 'https://other.invalid/'},
            );
          }),
        );
        await port.request(Command(version: 3));
        await attempted.future.timeout(wait);
        await Future<void>.delayed(Duration.zero);
        expect(targets.toSet(), {'unit.supabase.co'});
        expect(port.sent.isCompleted, isFalse);
        await port.unbindAccount();
      }
    },
  );
}
