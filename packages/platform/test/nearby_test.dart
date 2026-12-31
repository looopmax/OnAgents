import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/account_link.dart';

void main() {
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
