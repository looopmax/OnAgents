import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onagents/settings/inference_usage.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

void main() {
  testWidgets('用量维度可切换，缺失用量及接口费用明确标注未知', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InferenceUsage([
            InferenceUsageEntry(
              member: '编辑',
              model: '模型甲',
              task: '任务甲',
              calls: 1,
              missingUsage: 1,
              external: true,
            ),
            InferenceUsageEntry(
              member: '编辑',
              model: '模型乙',
              task: '任务乙',
              calls: 1,
              missingUsage: 1,
            ),
          ]),
        ),
      ),
    );
    expect(find.text('编辑'), findsOneWidget);
    expect(find.textContaining('2 次调用 · Token 用量未知'), findsOneWidget);
    await t.tap(find.text('模型'));
    await t.pumpAndSettle();
    expect(find.text('模型甲'), findsOneWidget);
    expect(find.textContaining('接口费用未知'), findsOneWidget);
    expect(find.textContaining('外部模型费用为零'), findsOneWidget);
    await t.tap(find.text('任务'));
    await t.pumpAndSettle();
    expect(find.text('任务乙'), findsOneWidget);
  });
  testWidgets('同名模型和成员使用各自的稳定标识统计', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InferenceUsage([
            for (final id in ['aaaaaa12', 'bbbbbb34'])
              InferenceUsageEntry(
                member: '编辑',
                memberId: id,
                model: '同名',
                modelId: id,
                calls: 1,
                missingUsage: 1,
              ),
          ]),
        ),
      ),
    );
    expect(find.text('编辑'), findsNWidgets(2));
    expect(find.text('aaaaaa12'), findsOneWidget);
    await t.tap(find.text('模型'));
    await t.pumpAndSettle();
    expect(find.text('同名'), findsNWidgets(2));
  });
}
