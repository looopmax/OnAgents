import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_platform/onagents_platform.dart';

void main() {
  test(
    'an unreadable preference falls back to the system, and rapid edits persist in order',
    () async {
      final dir = await Directory.systemTemp.createTemp('oa-appearance-');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/appearance.json').writeAsString('{');
      final mode = AppAppearance(initial: ThemeMode.dark, storageRoot: dir);
      await mode.load();
      expect(mode.mode, ThemeMode.system);
      await Future.wait([
        mode.setMode(ThemeMode.light),
        mode.setMode(ThemeMode.system),
        mode.setMode(ThemeMode.dark),
      ]);
      final next = AppAppearance(storageRoot: dir);
      await next.load();
      expect(next.mode, ThemeMode.dark);
      expect(dir.listSync(), hasLength(1));
      expect(mode.saved, isTrue);
    },
  );
  test(
    'failed writes preserve the current appearance without blocking later updates',
    () async {
      final dir = await Directory.systemTemp.createTemp('oa-theme-');
      addTearDown(() => dir.delete(recursive: true));
      final occupied = await File('${dir.path}/blocked').create();
      final mode = AppAppearance(storageRoot: Directory(occupied.path));
      await mode.setMode(ThemeMode.dark);
      expect(mode.saved, isFalse);
      expect(mode.mode, ThemeMode.dark);
      await occupied.delete();
      await mode.setMode(ThemeMode.dark);
      expect(mode.saved, isTrue);
    },
  );
}
