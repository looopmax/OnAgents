import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/acp_details.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

void main() {
  testWidgets('compact model status fits narrow layouts with enlarged text', (
    t,
  ) async {
    final service = AcpService(
      title: 'OnAgents Harness',
      name: 'onagents-harness',
      version: '0.6.0',
      protocolVersion: 1,
      transport: 'stdio',
      textPrompt: true,
      cancellation: true,
    );
    Future<void> render() => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: SizedBox(width: 240, child: AcpDetails(service: service)),
          ),
        ),
      ),
    );
    await render();
    expect(find.text('默认模型未就绪'), findsOneWidget);
    expect(find.text('OnAgents Harness · 0.6.0'), findsOneWidget);
    expect(
      find.textContaining('ACP v1 · stdio · 按需启动 · 文本对话 · 可取消'),
      findsOneWidget,
    );
    expect(find.byType(IconButton), findsNothing);
    expect(t.takeException(), isNull);
    expect(find.textContaining('ACP v2'), findsNothing);
    service.supportedProtocolVersions.add(1);
    await render();
    expect(find.textContaining('ACP v2'), findsNothing);
    service.supportedProtocolVersions.add(2);
    service.modelReady = true;
    await render();
    expect(find.text('默认模型已配置'), findsOneWidget);
    expect(find.textContaining('ACP v1 · stdio'), findsOneWidget);
    expect(find.textContaining('ACP v2（预览）'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('legacy missing information and controller are distinguished', (
    t,
  ) async {
    for (final controller in [false, true]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AcpDetails(service: null, controller: controller),
          ),
        ),
      );
      expect(
        find.textContaining(controller ? '仅用于控制' : '暂未获取'),
        findsOneWidget,
      );
      expect(find.textContaining('stdio'), findsNothing);
      expect(find.textContaining('已配置'), findsNothing);
    }
  });
}
