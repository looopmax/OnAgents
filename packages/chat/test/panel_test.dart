import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

String reply(Object data) =>
    '说明\n```onagents-panel\n${jsonEncode(data)}\n```\n结论';
const chart = {
  'title': 'Host A 相邻采样内存变化',
  'source': 'Mac 长测',
  'labels': ['32 秒', '50 秒', '68 秒', '86 秒'],
  'unit': 'KiB',
  'values': [272, 320, -336, 112],
};
final table = {
  'type': 'table',
  'title': '双向消息回归',
  'source': '测试样本',
  'columns': ['检查点', '累计往返'],
  'rows': [
    for (int i = 1; i <= 12; i++) ['采样 $i', i * 2],
  ],
};

Widget host(
  Widget child, {
  double width = 320,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: ThemeData(
    brightness: brightness,
    colorSchemeSeed: const Color(0xff26744c),
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Center(
        child: SizedBox(width: width, child: child),
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'reply shows both series and accessible data on narrow and wide screens',
    (tester) async {
      final text = reply({
        'type': 'grid',
        'children': [
          {...chart, 'type': 'trend'},
          {...chart, 'type': 'compare'},
        ],
      });
      for (final width in [288.0, 680.0]) {
        await tester.pumpWidget(
          host(
            AgentReply(text, style: const TextStyle()),
            width: width,
            brightness: width < 300 ? Brightness.dark : Brightness.light,
          ),
        );
        expect(find.text('成员标注来源 · Mac 长测'), findsNWidgets(2));
        expect(find.text('趋势 · 单位 KiB'), findsOneWidget);
        expect(find.text('对比 · 单位 KiB'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('68 秒 -336')), findsNWidgets(2));
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.text('查看数据表').first);
      await tester.pumpAndSettle();
      expect(find.text('数值（KiB）'), findsNWidgets(4));
      expect(find.bySemanticsLabel('数值（KiB），-336'), findsOneWidget);
    },
  );

  testWidgets('long rows expand with column labels and visible source', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(AgentReply(reply(table), style: const TextStyle())),
    );
    expect(find.text('检查点'), findsNWidgets(6));
    expect(find.text('采样 12'), findsNothing);
    await tester.ensureVisible(find.text('展开更多（6 / 12）'));
    await tester.tap(find.text('展开更多（6 / 12）'));
    await tester.pumpAndSettle();
    expect(find.text('采样 12'), findsOneWidget);
    expect(find.text('累计往返'), findsNWidgets(12));
    expect(find.text('成员标注来源 · 测试样本'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('malformed or oversized panels keep selectable original only', (
    tester,
  ) async {
    Object nested = table;
    for (int i = 0; i < 5; i++) {
      nested = {
        'type': 'column',
        'children': [nested],
      };
    }
    for (final raw in [
      reply(nested),
      reply({...table, 'url': 'https://example.invalid'}),
      reply({
        ...table,
        'rows': List.filled(101, ['a', 1]),
      }),
      reply({...table, 'columns': List.generate(9, (i) => 'column$i')}),
      reply({
        ...table,
        'rows': [
          ['a' * 161, 2],
        ],
      }),
      reply({
        ...chart,
        'type': 'trend',
        'values': [1],
      }),
      reply({
        ...chart,
        'type': 'compare',
        'values': [1, 2, 3, '4'],
      }),
      reply({
        'type': 'column',
        'children': [
          table,
          {'type': 'script', 'text': 'run()'},
        ],
      }),
      reply('x' * 16385),
      reply('bad').replaceFirst('"bad"', '[' * 200),
    ]) {
      await tester.pumpWidget(host(AgentReply(raw, style: const TextStyle())));
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        raw,
      );
      expect(find.byType(TextButton), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('choice explanation, duplicate tap, retry and expiry', (
    tester,
  ) async {
    var count = 0;
    final spec = UiSurface(
      version: 1,
      id: 'demo',
      title: '交付偏好',
      fields: [
        UiField(
          id: 1,
          kind: UiKind.SINGLE,
          label: '方案',
          required: true,
          options: ['精简版｜只列关键结论', '完整版｜包含背景和数据'],
        ),
      ],
      actions: ['确认方案'],
    );
    Widget form({bool enabled = true, bool submitting = false}) => host(
      AgentSurface(
        surface: spec,
        enabled: enabled,
        submitting: submitting,
        onSubmit: (event) {
          count++;
          expect(event.answers.single.selection.indices, [2]);
        },
      ),
    );
    await tester.pumpWidget(form());
    expect(find.text('只列关键结论'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-choice-1-1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('agent-choice-1-2')));
    await tester.pump();
    await tester.tap(find.text('确认方案'));
    await tester.tap(find.text('确认方案'));
    await tester.pump();
    expect(count, 1);
    expect(find.text('正在提交…'), findsOneWidget);
    await tester.pumpWidget(form(submitting: true));
    await tester.pumpWidget(form(enabled: false));
    await tester.tap(find.text('确认方案'));
    expect(count, 1);
    await tester.pumpWidget(form());
    await tester.tap(find.text('确认方案'));
    expect(count, 2);
  });
}
