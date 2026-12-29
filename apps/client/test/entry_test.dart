import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/main.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'fake_auth.dart';

import 'local_test.dart' show MemoryLink, fixture;

void main() {
  testWidgets('an unavailable platform never starts a simulated workspace', (
    tester,
  ) async {
    await tester.pumpWidget(const OnAgents(transport: null));
    await tester.pumpAndSettle();
    expect(find.text('本机服务不可用'), findsOneWidget);
    expect(find.text('项目周报组'), findsNothing);
  });

  testWidgets('the application opens an injected transport exactly once', (
    tester,
  ) async {
    final link = MemoryLink(fixture(null));
    await tester.pumpWidget(OnAgents(transport: link, auth: FakeAuth()));
    await tester.pumpAndSettle();
    expect(link.requests.map((c) => c.operation), [Operation.SYNC]);
    expect(link.starts, 0);
    expect(find.text('本机服务不可用'), findsNothing);
    expect(find.text('体验模拟群聊'), findsNothing);
    await tester.pumpWidget(const OnAgents(transport: null));
    await tester.pumpAndSettle();
  });
}
