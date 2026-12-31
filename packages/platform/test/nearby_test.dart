import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/account_link.dart';

void main() {
  test(
    'a rejected browse releases the scan and can be retried once by hand',
    () async {
      final calls = <String>[];
      final local = NearbyMac((name, [arg]) async {
        calls.add(name);
        return name != 'browse' || calls.length > 1;
      });
      addTearDown(local.stop);
      local.browse();
      await Future<void>.delayed(Duration.zero);
      expect(local.active, isFalse);
      expect(local.status, contains('局域网暂不可用'));
      expect(calls, ['browse', 'stop']);
      local.browse();
      await Future<void>.delayed(Duration.zero);
      expect(local.active, isTrue);
      expect(local.status, contains('正在查找'));
      expect(calls, ['browse', 'stop', 'browse']);
    },
  );

  for (final action in ['browse', 'connect']) {
    test('late $action failure cannot discard the next Mac', () async {
      final old = Completer<bool>();
      final local = NearbyMac((name, [arg]) async {
        if (name == action && arg != 'second') return old.future;
        return true;
      });
      addTearDown(local.stop);
      local.browse();
      for (final label in ['first', 'second']) {
        local.peers[label] = AccountDevice(id: label, hostId: label[0] * 64);
        local.choose(label);
      }
      await local.event('route', {
        'generation': 3,
        'status': 'connected',
        'selected': 'second',
      });
      final pending = local.event('frame', {
        'generation': 3,
        'data': Uint8List(1),
      });
      old.complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(local.status, '正在核验设备身份…');
      local.stop();
      expect(await pending, isFalse);
    });
  }

  test(
    'connection generations reject retired sockets but allow current browser updates',
    () async {
      final local = NearbyMac((name, [arg]) async => true);
      addTearDown(local.stop);
      local.browse();
      Future<bool> route(int generation, String status) =>
          local.event('route', {
            'generation': generation,
            'status': status,
            'selected': 'same',
            'names': ['same'],
          });
      await route(0, 'watching');
      local.peers['same'] = AccountDevice(id: 'mac', hostId: 'a' * 64);
      local.choose('same');
      await route(1, 'connected');
      local.choose('same');
      expect(await route(1, 'connected'), false);
      expect(await route(1, 'lost'), false);
      expect(await route(2, 'connected'), true);
      for (final status in [
        'lost',
        'watching',
        'denied',
        'unavailable',
        'connected',
      ]) {
        expect(await route(1, status), isFalse);
      }
      expect(await route(2, 'watching'), isTrue);
      expect(local.status, contains('核验'));
      expect(await route(2, 'lost'), isTrue);
      expect(local.status, contains('中断'));
      expect(await route(2, 'denied'), isTrue);
      expect(local.denied, isTrue);
    },
  );

  test(
    'user-initiated browse reports denial and does not keep requesting',
    () async {
      final calls = <String>[];
      final local = NearbyMac((name, [value]) async {
        calls.add(name);
        return true;
      });
      expect(calls, isEmpty);
      local.browse();
      expect(calls, ['browse']);
      await local.event('route', {'generation': 1, 'status': 'denied'});
      expect(local.denied, isTrue);
      expect(local.active, isFalse);
      expect(local.status, contains('本地网络'));
      await local.event('route', {
        'generation': 1,
        'status': 'watching',
        'names': ['noise'],
      });
      expect(local.peers, isEmpty);
      expect(calls, ['browse', 'stop']);
      local.browse();
      expect(local.denied, isFalse);
      expect(calls, ['browse', 'stop', 'browse']);
      local.stop();
    },
  );

  test(
    'discovery labels cannot open a route before a roster match and user approval',
    () async {
      final calls = <String>[];
      final local = NearbyMac((name, [value]) async {
        calls.add(name);
        return true;
      });
      local.browse();
      await local.event('route', {
        'generation': 0,
        'status': 'watching',
        'names': ['spoof', 'hint'],
      });
      local.choose('spoof');
      expect(calls, ['browse']);
      local.peers['hint'] = AccountDevice(
        id: 'deviceA',
        name: '同名设备',
        hostId: 'a' * 64,
      );
      local.choose('hint');
      expect(calls, ['browse', 'connect']);
      expect(local.verified, isFalse);
      await local.event('route', {
        'generation': 2,
        'status': 'connected',
        'selected': 'hint',
      });
      expect(local.verified, isFalse);
      final input = Uint8List.fromList([1, 2, 3]);
      final waiting = local.event('frame', {'generation': 2, 'data': input});
      expect(
        await local.event('frame', {'generation': 1, 'data': input}),
        isFalse,
      );
      expect(
        await local.event('frame', {'generation': 2, 'data': input}),
        isFalse,
      );
      expect(
        await local.event('frame', {
          'generation': 2,
          'data': Uint8List(180062),
        }),
        isFalse,
      );
      local.stop(suspend: true);
      expect(await waiting, isFalse);
      expect(local.verified, isFalse);
      expect(local.peers, isEmpty);
      expect(calls.last, 'stop');
      local.stop();
      expect(local.selected, isFalse);
    },
  );
}
