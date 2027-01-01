import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/workspace/controller.dart';
import 'package:onagents/workspace/quick_model_picker.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

class _Session extends Fake implements LocalSession {
  @override
  bool get supportsModels => true;
  @override
  Future<void> refresh({int? select, int? page}) async {}
}

class _Controller extends Fake implements WorkspaceController {
  @override
  final session = _Session();
  @override
  bool get ready => true;
  @override
  bool get generating => false;
  @override
  bool get isRemote => false;
  @override
  bool modelReady(ChatBackend? backend) => true;
  @override
  String selected = 'agent/a';
  @override
  ChatAgent agent = ChatAgent(
    id: 'a',
    revision: 3,
    role: 'writer',
    style: 'concise',
    member: Member(name: 'A', instructions: 'test'),
    hiddenFromAccount: true,
  );
  @override
  final book = ConversationView(
    thread: 'agent/a',
    draft: '尚未发送',
    modelOptions: ChatModelOptions(local: ChatModelLimits(name: 'local')),
  );
  @override
  Future<bool> saveAgent(ChatAgent value) async {
    saves++;
    agent = value;
    return true;
  }

  @override
  Future<void> refreshDirectory() async {
    refreshes++;
  }

  int saves = 0, refreshes = 0;
  ModelProviderSettings stored = ModelProviderSettings(
    mode: 'local_gguf',
    providerName: 'One',
    model: 'org/current',
    apiKey: 'first-key',
    baseUrl: 'https://one.invalid/v1',
    providers: [
      ModelProviderSettings(
        providerName: 'Two',
        model: 'org/other',
        apiKey: 'second-key',
        baseUrl: 'https://two.invalid/v1',
      ),
    ],
  );
  int writes = 0;
  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(right: 64, bottom: 24),
            child: Align(
              alignment: Alignment.bottomRight,
              child: QuickModelSelect(
                this,
                () {},
                builder: (onPressed) =>
                    TextButton(onPressed: onPressed, child: const Text('打开')),
                load: () async => stored,
                save: (next) async {
                  stored = next;
                  writes++;
                  return null;
                },
                fetch: (s) async {
                  expect(s.apiKey, 'second-key');
                  expect(s.providers, isEmpty);
                  return ['org/filtered', 'org/chosen'];
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tap(t, find.text('打开'));
  }
}

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void expectNoModal() {
  expect(find.byType(MenuAnchor), findsWidgets);
  expect(find.byType(Dialog), findsNothing);
  expect(find.byType(AlertDialog), findsNothing);
  expect(find.byType(BottomSheet), findsNothing);
}

void main() {
  testWidgets('select opens above the trigger and dismisses on outside tap', (
    t,
  ) async {
    final c = _Controller();
    await c.open(t);
    expectNoModal();
    final anchor = t.getRect(find.widgetWithText(TextButton, '打开'));
    final last = t.getRect(find.text('管理模型与服务商'));
    expect(last.bottom, lessThanOrEqualTo(anchor.top));
    expect(anchor.top - last.bottom, lessThan(56));
    expect(last.center.dx, greaterThan(400));
    expect(find.text('org/current'), findsOneWidget);
    await t.tapAt(const Offset(16, 16));
    await t.pumpAndSettle();
    expect(find.text('org/current'), findsNothing);
    expect(find.text('打开'), findsOneWidget);
    expect(c.saves, 0);
    expect(c.writes, 0);
  });

  testWidgets('local switch preserves the entire profile and draft', (t) async {
    final c = _Controller();
    final expected = c.agent.deepCopy()..backend = ChatBackend.DEVICE_GGUF;
    await c.open(t);
    await tap(t, find.text('本机 GGUF'));
    expect(c.agent, expected);
    expect(c.writes, 0);
    expect(c.saves, 1);
    expect(c.book.draft, '尚未发送');
  });

  testWidgets(
    'choose fetched ID on narrow screen, confirm scope, preserve mode and spare key',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = _Controller();
      await c.open(t);
      await tap(t, find.byTooltip('获取模型列表').last);
      expectNoModal();
      await t.enterText(find.byType(TextField), 'chosen');
      await t.pumpAndSettle();
      expect(find.text('org/filtered'), findsNothing);
      await tap(t, find.text('org/chosen'));
      expectNoModal();
      expect(find.textContaining('本机所有使用该接口'), findsOneWidget);
      expect(c.writes, 0);
      await tap(t, find.text('确认切换'));
      expect(c.stored.mode, 'local_gguf');
      expect(c.stored.apiKey, 'second-key');
      expect(c.stored.providers.single.apiKey, 'first-key');
      expect(c.stored.model, 'org/chosen');
      expect(c.agent.backend, ChatBackend.DEVICE_API);
      expect(c.refreshes, 1);
      expect(c.writes, 1);
      expect(c.book.draft, '尚未发送');
    },
  );

  testWidgets(
    'cancel device change without saving or replacing the current agent',
    (t) async {
      final c = _Controller();
      await c.open(t);
      await tap(t, find.text('org/other'));
      await t.tapAt(const Offset(16, 16));
      await t.pumpAndSettle();
      expect(c.writes, 0);
      expect(c.saves, 0);
      expect(c.stored.model, 'org/current');
      expect(c.book.draft, '尚未发送');
    },
  );

  testWidgets(
    'incompatible agent tuning is only cleared after explicit confirmation',
    (t) async {
      final c = _Controller();
      c.agent.tuning = AgentTuning(modelId: 'old', api: true);
      await c.open(t);
      await tap(t, find.text('本机 GGUF'));
      expect(find.textContaining('清除这组参数'), findsOneWidget);
      expect(c.agent.hasTuning(), isTrue);
      expect(c.saves, 0);
      await tap(t, find.text('确认切换'));
      expect(c.agent.backend, ChatBackend.DEVICE_GGUF);
      expect(c.agent.hasTuning(), isFalse);
      expect(c.writes, 0);
    },
  );

  testWidgets(
    'a pinned API can switch to another saved provider without editing the agent',
    (t) async {
      final c = _Controller();
      c.stored.mode = 'openai';
      c.agent.backend = ChatBackend.DEVICE_API;
      c.agent.tuning = AgentTuning(modelId: 'old', api: true);
      await c.open(t);
      await tap(t, find.text('org/other'));
      expect(find.textContaining('跟随默认的任务'), findsOneWidget);
      await tap(t, find.text('确认切换'));
      expect(c.stored.mode, 'openai');
      expect(c.stored.model, 'org/other');
      expect(c.agent.tuning.modelId, 'old');
      expect(c.writes, 1);
      expect(c.saves, 0);
    },
  );
  for (final changed in ['conversation', 'credential']) {
    testWidgets('do not apply stale confirmation after $changed changes', (
      t,
    ) async {
      final c = _Controller();
      await c.open(t);
      await tap(t, find.text('org/other'));
      if (changed == 'conversation') {
        c.selected = 'agent/b';
      } else {
        c.stored = c.stored.withProviders([
          c.stored.providers.single.withProviders([])..apiKey = 'rotated',
        ]);
      }
      await tap(t, find.text('确认切换'));
      expect(c.writes, 0);
      expect(c.saves, 0);
      expect(find.textContaining('会话或模型配置已变化'), findsOneWidget);
    });
  }
  testWidgets(
    'pin active API or return to device default without changing provider',
    (t) async {
      final c = _Controller();
      await c.open(t);
      await tap(t, find.text('org/current'));
      await tap(t, find.text('确认切换'));
      expect(c.agent.backend, ChatBackend.DEVICE_API);
      await tap(t, find.text('打开'));
      await tap(t, find.text('跟随设备默认'));
      expect(c.agent.backend, ChatBackend.DEVICE_DEFAULT);
      expect(c.writes, 0);
      expect(c.saves, 2);
    },
  );
}
