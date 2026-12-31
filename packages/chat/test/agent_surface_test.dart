import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

void main() {
  UiSurface surface({
    int? version = 1,
    String id = 'surface-a',
    List<UiField> fields = const [],
    List<String> actions = const ['Continue'],
  }) => UiSurface(
    version: version,
    id: id,
    title: 'Panel',
    description: 'A short explanation.',
    fields: fields,
    actions: actions,
  );

  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );

  testWidgets('renders dynamic controls and submits typed answers', (
    tester,
  ) async {
    UiEvent? submitted;
    final spec = surface(
      fields: [
        UiField(
          id: 11,
          kind: UiKind.SINGLE,
          label: 'Single choice',
          options: ['First', 'Second'],
          required: true,
        ),
        UiField(
          id: 12,
          kind: UiKind.MULTIPLE,
          label: 'Many choices',
          options: ['Alpha', 'Beta', 'Gamma'],
        ),
        UiField(id: 13, kind: UiKind.TEXT, label: 'Short text', required: true),
        UiField(id: 14, kind: UiKind.TOGGLE, label: 'Enabled'),
        UiField(id: 15, kind: UiKind.NOTE, label: 'An explanatory note.'),
      ],
      actions: ['First action', 'Second action'],
    );
    await tester.pumpWidget(
      host(AgentSurface(surface: spec, onSubmit: (event) => submitted = event)),
    );

    expect(find.text('A short explanation.'), findsOneWidget);
    expect(find.text('An explanatory note.'), findsOneWidget);
    expect(find.text('可选择多项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('agent-choice-11-2')));
    await tester.tap(find.byKey(const ValueKey('agent-choice-12-1')));
    await tester.tap(find.byKey(const ValueKey('agent-choice-12-3')));
    await tester.ensureVisible(find.text('Second action'));
    await tester.tap(find.text('Second action'));
    await tester.pump();
    expect(submitted, isNull, reason: 'required text must be supplied');

    await tester.enterText(find.byType(TextFormField), '  answer  ');
    await tester.tap(find.text('Enabled'));
    await tester.ensureVisible(find.text('Second action'));
    await tester.tap(find.text('Second action'));
    await tester.pump();

    expect(submitted, isNotNull);
    expect(submitted!.surfaceId, 'surface-a');
    expect(submitted!.action, 2);
    expect(submitted!.answers.map((answer) => answer.fieldId), [
      11,
      12,
      13,
      14,
    ]);
    expect(submitted!.answers[0].whichValue(), UiAnswer_Value.selection);
    expect(submitted!.answers[0].selection.indices, [2]);
    expect(submitted!.answers[1].whichValue(), UiAnswer_Value.selection);
    expect(submitted!.answers[1].selection.indices, [1, 3]);
    expect(submitted!.answers[2].whichValue(), UiAnswer_Value.text);
    expect(submitted!.answers[2].text, 'answer');
    expect(submitted!.answers[3].whichValue(), UiAnswer_Value.checked);
    expect(submitted!.answers[3].checked, isTrue);
  });

  testWidgets('does not submit missing or unknown versions', (tester) async {
    for (final spec in [surface(version: null), surface(version: 2)]) {
      var submissions = 0;
      await tester.pumpWidget(
        host(AgentSurface(surface: spec, onSubmit: (_) => submissions++)),
      );
      expect(find.text('当前版本无法显示这份交互，请更新客户端。'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
      expect(submissions, 0);
    }
  });

  testWidgets('changing form id clears previously entered values', (
    tester,
  ) async {
    UiEvent? submitted;
    UiSurface form(String id) => surface(
      id: id,
      fields: [
        UiField(id: 1, kind: UiKind.TEXT, label: 'Text'),
        UiField(
          id: 2,
          kind: UiKind.MULTIPLE,
          label: 'Choices',
          options: ['One', 'Two'],
        ),
        UiField(id: 3, kind: UiKind.TOGGLE, label: 'Switch'),
      ],
    );

    await tester.pumpWidget(
      host(
        AgentSurface(
          surface: form('old'),
          onSubmit: (event) => submitted = event,
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'old value');
    await tester.tap(find.byKey(const ValueKey('agent-choice-2-2')));
    await tester.tap(find.text('Switch'));
    await tester.pump();

    await tester.pumpWidget(
      host(
        AgentSurface(
          surface: form('new'),
          onSubmit: (event) => submitted = event,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('old value'), findsNothing);
    expect(
      tester
          .widget<FilterChip>(find.byKey(const ValueKey('agent-choice-2-2')))
          .selected,
      isFalse,
    );
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );

    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(submitted!.surfaceId, 'new');
    // Empty optional text and choices are omitted. The toggle is explicit.
    expect(submitted!.answers.map((answer) => answer.fieldId), [3]);
    expect(submitted!.answers.first.whichValue(), UiAnswer_Value.checked);
    expect(submitted!.answers.first.checked, isFalse);
  });

  testWidgets('fits a 350 pixel wide viewport', (tester) async {
    tester.view.physicalSize = const Size(350, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      host(
        AgentSurface(
          surface: surface(
            fields: [
              UiField(
                id: 1,
                kind: UiKind.MULTIPLE,
                label: 'Choices',
                options: ['A longer first option', 'Another option'],
              ),
              UiField(id: 2, kind: UiKind.TEXT, label: 'Text'),
            ],
            actions: ['Primary action', 'Secondary action'],
          ),
          onSubmit: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('receipt displays history without editable controls', (
    tester,
  ) async {
    final spec = surface(
      fields: [
        UiField(id: 1, kind: UiKind.TEXT, label: 'Text'),
        UiField(
          id: 2,
          kind: UiKind.SINGLE,
          label: 'Choice',
          options: ['One', 'Two'],
        ),
        UiField(id: 3, kind: UiKind.TOGGLE, label: 'Switch'),
      ],
      actions: ['Save'],
    );
    final receipt = UiEvent(
      version: 1,
      surfaceId: 'surface-a',
      action: 1,
      answers: [
        UiAnswer(fieldId: 1, text: 'Recorded text'),
        UiAnswer(fieldId: 2, selection: UiSelection(indices: [2])),
        UiAnswer(fieldId: 3, checked: true),
      ],
    );
    await tester.pumpWidget(host(AgentReceipt(surface: spec, event: receipt)));
    await tester.tap(find.text('已回复 · Save'));
    await tester.pumpAndSettle();

    expect(find.text('Panel'), findsOneWidget);
    expect(find.text('Text　Recorded text'), findsOneWidget);
    expect(find.text('Choice　Two'), findsOneWidget);
    expect(find.text('Switch　是'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byType(FilterChip), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });
}
