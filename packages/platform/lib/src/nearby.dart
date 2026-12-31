part of '../account_link.dart';

typedef NearbyCall = Future<bool> Function(String method, [Object? value]);

/// Network.framework owns Bonjour endpoints. Only the native account engine
/// knows the selected identity, the proof and the durable peer message queue.
class NearbyMac {
  NearbyMac(this._call);
  final NearbyCall _call;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  void Function()? _wake;
  final peers = <String, AccountDevice>{};
  final _services = <String>{};
  bool active = false;
  bool _resume = false;
  bool _reset = false;
  bool _ready = false;
  bool _sentHello = false;
  bool _denied = false;
  // Native generation advances on connect only. A local epoch also covers
  // selection changes while a platform call or account frame is in flight.
  int _epoch = 0;
  int _latest = -1;
  int _dialAfter = -1;
  int _connection = -1;
  String? _service;
  String? _pin;
  bool verified = false;
  int framesSent = 0, framesReceived = 0;
  String status = '';
  Timer? _deadline;
  Uint8List? _pending;
  Completer<bool>? _ack;
  bool get denied => _denied;
  bool get selected => _pin != null;

  void _notify(String value) {
    status = value;
    _changes.add(null);
    _wake?.call();
  }

  void _clear() {
    _epoch++;
    _connection = -1;
    _deadline?.cancel();
    _ready = false;
    _sentHello = false;

    verified = false;
    _service = null;
    framesSent = 0;
    framesReceived = 0;
    _pending = null;
    _ack?.complete(false);
    _ack = null;
    _reset = true;
  }

  Future<void> _native(String action, [Object? args]) async {
    final epoch = _epoch;
    try {
      if (await _call(action, args)) return;
    } catch (_) {}
    if (!active || epoch != _epoch) return;
    if (action == 'browse') {
      // A rejected scan is not running. Restore the manual search action.
      stop();
    } else if (action == 'connect' || action == 'write') {
      // An explicit rejection must not re-dial the same cached endpoint on wake.
      _pin = null;
      _clear();
    } else {
      return;
    }
    _notify('局域网暂不可用，消息仍可走实时通道。');
  }

  void browse() {
    stop();
    active = true;
    _resume = true;
    _notify('正在查找附近的 Mac…');
    unawaited(_native('browse'));
  }

  void settings() {
    _resume = true;
    _denied = false;
    unawaited(_native('settings'));
  }

  void stop({bool suspend = false}) {
    if (active) unawaited(_native('stop'));
    active = false;
    status = '';
    if (!suspend) {
      _pin = null;
      _resume = false;
      _denied = false;
    }
    _clear();
    _services.clear();
    peers.clear();
    _changes.add(null);
    _wake?.call();
  }

  void choose(String label) {
    final peer = peers[label];
    if (peer == null || !active) return;
    _pin = peer.hostId;
    _dial(label);
  }

  void _dial(String name) {
    _clear();
    _service = name;
    _dialAfter = _latest;

    _notify('正在核验设备身份…');
    _deadline = Timer(const Duration(seconds: 10), _lost);
    unawaited(_native('connect', name));
  }

  void _lost() {
    if (!active || _service == null) return;
    _services.remove(_service);
    _clear();
    unawaited(_native('drop'));
    _notify('连接中断。重新找到原设备后会再次验证身份。');
  }

  Future<bool> event(String method, Map<Object?, Object?> data) {
    if (!active) return Future.value(false);
    final generation = data['generation'];
    if (generation is! int || generation < 0 || generation < _latest) {
      return Future.value(false);
    }
    if (method == 'frame') {
      final bytes = data['data'];
      if (generation != _connection ||
          bytes is! Uint8List ||
          bytes.isEmpty ||
          bytes.length > 180061 ||
          _ack != null) {
        return Future.value(false);
      }
      final ack = _ack = Completer<bool>();
      _pending = bytes;
      _wake?.call();
      return ack.future;
    }
    if (method != 'route') return Future.value(false);
    final value = data['status'];
    if (value == 'connected' &&
        (data['selected'] != _service || _pin == null)) {
      return Future.value(false);
    }
    // Browser notifications can legitimately reuse the last socket generation.
    // A newly dialled socket, even for the same service, must advance it.
    if ((value == 'connected' || value == 'lost') &&
        (_service == null || generation <= _dialAfter)) {
      return Future.value(false);
    }
    _latest = generation;
    if (value == 'denied' || value == 'unavailable') {
      stop();
      _denied = value == 'denied';
      _notify(
        _denied
            ? '已关闭本地网络权限。请前往“设置 → 隐私与安全性 → 本地网络”，允许 OnAgents 后返回。'
            : '请连接 Wi-Fi 后重试。',
      );
    } else if (value == 'connected') {
      _connection = generation;
      _ready = true;
      _wake?.call();
    } else if (value == 'lost') {
      _lost();
    } else if (value == 'watching') {
      _services
        ..clear()
        ..addAll((data['names'] as List).whereType<String>().take(16));
      if (_service != null && !_services.contains(_service)) _lost();
      _wake?.call();
    }
    return Future.value(true);
  }

  void _suspend() {
    if (active) stop(suspend: true);
  }

  void _foreground() {
    if (!_resume || active || _denied) return;
    active = true;
    _notify('正在重新查找附近的 Mac…');
    unawaited(_native('browse'));
  }

  Future<void> _step(
    Future<LinkState> Function(LinkAction, Uint8List) frame,
    Future<void> Function() clear,
    Future<void> Function(LinkState) transmit,
  ) async {
    final epoch = _epoch;
    if (_reset) {
      _reset = false;
      await clear();
    }
    if (!active || epoch != _epoch) return;
    final hits = <String, AccountDevice>{};
    for (final name in _services.toList()) {
      final state = await frame(LinkAction.LINK_NEAR_MATCH, utf8.encode(name));
      if (!active || epoch != _epoch) return;
      if (state.hasNearbyPeer() && _services.contains(name)) {
        hits[name] = state.nearbyPeer;
      }
    }
    if (!hits.keys.toSet().containsAll(peers.keys) ||
        !peers.keys.toSet().containsAll(hits.keys) ||
        hits.entries.any(
          (e) =>
              peers[e.key]?.hostId != e.value.hostId ||
              peers[e.key]?.name != e.value.name,
        )) {
      peers
        ..clear()
        ..addAll(hits);
      _changes.add(null);
    }
    if (_service != null && hits[_service]?.hostId != _pin) {
      _lost();
      return;
    }
    if (_service == null && _pin != null) {
      final same = hits.entries.where((e) => e.value.hostId == _pin).toList();
      if (same.length == 1) _dial(same.single.key);
    }
    if (!_ready) return;
    final current = _epoch;
    try {
      if (!_sentHello) {
        final state = await frame(
          LinkAction.LINK_NEAR_OPEN,
          utf8.encode('$_service/$_pin'),
        );
        if (current != _epoch) return;
        if (state.outgoing.isEmpty) throw const FormatException();
        _sentHello = true;
        await transmit(state);
        if (current != _epoch) return;
      }
      final bytes = _pending;
      if (bytes != null) {
        final state = await frame(LinkAction.LINK_NEAR_FRAME, bytes);
        if (current != _epoch) return;
        if (verified) framesReceived++;
        await transmit(state);
        if (current != _epoch) return;
        _pending = null;
        _ack?.complete(true);
        _ack = null;
      }
    } catch (_) {
      if (current == _epoch) _lost();
    }
  }

  void _observe(LinkState state) {
    if (!_ready || !_sentHello) return;
    if (state.nearbyVerified &&
        state.hasNearbyPeer() &&
        state.nearbyPeer.hostId == _pin) {
      if (!verified) {
        _deadline?.cancel();
        verified = true;

        _notify('已验证身份 · 局域网直连');
      }
    } else if (verified) {
      _lost();
    }
  }
}
