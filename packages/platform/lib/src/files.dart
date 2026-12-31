import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:file_selector/file_selector.dart';

const _scopedTools = MethodChannel('dev.looopmax.onagents/scoped-tools.v1');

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

/// Makes an ephemeral implicit macOS bookmark in the Runner process. The
/// bookmark is returned only to the caller and is never stored by this API.
Future<List<int>> scopedDirectoryBookmark(String path) =>
    _bookmark('directoryBookmark', path);

Future<List<int>> scopedFileBookmark(String path) =>
    _bookmark('fileBookmark', path);

Future<List<int>> _bookmark(String method, String path) async {
  if (defaultTargetPlatform != TargetPlatform.macOS || path.isEmpty) {
    return const [];
  }
  try {
    final bytes = await _scopedTools.invokeMethod<Uint8List>(method, path);
    if (bytes != null && bytes.isNotEmpty) return bytes;
  } catch (_) {
    // Platform errors may contain the original location.
  }
  throw const FormatException('授权已失效，请重新选择。');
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
