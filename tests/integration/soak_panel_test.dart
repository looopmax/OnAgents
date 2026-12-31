// Exercise the actual chat renderer with the local three-Host run, without
// a network, an account or inference. OA_TEST_PICTURES optionally exports it.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_chat/onagents_chat.dart';

void main() {
  testWidgets('render the measured delivery and memory samples', (
    tester,
  ) async {
    final env = Platform.environment;
    final run =
        jsonDecode(File('../../docs/host-soak.json').readAsStringSync()) as Map;
    final data = (run['points'] as List)
        .map((p) => (p as List).cast<int>())
        .toList();
    expect(run['columns'], [
      's',
      'turns',
      'restarts',
      'A_KiB',
      'B_KiB',
      'C_KiB',
    ]);
    expect(data.last[1], run['turns']);
    final samples = [
      for (var n = 0; n <= 4; n++) data[((data.length - 1) * n / 4).round()],
    ];
    final source = 'Mac 长测 · ${data.length} 次采样';
    final peak = [
      for (final index in [3, 4, 5])
        double.parse(
          (data.map((p) => p[index]).reduce(max) / 1024).toStringAsFixed(1),
        ),
    ];
    final panel = {
      'type': 'column',
      'children': [
        {
          'type': 'grid',
          'children': [
            {
              'type': 'trend',
              'title': '累计消息往返',
              'source': source,
              'unit': '次',
              'labels': [
                for (final point in samples) '${(point[0] / 60).round()} 分',
              ],
              'values': [for (final point in samples) point[1]],
            },
            {
              'type': 'compare',
              'title': '各进程峰值内存',
              'source': source,
              'unit': 'MiB',
              'labels': ['Host A', 'Host B', 'Host C'],
              'values': peak,
            },
          ],
        },
        {
          'type': 'table',
          'title': '消息投递结果',
          'source': '同机三个 Host · 回环授权及推理',
          'columns': ['往返次数', '重启次数', 'P50（毫秒）', 'P95（毫秒）'],
          'rows': [
            [run['turns'], run['restarts'], run['p50_ms'], run['p95_ms']],
          ],
        },
      ],
    };
    await tester.runAsync(() async {
      for (final (family, path) in [
        ('Roboto', env['OA_TEST_FONT']),
        ('MaterialIcons', env['OA_TEST_MATERIAL_ICONS']),
      ]) {
        if (path == null) continue;
        await (FontLoader(
          family,
        )..addFont(File(path).readAsBytes().then(ByteData.sublistView))).load();
      }
    });
    final marker = GlobalKey();
    await tester.binding.setSurfaceSize(const Size(800, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final width in [704.0, 340.0]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            fontFamily: 'Roboto',
            colorSchemeSeed: const Color(0xff116448),
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: marker,
                child: Container(
                  width: width,
                  color: const Color(0xfff4f7f5),
                  padding: const EdgeInsets.all(16),
                  child: AgentReply(
                    '\u0060\u0060\u0060onagents-panel\n${jsonEncode(panel)}\n\u0060\u0060\u0060',
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('累计消息往返'), findsOneWidget);
      expect(find.text('各进程峰值内存'), findsOneWidget);
      expect(find.text('${run['p95_ms']}'), findsOneWidget);
      expect(tester.getSize(find.byKey(marker)).height, lessThan(1500));
      expect(tester.takeException(), isNull);
      if (env['OA_TEST_PICTURES'] case final String folder) {
        await tester.runAsync(() async {
          final frame =
              marker.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await frame.toImage(pixelRatio: 1.5);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          await File(
            '$folder/host-panel-${width.toInt()}.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
    }
  });
}
