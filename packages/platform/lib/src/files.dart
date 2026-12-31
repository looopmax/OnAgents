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

/// Returns a selected path for passing to the local approval service. The app
/// must never open or inspect the selected path itself.
Future<String?> chooseScopedToolFile() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: '文本与图片',
        extensions: ['txt', 'md', 'csv', 'log', 'json', 'png', 'jpg', 'jpeg'],
      ),
    ],
  );
  return file?.path;
}

Future<String?> chooseScopedToolDirectory() => getDirectoryPath();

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
