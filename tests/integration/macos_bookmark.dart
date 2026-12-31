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
  } on ScopedToolFailure {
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
  final fileOnly = stage == 'file' || stage == 'restart-file';
  final filename = fileOnly ? 'A-$nonce.txt' : 'source.txt';
  final source = File('$folder/$filename');
  final original = 'synthetic-$nonce\n', replacement = 'updated-$nonce\n';
  Future<ToolAccessReply> read(
    List<int> grant, {
    String? directory,
    String? target,
  }) => scoped.prepare(
    kind: AccessKind.ACCESS_READ,
    directory: directory ?? folder,
    directoryBookmark: fileOnly ? const [] : grant,
    fileBookmark: fileOnly ? grant : const [],
    target: target ?? filename,
  );
  Future<void> noGrant() =>
      refused('external file without an active bookmark', () => read([]));
  if (stage == 'before' || stage.startsWith('restart')) {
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
  if (fileOnly) {
    await refused(
      'a different file in the same folder',
      () => read(bytes, target: 'source.txt'),
    );
    await refused(
      'escalate file grant to directory',
      () => scoped.prepare(
        kind: AccessKind.ACCESS_READ,
        directory: folder,
        target: filename,
        directoryBookmark: bytes,
      ),
    );
  } else {
    await refused(
      'apply a directory grant as a file',
      () => scoped.prepare(
        kind: AccessKind.ACCESS_READ,
        directory: folder,
        target: filename,
        fileBookmark: bytes,
      ),
    );
  }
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
  Future<String> finish(ToolAccessReply request) async {
    await scoped.allow(request.receipt);
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (true) {
      final receipt = (await scoped.list(
        request.receipt,
      )).items.firstWhere((e) => e.id == request.receipt);
      if (receipt.phase != AccessPhase.ACCESS_RUNNING) {
        check(
          receipt.phase == AccessPhase.ACCESS_READY,
          'approved ${receipt.kind} ended in ${receipt.phase} ${receipt.issue}',
        );
        return utf8.decode((await scoped.reveal(request.receipt)).content);
      }
      check(
        DateTime.now().isBefore(deadline),
        'file operation did not complete',
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  final request = await read(bytes);
  check(
    await finish(request) == original,
    'approved read returned wrong bytes',
  );
  await refused('second disclosure', () => scoped.reveal(request.receipt));
  await noGrant();
  if (fileOnly) {
    for (final kind in [AccessKind.ACCESS_COUNT, AccessKind.ACCESS_SORT]) {
      final result = await finish(
        await scoped.prepare(
          kind: kind,
          directory: folder,
          target: filename,
          fileBookmark: bytes,
        ),
      );
      if (kind == AccessKind.ACCESS_COUNT) {
        check(
          result.trim().split(RegExp(r'\s+')).join(' ') ==
              '1 1 ${original.length}',
          'incorrect word count',
        );
      } else {
        check(result == original, 'incorrect sort');
      }
      await noGrant();
    }
    log(
      'PASS approved exact file read, count and sort; adjacent file, scope changes and unauthorized reads rejected',
    );
    return;
  }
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
