// Invoked by tool/check_macos_bookmark.py --gguf with a temporary model clone.
// The child Host is already running when the parent selects the model.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart';

Future<void> main(List<String> args) async {
  final stage = args[0], socket = args[1], dir = args[2], nonce = args[3];
  check(
    Platform.isMacOS &&
        RegExp(r'^[a-f0-9]{16}$').hasMatch(nonce) &&
        (dir.startsWith('/private/tmp/oa-bookmark-') ||
            dir.startsWith('/tmp/oa-bookmark-')) &&
        dir.endsWith('/Selected-$nonce'),
    'expected private GGUF fixture',
  );
  final path = '$dir/A-$nonce.gguf';
  final initial = await waitFor(
    socket,
    (r) => r.snapshot.hasLocalModel(),
    'local model service',
  );
  final model = initial.snapshot.localModel;
  check(
    model.engine && !initial.snapshot.apiDefault,
    'inference-enabled local Host required',
  );
  if (stage == 'restart-file') {
    check(
      model.stage == InstallStage.READY &&
          model.received == model.size &&
          !File(path).existsSync(),
      'private GGUF unavailable without the original',
    );
    log(
      'PASS restarted Host verifies its private GGUF without the external file',
    );
    return;
  }
  check(
    model.stage == InstallStage.MISSING,
    'fixture started with an active model',
  );
  if (stage == 'before') return;
  final grant = base64Decode(stdin.readLineSync()!);
  check(
    grant.isNotEmpty && grant.length <= 16384,
    'invalid fixture grant size',
  );
  Command request(String file, List<int> bytes) =>
      command(Operation.IMPORT_MODEL, text: file)..modelBookmark = bytes;

  Future<Model> settled() async {
    final end = DateTime.now().add(const Duration(seconds: 165));
    do {
      final current = (await send(
        socket,
        command(Operation.SYNC),
      )).snapshot.localModel;
      if (current.stage == InstallStage.READY ||
          current.error.isNotEmpty ||
          current.stage == InstallStage.MISSING) {
        return current;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    } while (DateTime.now().isBefore(end));
    throw TimeoutException('local model did not settle');
  }

  Future<void> withoutGrant(InstallStage expected) async {
    final reply = await send(socket, request(path, []));
    check(reply.error.isEmpty, 'unexpected preflight error: ${reply.error}');
    final denied = await settled();
    check(
      denied.error.contains('无法打开模型') && denied.stage == expected,
      'ungranted import must fail without changing the active model: ${denied.error}',
    );
  }

  for (final bad in [
    request(path, [1, 2, 3]),
    request('$dir/other.gguf', grant),
    command(Operation.SYNC)..modelBookmark = grant,
  ]) {
    check(
      (await send(socket, bad)).error.isNotEmpty,
      'accepted a mismatched model grant',
    );
  }
  await withoutGrant(InstallStage.MISSING);
  log(
    'PASS missing, damaged, wrong-target and out-of-scope model grants denied',
  );

  final active = await ok(socket, request(path, grant));
  check(active.snapshot.activityId.isNotEmpty, 'expected a pending import');
  await ok(
    socket,
    command(Operation.CANCEL_INSTALL)
      ..expectedActivity = active.snapshot.activityId,
  );
  check(
    (await settled()).stage == InstallStage.MISSING,
    'cancelled model became active',
  );
  await withoutGrant(InstallStage.MISSING);
  log('PASS cancellation releases the scoped model grant');

  await ok(socket, request(path, grant));
  final imported = await settled();
  check(
    imported.error.isEmpty &&
        imported.stage == InstallStage.READY &&
        imported.received == model.size &&
        imported.sha256 == model.sha256,
    'GGUF activation failed: ${imported.error}',
  );
  await withoutGrant(InstallStage.READY);
  log(
    'PASS GGUF copy, full verification and local inference completed; grant released',
  );
}
