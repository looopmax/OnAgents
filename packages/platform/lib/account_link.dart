/// The foreground platform owns authenticated HTTP. All conversation and
/// cryptographic operations use the same byte transport as the workspace.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'src/auth/supabase.dart' show AuthProject, Json, unixTime;

part 'src/nearby.dart';

typedef _Request = Future<Reply> Function(Command);

/// One sync worker per foreground transport. A new login never inherits the
/// previous lease, outstanding HTTP responses, socket or retry timer.
abstract class AccountTransport extends ForegroundTransport
    implements DeviceProfileChangeSource {
  _Worker? _worker;

  NearbyMac? get nearby => null;
  DeviceProfile? _device;
  final _deviceProfileChanges = StreamController<DeviceProfile>.broadcast(
    sync: true,
  );
  String? _deviceOwner;
  AuthProject? _deviceProject;
  int _snapshotGeneration = 0;
  bool _paused = false;
  int _foreground = 0;

  @override
  Stream<DeviceProfile> get deviceProfileChanges =>
      _deviceProfileChanges.stream;

  void bindAccount({
    required String owner,
    required String url,
    required String publishable,
    required String? Function() access,
    http.Client Function()? client,
  }) {
    final project = AuthProject(url, publishable);
    final current = _worker;
    if (current != null &&
        current.owner == owner &&
        current.project.origin == project.origin &&
        current.project.key == project.key) {
      final next = access();
      if (current.access() != next || current._directoryToken != next) {
        current._heartbeat = 0;
        current._directory = 0;
      }
      current.access = access;
      current.wake();
      return;
    }
    final seedFirstAccount =
        current == null && _device != null && _deviceOwner == null;
    final previous = _worker;
    _worker = null;
    if (seedFirstAccount) {
      _deviceOwner = owner;
      _deviceProject = project;
    } else {
      _clearDevice();
    }
    if (previous != null) unawaited(previous.close());
    late final _Worker worker;
    worker = _Worker(
      super.request,
      owner,
      project,
      access,
      client ?? http.Client.new,
      (device) {
        if (_worker != worker ||
            _paused ||
            _deviceOwner != owner ||
            !_sameProject(_deviceProject, project)) {
          return;
        }
        final currentDevice = _device;
        if (currentDevice == null ||
            currentDevice.id != device.id ||
            device.revision <= currentDevice.revision) {
          return;
        }
        _device = device.deepCopy();
        _deviceProfileChanges.add(device.deepCopy());
      },
    );
    worker.nearby = nearby;
    nearby?._wake = worker.wake;
    _worker = worker;
    final device = _device;
    if (!_paused &&
        device != null &&
        _deviceOwner == owner &&
        _sameProject(_deviceProject, project)) {
      worker.start(device);
    }
  }

  Future<void> unbindAccount() async {
    final previous = _worker;
    _worker = null;
    _clearDevice();
    _snapshotGeneration++;
    if (previous != null) await previous.close();
  }

  void _clearDevice() {
    _device = null;
    _deviceOwner = null;
    _deviceProject = null;
  }

  bool _sameProject(AuthProject? a, AuthProject b) =>
      a?.origin == b.origin && a?.key == b.key;

  bool _acceptDevice(
    DeviceProfile incoming,
    DeviceProfile? current, {
    required bool allowIdentityChange,
  }) {
    if (current == null) return true;
    if (incoming.id != current.id) return allowIdentityChange;
    if (incoming.revision < current.revision) return false;
    return incoming.revision != current.revision ||
        incoming.name == current.name;
  }

  @override
  void pauseSync() {
    _foreground++;
    _paused = true;
    _worker?.pause();
  }

  @override
  void resumeSync() {
    // Wait for the new foreground owner's successful SYNC before reopening.
    _paused = false;
  }

  @override
  Future<Reply> request(Command command) async {
    if (command.operation == Operation.ACCOUNT_LINK ||
        command.hasAccountLink()) {
      throw const FormatException('只能通过账号连接处理同步操作。');
    }
    final worker = _worker;
    final foreground = _foreground;
    final snapshotGeneration = command.operation == Operation.SYNC
        ? ++_snapshotGeneration
        : null;
    if (_paused) throw const HarnessInactive();
    final inspecting = command.operation == Operation.INSPECT_HOST;
    final naming = command.operation == Operation.DEVICE_NAME;
    final toolAccess = command.operation == Operation.REVIEW_TOOL;
    final deviceAttachment = command.operation == Operation.DEVICE_ATTACHMENT;
    final accountCommand =
        command.operation == Operation.CONVERSATION ||
        inspecting ||
        naming ||
        toolAccess ||
        deviceAttachment;
    if (accountCommand) {
      final owner = naming
          ? command.deviceName.owner
          : inspecting
          ? command.inspection.owner
          : toolAccess && command.toolAccess.taskId == 0
          ? command.toolAccess.owner
          : toolAccess
          ? worker?.owner ?? ''
          : deviceAttachment
          ? command.attachment.owner
          : command.conversation.owner;
      if (worker == null || worker.owner != owner) {
        throw const HarnessInactive();
      }
      await worker.ensureOpen();
      if (foreground != _foreground || worker != _worker) {
        throw const HarnessInactive();
      }
    }
    final reply = await super.request(command);
    if (foreground != _foreground || worker != _worker) {
      throw const HarnessInactive();
    }
    if (snapshotGeneration != null &&
        snapshotGeneration != _snapshotGeneration) {
      return request(command);
    }
    if (reply.stopping) {
      _foreground++;
      _worker?.pause();
      _clearDevice();
    } else if (reply.hasSnapshot() &&
        reply.snapshot.capabilities.accountLink &&
        reply.snapshot.hasDevice()) {
      final incoming = reply.snapshot.device;
      final current =
          _deviceOwner == worker?.owner &&
              worker != null &&
              _sameProject(_deviceProject, worker.project)
          ? _device
          : null;
      if (_acceptDevice(
        incoming,
        current,
        allowIdentityChange: snapshotGeneration != null,
      )) {
        _device = incoming.deepCopy();
        _deviceOwner = worker?.owner;
        _deviceProject = worker?.project;
        worker?.start(_device!);
      } else if (current != null && incoming.id == current.id) {
        // LocalSession also owns a snapshot. Keep its view monotonic when an
        // older command reply finishes after a rename.
        reply.snapshot.device = current.deepCopy();
      }
    } else if (accountCommand) {
      if (worker != _worker) throw const HarnessInactive();
      if (deviceAttachment
          ? command.attachment.action != AttachmentAction.ATTACHMENT_OUTBOX
          : toolAccess
          ? command.toolAccess.action != AccessAction.ACCESS_LIST
          : naming
          ? command.deviceName.action != DeviceNameAction.CHECK_DEVICE_NAME
          : inspecting
          ? command.inspection.action == InspectionAction.REQUEST_HOST_STATUS
          : command.conversation.action != ConversationAction.READ_CHAT) {
        worker?.wake();
      }
    }
    return reply;
  }
}

class _Worker {
  _Worker(
    this.send,
    this.owner,
    this.project,
    this.access,
    this.makeClient,
    this.onDeviceRenamed,
  );
  final _Request send;
  NearbyMac? nearby;
  final String owner;
  final AuthProject project;
  String? _directoryToken;
  String? Function() access;
  final http.Client Function() makeClient;
  final void Function(DeviceProfile) onDeviceRenamed;
  DeviceProfile? _device;
  http.Client? _client;
  LinkState? _identity;
  LinkState? _roster;
  Future<void>? _opening;
  Timer? _timer;
  bool _running = false;
  bool _soon = false;
  int _epoch = 0;
  int _heartbeat = 0;
  int _directory = 0;
  int _checkActivityAfter = 0;
  int _errors = 0;
  int _activeUntil = 0;

  void start(DeviceProfile device) {
    final current = _device;
    if (current != null &&
        current.id == device.id &&
        (device.revision < current.revision ||
            (device.revision == current.revision &&
                device.name != current.name))) {
      return;
    }
    final identityChanged = current != null && current.id != device.id;
    if (identityChanged) {
      _directoryToken = null;
      _identity = null;
      _roster = null;
    }
    if (identityChanged ||
        _device?.name != device.name ||
        _device?.revision != device.revision) {
      _heartbeat = 0;
      _directory = 0;
    }
    _device = device.deepCopy();
    if (_client == null) {
      nearby?._foreground();
      _client = makeClient();
      wake();
    } else if (_heartbeat == 0) {
      wake();
    }
  }

  void pause({bool logout = false}) {
    final lease = _identity?.lease;
    if (!logout && lease != null) {
      // Native scene retirement releases the controller. LINK_CLOSE is a
      // logout operation and would also cancel this account's active goals.
      unawaited(_retire(lease, LinkAction.LINK_DIRECTORY_PAUSED));
    }
    _directoryToken = null;
    nearby?.stop(suspend: true);
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _client?.close();
    _client = null;
    _identity = null;
    _roster = null;
    _opening = null;
    _running = false;
    _soon = false;
    _heartbeat = 0;
    _directory = 0;
    _checkActivityAfter = 0;
    _errors = 0;
  }

  Future<void> close() async {
    final lease = _identity?.lease;
    nearby?.stop();
    nearby = null;
    pause(logout: true);
    if (lease != null) await _retire(lease, LinkAction.LINK_CLOSE);
  }

  Future<void> _retire(String lease, LinkAction action) async {
    try {
      await send(
        _command(LinkFrame(action: action, owner: owner, lease: lease)),
      ).timeout(const Duration(seconds: 2));
    } catch (_) {
      // The previous engine may already have left, invalidating the lease.
    }
  }

  void _check(int epoch) {
    if (epoch != _epoch || _client == null || access() == null) {
      throw const HarnessInactive();
    }
  }

  void wake() {
    if (_client == null) return;
    _activeUntil = unixTime + 15;
    if (_running) {
      _soon = true;
      return;
    }
    _timer?.cancel();
    _timer = Timer(Duration.zero, () => unawaited(_run()));
  }

  Command _command(LinkFrame frame) => Command(
    version: protocolVersion,
    operation: Operation.ACCOUNT_LINK,
    accountLink: frame,
  );

  Future<LinkState> _ipc(int epoch, LinkFrame frame) async {
    _check(epoch);
    final reply = await send(_command(frame..owner = owner));
    _check(epoch);
    if (!reply.hasAccountLink() ||
        reply.accountLink.lease.isEmpty ||
        (frame.lease.isNotEmpty && frame.lease != reply.accountLink.lease)) {
      // A dropped engine can invalidate an in-flight read. Never retry
      // application writes here. Re-establish just the account channel.
      _identity = null;
      _roster = null;
      _heartbeat = 0;
      _directory = 0;
      throw const HarnessInactive();
    }
    return reply.accountLink;
  }

  Future<void> ensureOpen() {
    if (_identity != null) {
      _check(_epoch);
      return Future.value();
    }
    final epoch = _epoch;
    return _opening ??= _open(epoch).whenComplete(() {
      if (epoch == _epoch) _opening = null;
    });
  }

  Future<void> _open(int epoch) async {
    final identity = await _ipc(epoch, LinkFrame(action: LinkAction.LINK_OPEN));
    _check(epoch);
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(identity.fingerprint) ||
        ((_device?.platform == 'Android' || _device?.platform == 'iOS') &&
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(identity.irohEndpointId)) ||
        identity.publicKey.length != 44) {
      throw const FormatException();
    }
    _identity = identity;
  }

  Future<LinkState> _rows(int epoch, LinkAction action, Json data) async {
    return _blocks(epoch, action, utf8.encode(jsonEncode(data)));
  }

  Future<LinkState> _blocks(
    int epoch,
    LinkAction action,
    Uint8List bytes,
  ) async {
    if (bytes.length > 2 * 1024 * 1024) throw const FormatException();
    const chunk = 48 * 1024;
    late LinkState result;
    for (var i = 0; i < bytes.length; i += chunk) {
      final end = min(bytes.length, i + chunk);
      result = await _ipc(
        epoch,
        LinkFrame(
          action: action,
          lease: _identity!.lease,
          offset: i,
          more: end != bytes.length,
          block: Uint8List.sublistView(bytes, i, end),
        ),
      );
    }
    return result;
  }

  /// Only fixed Supabase endpoints are used. Ignore redirects, never pass a
  /// URL supplied by a row to the HTTP client, and bound both time and size.
  Future<Object?> _web(
    int epoch,
    String path, {
    Map<String, String>? query,
    Json? body,
    String? prefer,
    bool patch = false,
  }) async {
    _check(epoch);
    final request = http.Request(
      body == null
          ? 'GET'
          : patch
          ? 'PATCH'
          : 'POST',
      project.origin.replace(path: path, queryParameters: query),
    )..followRedirects = false;
    request.headers.addAll({
      'apikey': project.key,
      'Authorization': 'Bearer ${access()!}',
      'Content-Type': 'application/json',
      'Prefer': ?prefer,
    });
    if (body != null) request.bodyBytes = utf8.encode(jsonEncode(body));
    final client = _client!;
    Future<Object?> fetch() async {
      final response = await client.send(request);
      final data = BytesBuilder(copy: false);
      await for (final part in response.stream) {
        _check(epoch);
        if (data.length + part.length > 2 * 1024 * 1024) {
          throw const FormatException();
        }
        data.add(part);
      }
      _check(epoch);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const _Denied();
      }
      if (response.statusCode == 400 &&
          path == '/rest/v1/devices' &&
          query?['select']?.contains('activity_at') == true) {
        final error = jsonDecode(utf8.decode(data.takeBytes()));
        if (error is Map &&
            (error['code'] == '42703' || error['code'] == 'PGRST204')) {
          throw const _MissingActivity();
        }
        throw const FormatException();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw const FormatException();
      }
      if (data.isEmpty) return null;
      return jsonDecode(utf8.decode(data.takeBytes()));
    }

    try {
      return await fetch().timeout(const Duration(seconds: 10));
    } catch (error) {
      if (error is! TimeoutException && error is! http.ClientException) {
        rethrow;
      }
      _check(epoch);
      // A directory outage stops the live connection. Keep the native
      // lease and durable outbox while the HTTP pool is replaced.
      if (identical(client, _client)) {
        client.close();
        _client = makeClient();
        _heartbeat = 0;
        _directory = 0;
        _roster = null;
      }
      throw const _RouteLost();
    }
  }

  Future<List<Json>> _page(
    int epoch,
    String table,
    Map<String, String> query,
    int limit,
  ) async {
    final value = await _web(
      epoch,
      '/rest/v1/$table',
      query: {...query, 'user_id': 'eq.$owner', 'limit': '$limit'},
    );
    if (value is! List || value.length > limit) throw const FormatException();
    return value.cast<Json>();
  }

  Future<void> _refresh(int epoch) async {
    final identity = _identity!;
    final device = _device!;
    final token = access()!;
    final at = unixTime;
    if (at >= _heartbeat) {
      await _web(
        epoch,
        '/rest/v1/devices',
        query: const {'on_conflict': 'user_id,cert_sha256'},
        prefer: 'resolution=merge-duplicates,return=minimal',
        body: {
          'user_id': owner,
          'name': device.name,
          'platform': device.platform,
          'cert_sha256': identity.fingerprint,
          'relay_pubkey': identity.publicKey,
          'last_seen_at': at,
        },
      );
      _check(epoch);
      if (_device?.revision == device.revision) _heartbeat = at + 18;
    }
    if (at < _directory && _roster != null && _directoryToken == token) {
      return;
    }
    const fields =
        'id,user_id,cert_sha256,name,platform,last_seen_at,revoked_at,relay_pubkey,'
        'iroh_endpoint_id,iroh_binding_sig,iroh_key_version';
    Future<List<Json>> devicesPage(String select) => _page(epoch, 'devices', {
      'revoked_at': 'is.null',
      'order': 'last_seen_at.desc',
      'select': select,
    }, 256);
    List<Json> devices;
    try {
      devices = await devicesPage(
        at < _checkActivityAfter ? fields : '$fields,activity,activity_at',
      );
    } on _MissingActivity {
      // A pre-0008 project still supplies a complete legacy directory.
      // Only a missing column permits this retry, never a 403 or an outage.
      _check(epoch);
      _checkActivityAfter = at + 600;
      devices = await devicesPage(fields);
    }
    final agents = <Json>[];
    const page = 256;
    while (agents.length < 4096) {
      final rows = await _page(epoch, 'agents', {
        'order': 'id.asc',
        'offset': '${agents.length}',
        'select': 'id,user_id,device_id,agent_key,workspace_id,name',
      }, page);
      agents.addAll(rows);
      if (rows.length < page) break;
    }
    _check(epoch);
    if (token != access()) throw const HarnessInactive();
    final result = await _rows(epoch, LinkAction.LINK_DIRECTORY, {
      'devices': devices,
      'agents': agents,
    });
    _check(epoch);
    if (result.localDeviceId.isEmpty || access() != token) {
      throw const FormatException();
    }
    // The server assigns the device ID. Only Rust can sign the binding,
    // and only after validating the returned account and certificate.
    if (result.irohBindingSig.isNotEmpty) {
      if (result.irohEndpointId != identity.irohEndpointId ||
          result.irohKeyVersion < 1) {
        throw const FormatException();
      }
      final updated = await _web(
        epoch,
        '/rest/v1/devices',
        patch: true,
        query: {
          'select': 'id',
          'id': 'eq.${result.localDeviceId}',
          'user_id': 'eq.$owner',
          'cert_sha256': 'eq.${identity.fingerprint}',
          'revoked_at': 'is.null',
        },
        prefer: 'return=representation',
        body: {
          'iroh_endpoint_id': result.irohEndpointId,
          'iroh_binding_sig': result.irohBindingSig,
          'iroh_key_version': result.irohKeyVersion,
        },
      );
      if (updated is! List ||
          updated.length != 1 ||
          updated.single['id'] != result.localDeviceId) {
        throw const FormatException();
      }
    }
    _roster = result;
    _directoryToken = token;
    _directory = result.irohBindingSig.isEmpty ? at + 10 : 0;
  }

  Future<void> _pauseDirectory(int epoch) async {
    _check(epoch);
    _directory = 0;
    final lease = _identity?.lease;
    if (lease == null) return;
    await _ipc(
      epoch,
      LinkFrame(action: LinkAction.LINK_DIRECTORY_PAUSED, lease: lease),
    );
  }

  Future<void> _sync(int epoch) async {
    await ensureOpen();
    _check(epoch);
    try {
      await _refresh(epoch);
    } on _Denied {
      rethrow;
    } on _RouteLost {
      rethrow;
    } catch (_) {
      await _pauseDirectory(epoch);
      rethrow;
    }
    _check(epoch);
    nearby?._foreground();
    final local = _roster!.localDeviceId;
    final lease = _identity!.lease;
    if (_directoryToken != access()) {
      _directory = 0;
      _soon = true;
      return;
    }
    Future<void> transmit(LinkState state) async {
      _check(epoch);
      if (state.refreshDirectory) _directory = 0;
      if (state.irohActivity) _activeUntil = unixTime + 15;
      if (state.localDeviceId != local) throw const FormatException();
      if (state.hasRenamedDevice()) {
        final applied = state.renamedDevice;
        final current = _device;
        if (current == null || applied.id != current.id) {
          throw const FormatException();
        }
        if (applied.revision > current.revision) {
          _device = applied.deepCopy();
          onDeviceRenamed(_device!);
          _heartbeat = 0;
          _directory = 0;
          _soon = true;
        }
      }
      final path = nearby;
      final route = path?._epoch;
      path?._observe(state);
      for (final item in state.outgoing) {
        if (item.nearby) {
          if (path != null && path._ready && path._epoch == route) {
            await path._native('write', item.sealed);
            _check(epoch);
            if (path._epoch == route && path.verified) path.framesSent++;
          }
        }
        _activeUntil = unixTime + 15;
      }
    }

    final path = nearby;
    if (path != null) {
      await path._step(
        (action, block) => _blocks(epoch, action, block),
        () async {
          await _ipc(
            epoch,
            LinkFrame(action: LinkAction.LINK_NEAR_STOP, lease: lease),
          );
        },
        transmit,
      );
      _check(epoch);
    }
    // Poll even while disconnected to apply local cancellation and deadlines.
    await transmit(
      await _ipc(
        epoch,
        LinkFrame(action: LinkAction.LINK_POLL_LIVE, lease: lease),
      ),
    );
  }

  Future<void> _run() async {
    if (_running || _client == null) return;
    _running = true;
    _soon = false;
    final epoch = _epoch;
    try {
      await _sync(epoch);
      _check(epoch);
      _errors = 0;
    } catch (error) {
      if (_epoch != epoch) return;
      nearby?._suspend();
      _errors = min(_errors + 1, 5);
      // A transport exception and a remote account denial have different
      // semantics. Remove the old directory immediately on explicit denial.
      if (_identity != null && _directoryToken != null && access() == null) {
        _directoryToken = null;
        _directory = 0;
        await _retire(_identity!.lease, LinkAction.LINK_DIRECTORY_PAUSED);
      } else if (error is _RouteLost) {
        try {
          await _pauseDirectory(epoch);
        } catch (_) {
          // If the bridge also disappeared, reopen it on the next sync.
          if (epoch == _epoch) _identity = null;
        }
      } else if (error is _Denied && _identity != null) {
        _directory = 0;
        _roster = null;
        try {
          await _rows(epoch, LinkAction.LINK_DIRECTORY, const {
            'devices': [],
            'agents': [],
          });
        } catch (_) {
          // Empty roster invalidates this lease. No remote operation retries.
        }
      }
    } finally {
      if (_epoch == epoch) {
        _running = false;
        final delay = _errors > 0
            ? Duration(seconds: 1 << _errors)
            : _soon
            ? const Duration(milliseconds: 150)
            : unixTime < _activeUntil
            ? const Duration(milliseconds: 250)
            : const Duration(seconds: 4);
        _timer = Timer(delay, () => unawaited(_run()));
      }
    }
  }
}

class _MissingActivity implements Exception {
  const _MissingActivity();
}

class _RouteLost implements Exception {
  const _RouteLost();
}

class _Denied implements Exception {
  const _Denied();
}
