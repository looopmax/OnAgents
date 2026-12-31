// The parent app and Host have separate PIDs. Only this synthetic driver
// bridges the temporary bookmark through the same SDK command as Flutter.
import 'dart:convert';
import 'dart:io';

import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/native.dart';

import 'smoke_support.dart';

Future<void> refused(String label, Future<Object?> Function() action) async {
  try {
    await action();
  } on FormatException {
    return;
  }
  throw StateError('unexpectedly allowed $label');
}

Future<void> main(List<String> args) async {
  final stage = args[0], socket = args[1], folder = args[2];
  final nonce = args[3], model = args[4];
  check(
    Platform.isMacOS &&
        RegExp(r'^[a-f0-9]{16}$').hasMatch(nonce) &&
        (folder.startsWith('/private/tmp/oa-bookmark-') ||
            folder.startsWith('/tmp/oa-bookmark-')) &&
        folder.endsWith('/Selected-$nonce'),
    'expected private fixture',
  );
  await waitForFixtureProvider(socket, model);
  if (stage == 'before') {
    await ok(
      socket,
      command(
        Operation.SAVE_MEMBER,
        member: Member(
          name: 'Bookmark fixture',
          instructions: 'Reply fixture.',
        ),
      ),
    );
    final ready = await ok(socket, command(Operation.SYNC));
    await ok(
      socket,
      command(
        Operation.START,
        text: 'Reply to this synthetic setup prompt.',
        expectedRecipient: ready.snapshot.taskRecipient.binding,
      ),
    );
    await waitFor(
      socket,
      (r) => r.snapshot.selected.row.stage == Stage.REVIEW,
      'fixture task ready',
    );
  }
  final task = selected(await ok(socket, command(Operation.SYNC))).row;
  final scoped = ScopedToolClient.forTask(
    NativeTransport('', socket),
    taskId: task.id,
    revision: task.revision,
  );
  const filename = 'source.txt';
  final source = File('$folder/$filename');
  final original = 'synthetic-$nonce\n', replacement = 'updated-$nonce\n';
  Future<ToolAccessReply> read(
    List<int> grant, {
    String? directory,
    String? target,
  }) => scoped.prepare(
    kind: AccessKind.ACCESS_READ,
    directory: directory ?? folder,
    directoryBookmark: grant,
    target: target ?? filename,
  );
  Future<void> noGrant() =>
      refused('external file without an active bookmark', () => read([]));
  if (stage == 'before' || stage == 'restart') {
    await noGrant();
    log('PASS sandboxed Host cannot prepare an unselected external directory');
    return;
  }
  final bytes = base64Decode(stdin.readLineSync()!);
  check(
    bytes.isNotEmpty && bytes.length <= 16384,
    'expected ephemeral bookmark',
  );
  await noGrant(); // Selecting a directory in the parent alone must not authorize the live child.
  await refused('corrupt bookmark', () => read([1, 2, 3]));
  await refused(
    'bookmark applied to a sibling',
    () => read(
      bytes,
      directory: '${Directory(folder).parent.path}/Sibling-$nonce',
    ),
  );
  await refused('parent path', () => read(bytes, target: '../source.txt'));
  await refused('symlink to sibling', () => read(bytes, target: 'link.txt'));
  final pending = await read(bytes);
  check(
    pending.items.first.phase == AccessPhase.ACCESS_PENDING &&
        pending.content.isEmpty,
    'PREPARE disclosed file contents',
  );
  await refused('unapproved disclosure', () => scoped.reveal(pending.receipt));
  await scoped.refuse(pending.receipt);
  await refused('replayed refusal', () => scoped.allow(pending.receipt));
  await noGrant();
  final request = await read(bytes);
  await scoped.allow(request.receipt);
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while ((await scoped.list(
        request.receipt,
      )).items.firstWhere((e) => e.id == request.receipt).phase ==
      AccessPhase.ACCESS_RUNNING) {
    check(DateTime.now().isBefore(deadline), 'file read did not complete');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  check(
    utf8.decode((await scoped.reveal(request.receipt)).content) == original,
    'approved read returned wrong bytes',
  );
  await refused('second disclosure', () => scoped.reveal(request.receipt));
  await noGrant();
  final copy = await scoped.prepare(
    kind: AccessKind.ACCESS_WRITE,
    directory: folder,
    directoryBookmark: bytes,
    target: 'copy.txt',
    text: original,
  );
  final output = File('$folder/copy.txt');
  check(!output.existsSync(), 'copy written before approval');
  await scoped.allow(copy.receipt);
  check(
    output.readAsStringSync() == original,
    'approved copy differs from source',
  );
  await noGrant();
  final write = await scoped.prepare(
    kind: AccessKind.ACCESS_WRITE,
    directory: folder,
    directoryBookmark: bytes,
    target: filename,
    text: replacement,
  );
  final backup = File('$folder/${write.items.first.recovery}');
  check(
    source.readAsStringSync() == original && !backup.existsSync(),
    'overwrite touched files before approval',
  );
  await scoped.allow(write.receipt);
  check(
    source.readAsStringSync() == replacement &&
        backup.readAsStringSync() == original,
    'overwrite or recovery copy differs from approved bytes',
  );
  await refused(
    'overwritten receipt replay',
    () => scoped.allow(write.receipt),
  );
  await noGrant();
  log(
    'PASS real ephemeral bookmark, path match, explicit read/copy/overwrite, recovery bytes',
  );
  log(
    'PASS failed/pending/rejected/replayed requests, single reveal, grant released after each decision',
  );
}
