/// Supabase Realtime, Phoenix v1 text frames only. Never use database
/// broadcasts, REST fallback, persistence, replay or server delivery receipts.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha1;
import 'auth/supabase.dart' show AuthProject, Json;

const _maximum = 180061;
const _timeout = Duration(seconds: 8);

/// Each instance is tied to a foreground lease and a single access token.
/// A failed connection is disposable. Retry state belongs to the Harness.
class LiveChannel {
  LiveChannel(this.project, this.topic, this._access, this._wake);
  final AuthProject project;
  final String topic;
  final String _access;
  final void Function() _wake;
  final _client = HttpClient()..connectionTimeout = _timeout;
  final _inbox = Queue<Uint8List>();
  WebSocket? _socket;
  Socket? _network;
  Timer? _timer;
  int _sequence = 1;
  String? _heartbeat;
  bool _joined = false;
  bool _closed = false;

  bool get closed => _closed;
  bool get ready => _joined && !_closed;
  bool matches(String? token) => _access == token;
  bool get pending => _inbox.isNotEmpty;
  Uint8List take() => _inbox.removeFirst();

  void close() {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    _inbox.clear();
    _client.close(force: true);
    _network?.destroy();
    _socket = null;
    _wake();
  }

  Future<void> start() async {
    try {
      await _connect().timeout(_timeout);
    } catch (_) {
      close();
    }
  }

  Future<void> _connect() async {
    // A redirect must never cause the join token to reach another origin.
    // The project has already rejected cleartext outside loopback.
    final url = project.origin.replace(
      path: '/realtime/v1/websocket',
      queryParameters: {'apikey': project.key, 'vsn': '1.0.0'},
    );
    final request = await _client.getUrl(url);
    final rng = Random.secure();
    final nonce = base64Encode(List.generate(16, (_) => rng.nextInt(256)));
    request.followRedirects = false;
    request.headers
      ..set(HttpHeaders.connectionHeader, 'Upgrade')
      ..set(HttpHeaders.upgradeHeader, 'websocket')
      ..set('Sec-WebSocket-Version', '13')
      ..set('Sec-WebSocket-Key', nonce);
    final response = await request.close();
    final accept = base64Encode(
      sha1
          .convert(ascii.encode('${nonce}258EAFA5-E914-47DA-95CA-C5AB0DC85B11'))
          .bytes,
    );
    if (_closed ||
        response.statusCode != HttpStatus.switchingProtocols ||
        response.headers.value(HttpHeaders.upgradeHeader)?.toLowerCase() !=
            'websocket' ||
        response.headers.value('Sec-WebSocket-Accept') != accept ||
        response.headers.value('Sec-WebSocket-Extensions') != null) {
      throw const FormatException();
    }
    final network = await response.detachSocket();
    if (_closed) {
      network.destroy();
      return;
    }
    _network = network;
    final socket = _socket = WebSocket.fromUpgradedSocket(
      network,
      serverSide: false,
      compression: CompressionOptions.compressionOff,
    );
    socket.listen(
      _receive,
      onDone: close,
      onError: (Object _) => close(),
      cancelOnError: true,
    );
    _timer = Timer(_timeout, close);
    _write(topic, 'phx_join', '1', {
      'access_token': _access,
      'config': {
        'broadcast': {'self': false, 'ack': false},
        'presence': {'enabled': false},
        'postgres_changes': <Object>[],
        'private': false,
      },
    });
  }

  void _write(String destination, String event, String ref, Json payload) {
    if (_closed) return;
    try {
      _socket!.add(
        jsonEncode({
          'topic': destination,
          'event': event,
          'payload': payload,
          'ref': ref,
        }),
      );
    } catch (_) {
      close();
    }
  }

  void send(List<int> sealed) {
    if (!ready || sealed.isEmpty || sealed.length > _maximum) return;
    _write(topic, 'broadcast', '${++_sequence}', {
      'type': 'broadcast',
      'event': 'oa',
      'payload': {'sealed': base64Encode(sealed)},
    });
  }

  void _receive(dynamic input) {
    if (_closed || input is! String || input.length > 256 * 1024) return;
    try {
      final message = jsonDecode(input);
      if (message is! Json || message['payload'] is! Json) return;
      final data = message['payload'] as Json;
      final event = message['event'];
      final ref = message['ref'];
      if (message['topic'] == 'phoenix' &&
          event == 'phx_reply' &&
          _heartbeat != null &&
          ref == _heartbeat) {
        if (data['status'] != 'ok') return close();
        _heartbeat = null;
        return;
      }
      if (message['topic'] != topic) return;
      if (event == 'phx_close' ||
          event == 'phx_error' ||
          (event == 'system' && data['status'] == 'error')) {
        return close();
      }
      if (!_joined && event == 'phx_reply' && ref == '1') {
        if (data['status'] != 'ok') return close();
        _joined = true;
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 20), (_) {
          if (_heartbeat != null) return close();
          _heartbeat = '${++_sequence}';
          _write('phoenix', 'heartbeat', _heartbeat!, {});
        });
        _wake();
        return;
      }
      if (!ready ||
          event != 'broadcast' ||
          data['type'] != 'broadcast' ||
          data['event'] != 'oa' ||
          data['persist'] != null ||
          _inbox.length >= 24) {
        return;
      }
      final meta = data['meta'];
      if (meta != null &&
          (meta is! Json ||
              meta.containsKey('persist') ||
              (meta.containsKey('replayed') && meta['replayed'] != false))) {
        return;
      }
      final content = data['payload'];
      if (content is! Json || content.length != 1) return;
      final encoded = content['sealed'];
      if (encoded is! String || encoded.isEmpty || encoded.length > 240084) {
        return;
      }
      final bytes = base64Decode(encoded);
      if (bytes.length > _maximum) return;
      _inbox.add(bytes);
      _wake();
    } catch (_) {
      // Ignore malformed public-channel traffic without logging its contents.
    }
  }
}
