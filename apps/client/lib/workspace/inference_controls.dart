import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

ChatModelLimits? limitsFor(ChatModelOptions options, ChatBackend backend) {
  final api =
      backend == ChatBackend.DEVICE_API ||
      (backend == ChatBackend.DEVICE_DEFAULT && options.apiDefault);
  final profile = api ? options.api : options.local;
  return profile.hasInitial() &&
          profile.initial.modelId.isNotEmpty &&
          profile.inputCeiling >= 512 &&
          profile.outputCeiling >= 16
      ? profile
      : null;
}

class AgentInferenceControls extends StatelessWidget {
  const AgentInferenceControls({
    super.key,
    required this.profile,
    required this.selection,
    required this.changed,
    required this.enabled,
  });
  final ChatModelLimits? profile;
  final AgentTuning? selection;
  final ValueChanged<AgentTuning?> changed;
  final bool enabled;

  Widget _slider(
    String id,
    String label,
    String units,
    int value,
    int min,
    int max,
    int steps,
    void Function(AgentTuning, int) change,
  ) {
    String show(int v) =>
        id == 'temperature' ? (v / 10).toStringAsFixed(1) : '$v$units';
    int snapped(double raw) => id == 'input' && selection!.api
        ? ((raw / 512).round() * 512).clamp(min, max)
        : raw.round().clamp(min, max);
    return Semantics(
      container: true,
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Wrap(
                spacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(label, style: type(13, weight: FontWeight.w600)),
                  Text(
                    id == 'temperature' ? '0–2' : '$min–$max',
                    style: type(11, color: subtle),
                  ),
                ],
              ),
              Text(
                show(value),
                style: type(13, color: accent, weight: FontWeight.w600),
              ),
            ],
          ),
          Slider(
            key: ValueKey('inference-$id'),
            value: value.clamp(min, max).toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: steps,
            label: show(value),
            semanticFormatterCallback: (v) => show(snapped(v)),
            onChanged: !enabled
                ? null
                : (v) {
                    final next = selection!.deepCopy();
                    change(next, snapped(v));
                    changed(next);
                  },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = profile;
    final p = selection;
    final active =
        p != null &&
        model != null &&
        p.modelId == model.initial.modelId &&
        p.api == model.initial.api;
    final unit = p?.api == true ? ' 字符' : ' token';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const ValueKey('custom-inference'),
          value: active,
          contentPadding: EdgeInsets.zero,
          title: Text('独立推理参数', style: type(13, weight: FontWeight.w600)),
          subtitle: Text(
            model == null
                ? '请先配置当前模型。'
                : active
                ? model.name
                : '沿用设备参数 · ${model.name}',
            style: type(12, color: subtle),
          ),
          onChanged: !enabled || model == null
              ? null
              : (v) => changed(v ? model.initial.deepCopy() : null),
        ),
        if (p != null && !active) ...[
          Text('已切换模型，原参数暂停使用。可重新开启或清除旧设置。', style: type(12, color: amber)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: enabled ? () => changed(null) : null,
              child: const Text('清除旧设置'),
            ),
          ),
        ],
        if (active) ...[
          const SizedBox(height: 10),
          _slider(
            'temperature',
            '温度',
            '',
            p.temperatureTenths,
            0,
            20,
            20,
            (q, v) => q.temperatureTenths = v,
          ),
          _slider(
            'output',
            '最大输出',
            ' token',
            p.maxOutput,
            16,
            model.outputCeiling,
            127,
            (q, v) => q.maxOutput = v,
          ),
          _slider(
            'input',
            '输入上下文',
            unit,
            p.maxInput,
            512,
            model.inputCeiling,
            p.api ? 46 : 22,
            (q, v) => q.maxInput = v,
          ),
          Text(
            p.api ? '发送前按字符检查完整输入。接口可能有更低上限。' : '按模型分词检查输入。温度为 0 时选择概率最高的词。',
            style: type(12, color: subtle, height: 1.5),
          ),
          const SizedBox(height: 6),
          Text(
            '适用于本账号的私聊和群协作。输入超限时停止本次请求。',
            style: type(12, color: subtle, height: 1.5),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: enabled
                  ? () => changed(model.initial.deepCopy())
                  : null,
              child: const Text('重置参数'),
            ),
          ),
        ],
      ],
    );
  }
}
