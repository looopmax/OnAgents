import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

String limitsSummary(InferenceRunLimits limits) =>
    '${limits.urgent ? "高优先" : "普通"} · ${limits.calls} 次 · ${limits.seconds} 秒 · ${limits.hasExternalUsdCents() ? "外部费用上限 ${limits.externalUsdCents} 美分" : "允许未知价格"}';

Future<InferenceRunLimits?> editInferenceLimits(
  BuildContext context,
  InferenceRunLimits initial, {
  int used = 0,
  int maxSeconds = 1200,
}) => panel<InferenceRunLimits>(
  context,
  '执行预算与优先级',
  _Editor(initial, used, maxSeconds),
  width: 460,
);

class _Editor extends StatefulWidget {
  const _Editor(this.initial, this.used, this.maxSeconds);
  final InferenceRunLimits initial;
  final int used, maxSeconds;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final calls = TextEditingController(text: '${widget.initial.calls}');
  late final seconds = TextEditingController(text: '${widget.initial.seconds}');
  late final cents = TextEditingController(
    text: '${widget.initial.externalUsdCents}',
  );
  late bool capped = widget.initial.hasExternalUsdCents();
  late bool urgent = widget.initial.urgent;
  @override
  void dispose() {
    calls.dispose();
    seconds.dispose();
    cents.dispose();
    super.dispose();
  }

  Widget number(String label, TextEditingController field) => TextField(
    controller: field,
    decoration: InputDecoration(labelText: label),
    keyboardType: TextInputType.number,
    onChanged: (_) => setState(() {}),
  );
  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(calls.text),
        t = int.tryParse(seconds.text),
        c = int.tryParse(cents.text);
    final valid =
        n != null &&
        n > widget.used &&
        n <= 48 &&
        t != null &&
        t >= 1 &&
        t <= widget.maxSeconds &&
        (!capped || (c != null && c >= 0 && c <= 100000000));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        number('调用总上限（已用 ${widget.used} 次，最多 48 次）', calls),
        number('本轮执行时限（秒，最多 ${widget.maxSeconds}）', seconds),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('高优先级'),
          subtitle: const Text('连续两次高优先派发后，普通任务优先获得机会。'),
          value: urgent,
          onChanged: (v) => setState(() => urgent = v),
        ),
        DropdownButtonFormField<bool>(
          initialValue: capped,
          decoration: const InputDecoration(labelText: '外部模型费用'),
          items: const [
            DropdownMenuItem(value: true, child: Text('限制金额')),
            DropdownMenuItem(value: false, child: Text('允许未知价格')),
          ],
          onChanged: (v) => setState(() => capped = v == true),
        ),
        if (capped) number('金额上限（美元分）', cents),
        Text(
          capped
              ? '无法保证金额上限的接口或远端设备会暂停。通过这类执行端继续，需要明确改为「允许未知价格」。'
              : '接口可能收费，执行受次数和时间限制。账单金额以供应商为准。',
        ),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop(
                  context,
                  InferenceRunLimits(
                    calls: n,
                    seconds: t,
                    urgent: urgent,
                    externalUsdCents: capped ? c : null,
                  ),
                )
              : null,
          child: const Text('确认这份预算'),
        ),
      ],
    );
  }
}
