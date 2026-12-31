import 'dart:convert';

import 'package:file_selector/file_selector.dart';

/// The picker returns references only. The Harness independently inspects each
/// selection, obtains a grant and pins the approved revision before reading.
Future<List<String>> chooseDocuments() async {
  final files = await openFiles(
    acceptedTypeGroups: const [
      XTypeGroup(label: '文本与 Markdown', extensions: ['txt', 'md']),
    ],
  );
  return files.map((file) => file.path).toList();
}

Future<String?> chooseModel() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(label: 'GGUF 模型', extensions: ['gguf']),
    ],
  );
  return file?.path;
}

Future<bool> saveMarkdown(String name, String text) async {
  final location = await getSaveLocation(
    suggestedName: name,
    acceptedTypeGroups: const [
      XTypeGroup(label: 'Markdown', extensions: ['md']),
    ],
  );
  if (location == null) return false;
  await XFile.fromData(
    utf8.encode(text),
    mimeType: 'text/markdown',
  ).saveTo(location.path);
  return true;
}

const _archiveType = XTypeGroup(
  label: 'OnAgents 加密备份',
  extensions: ['onabackup'],
);

Future<String?> chooseArchiveDestination() async => (await getSaveLocation(
  suggestedName: 'OnAgents-${DateTime.now().millisecondsSinceEpoch}.onabackup',
  acceptedTypeGroups: const [_archiveType],
))?.path;

Future<String?> chooseArchiveSource() async =>
    (await openFile(acceptedTypeGroups: const [_archiveType]))?.path;
