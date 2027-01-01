part of 'github_auth.dart';

typedef DeviceFacts = ({
  String hostname,
  String system,
  String architecture,
  String user,
  List<String> addresses,
});

InternetAddress? _endpointAddress(String value) {
  // SocketAddr brackets IPv6 when it includes a port. Bare IPv6 stays intact.
  final endpoint = RegExp(
    r'^(?:\[([^\]]+)\]|([^:]+)):(\d{1,5})$',
  ).firstMatch(value);
  if (endpoint == null) return InternetAddress.tryParse(value);
  final port = int.parse(endpoint[3]!);
  if (port == 0 || port > 65535) return null;
  return InternetAddress.tryParse(endpoint[1] ?? endpoint[2]!);
}

abstract interface class DeviceDirectory {
  Future<void> publish(String owner, String localId, String architecture);
  Future<DeviceFacts> inspect(String owner, String id, String fingerprint);
  Future<bool> remove(
    String owner,
    String localId,
    String id,
    String fingerprint,
  );
}

class _Devices implements DeviceDirectory {
  _Devices(this.login);
  final GitHubLogin login;

  Future<Object?> _request(
    String owner,
    String method, {
    Map<String, String>? query,
    Json? data,
  }) async {
    final epoch = login._epoch;
    final project = login._api!.project;
    var session = login._session;
    if (session == null || session.id != owner) throw AuthProblem.denied;
    if (session.expires <= unixTime) {
      // A desktop Host can rotate its token independently.
      final stored = await login.platform.read();
      if (stored == null) throw AuthProblem.expired;
      session = AuthSession.fromDisk(stored, project);
      if (session.id != owner || session.expires <= unixTime) {
        throw AuthProblem.expired;
      }
    }
    login._check(epoch);
    final request =
        http.Request(
            method,
            project.origin.replace(
              path: method == 'POST'
                  ? '/rest/v1/rpc/remove_account_device'
                  : '/rest/v1/devices',
              queryParameters: query,
            ),
          )
          ..followRedirects = false
          ..headers.addAll({
            'apikey': project.key,
            'Authorization': 'Bearer ${session.access}',
            'Content-Type': 'application/json',
          });
    if (data != null) request.bodyBytes = utf8.encode(jsonEncode(data));
    final response = await login._client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    login._check(epoch);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AuthProblem.network;
    }
    if (response.bodyBytes.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  @override
  Future<void> publish(
    String owner,
    String localId,
    String architecture,
  ) async {
    final user = Platform.isWindows
        ? Platform.environment['USERNAME']
        : Platform.environment['USER'];
    await _request(
      owner,
      'PATCH',
      query: {
        'id': 'eq.$localId',
        'user_id': 'eq.$owner',
        'revoked_at': 'is.null',
      },
      data: {
        'client_info': {
          if (!Platform.isAndroid && !Platform.isIOS)
            'hostname': Platform.localHostname,
          'system': Platform.operatingSystemVersion,
          'architecture': architecture,
          if (!Platform.isAndroid && !Platform.isIOS && user != null)
            'user': user,
        },
      },
    );
  }

  @override
  Future<DeviceFacts> inspect(
    String owner,
    String id,
    String fingerprint,
  ) async {
    final rows =
        await _request(
              owner,
              'GET',
              query: {
                'id': 'eq.$id',
                'user_id': 'eq.$owner',
                'cert_sha256': 'eq.$fingerprint',
                'revoked_at': 'is.null',
                'limit': '1',
              },
            )
            as List;
    final row = rows.single as Json;
    if (row['id'] != id ||
        row['cert_sha256'] != fingerprint ||
        row['user_id'] != owner ||
        row['revoked_at'] != null) {
      throw AuthProblem.denied;
    }
    final info = row['client_info'];
    String field(String key) {
      final value = info is Json ? info[key] : null;
      return value is String && value.length <= 200
          ? value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim()
          : '';
    }

    final endpoints = row['endpoints'];
    final addresses = <String>{};
    if (endpoints is List) {
      for (final entry in endpoints.whereType<String>().take(12)) {
        final ip = _endpointAddress(entry);
        if (ip != null &&
            !ip.isLoopback &&
            !ip.isMulticast &&
            ip.rawAddress.any((byte) => byte != 0)) {
          addresses.add(ip.address);
        }
      }
    }
    return (
      hostname: field('hostname'),
      system: field('system'),
      architecture: field('architecture'),
      user: field('user'),
      addresses: addresses.toList(),
    );
  }

  @override
  Future<bool> remove(
    String owner,
    String localId,
    String id,
    String fingerprint,
  ) async {
    if (localId.isEmpty || id.isEmpty || id == localId || fingerprint.isEmpty) {
      return false;
    }
    return await _request(
          owner,
          'POST',
          data: {
            'p_current_device_id': localId,
            'p_device_id': id,
            'p_host_id': fingerprint,
          },
        ) ==
        true;
  }
}
