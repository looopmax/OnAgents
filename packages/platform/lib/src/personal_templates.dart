import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'application_data.dart';

/// Deliberately excludes transcripts, member IDs, budgets and grants.
typedef PersonalTemplate = ({String name, String objective, bool consult});

class PersonalTemplateStore {
  PersonalTemplateStore(this._owner, {Directory? root}) : _root = root;
  final String _owner;
  final Directory? _root;
  Future<void> _pending = Future.value();

  Future<File> _file() async {
    final root = _root?.path ?? await applicationDataPath();
    if (root == null || _owner.trim().isEmpty) {
      throw const FileSystemException();
    }
    final key = sha256.convert(utf8.encode(_owner));
    return File('$root/personal-templates/$key.json');
  }

  Future<List<PersonalTemplate>> load() async {
    await _pending;
    return _read(await _file());
  }

  static bool _valid(PersonalTemplate value) =>
      value.name.trim().isNotEmpty &&
      value.name.runes.length <= 48 &&
      value.objective.trim().isNotEmpty &&
      value.objective.runes.length <= 600;

  Future<List<PersonalTemplate>> _read(File file) async {
    final String raw;
    try {
      raw = await file.readAsString();
    } on PathNotFoundException {
      return [];
    }
    final rows = jsonDecode(raw);
    if (rows is! List) throw const FormatException();
    final items = <PersonalTemplate>[];
    for (final row in rows) {
      if (row case {
        'name': String name,
        'objective': String objective,
        'consult': bool consult,
      }) {
        final item = (name: name, objective: objective, consult: consult);
        if (_valid(item)) {
          items.add(item);
          continue;
        }
      }
      // Never replace a collection that this client could not fully read.
      throw const FormatException();
    }
    return items;
  }

  Future<bool> add(PersonalTemplate value) => _change((items) {
    if (!_valid(value)) throw const FormatException();
    if (items.any((item) => item.name == value.name)) return false;
    items.insert(0, value);
    return true;
  });

  Future<bool> remove(PersonalTemplate value) =>
      _change((items) => items.remove(value));

  Future<bool> _change(bool Function(List<PersonalTemplate>) edit) {
    final operation = _pending.then((_) async {
      final file = await _file();
      final items = await _read(file);
      if (!edit(items)) return false;
      await file.parent.create(recursive: true);
      final temporary = await file.parent.createTemp('.saving-');
      try {
        final next = File('${temporary.path}/templates.json');
        await next.writeAsString(
          jsonEncode([
            for (final item in items)
              {
                'name': item.name,
                'objective': item.objective,
                'consult': item.consult,
              },
          ]),
          flush: true,
        );
        await next.rename(file.path);
      } finally {
        try {
          await temporary.delete(recursive: true);
        } on FileSystemException {
          // Cleanup cannot undo a committed rename.
        }
      }
      return true;
    });
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }
}
