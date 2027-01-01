import 'dart:convert';
import 'dart:io';

/// The bundled Host is the sole macOS Keychain client. Never pass a secret
/// through argv, logs, environment variables or an agent command channel.
Future<Map<String, dynamic>?> privateStore(
  String operation, [
  Map<String, dynamic>? record,
]) async {
  late final Process process;
  try {
    process = await Process.start(
      '${File(Platform.resolvedExecutable).parent.path}/onagents-host',
      const ['--private-store'],
    );
  } catch (_) {
    throw const PrivateStoreUnavailable();
  }
  try {
    final received = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.drain<void>();
    process.stdin.add(utf8.encode(jsonEncode({operation: record})));
    await process.stdin.close();
    final interactive =
        operation == 'request_keychain_access' ||
        operation == 'request_provider_access';
    final status = await process.exitCode.timeout(
      interactive ? const Duration(minutes: 3) : const Duration(seconds: 15),
    );
    final data = await received;
    await errors;
    if (status != 0) throw const PrivateStoreUnavailable();
    final response = jsonDecode(data);
    if (interactive && response != true) {
      throw const PrivateStoreUnavailable();
    }
    if (response == null || response == true) return null;
    if (response is Map<String, dynamic>) return response;
    throw const PrivateStoreUnavailable();
  } catch (_) {
    process.kill();
    throw const PrivateStoreUnavailable();
  }
}

/// Never expose system errors or a decoded payload to crash reporting.
class PrivateStoreUnavailable implements Exception {
  const PrivateStoreUnavailable();
  @override
  String toString() => '系统钥匙串不可用，请解锁设备后重试。';
}

bool get requiresHostKeychainAccess => Platform.isMacOS;

/// Foreground startup or an explicit retry. Background Hosts never call this.
Future<bool> requestHostKeychainAccess() =>
    _requestAccess('request_keychain_access');

Future<bool> requestProviderAccess() =>
    _requestAccess('request_provider_access');

Future<bool> _requestAccess(String operation) async {
  if (!requiresHostKeychainAccess) return false;
  try {
    await privateStore(operation);
    return true;
  } on PrivateStoreUnavailable {
    return false;
  }
}
