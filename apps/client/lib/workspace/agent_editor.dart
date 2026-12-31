import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';
import 'inference_controls.dart';

String backendLabel(ChatBackend backend) => switch (backend) {
  ChatBackend.DEVICE_API => '兼容接口',
  ChatBackend.DEVICE_GGUF => '本机 GGUF',
  _ => '跟随设备默认',
};

const replyStyles = [
  DropdownMenuItem(value: 'auto', child: Text('按对话需要')),
  DropdownMenuItem(value: 'concise', child: Text('简洁')),
  DropdownMenuItem(value: 'detailed', child: Text('详细')),
];

class AgentEditor extends StatefulWidget {
  const AgentEditor({
    super.key,
    required this.state,
    required this.source,
    required this.close,
    required this.models,
    required this.saved,
  });
  final WorkspaceController state;
  final ChatAgent? source;
  final VoidCallback close, models, saved;
  @override
  State<AgentEditor> createState() => AgentEditorState();
}

class AgentEditorState extends State<AgentEditor> {
  late final name = TextEditingController(text: widget.source?.member.name);
  late final role = TextEditingController(text: widget.source?.role);
  late final instructions = TextEditingController(
    text: widget.source?.member.instructions,
  );
  late int avatar =
      widget.source?.member.avatar ?? widget.state.book.agents.length % 5;
  late ChatBackend backend =
      widget.source?.backend ?? ChatBackend.DEVICE_DEFAULT;
  late String style = widget.source?.style ?? 'auto';
  late AgentTuning? tuning = widget.source?.hasTuning() == true
      ? widget.source!.tuning.deepCopy()
      : null;
  late bool listed = !(widget.source?.hiddenFromAccount ?? false);
  late bool remoteEditing = widget.source?.allowRemoteSettings ?? false;
  late bool editingName = widget.source == null;
  late final id = widget.source?.id ?? widget.state.client.newId();
  late final initial = _value();
  String? validation;

  ChatAgent _value() => ChatAgent(
    id: id,
    revision: widget.source?.revision ?? 0,
    harnessId: widget.source?.harnessId,
    member: Member(
      name: name.text.trim(),
      instructions: instructions.text.trim(),
      avatar: avatar,
    ),
    role: role.text.trim(),
    backend: backend,
    tuning: tuning,
    style: style,
    hiddenFromAccount: widget.state.book.supportsAccountVisibility
        ? !listed
        : null,
    allowRemoteSettings:
        widget.state.book.supportsRemoteSettings &&
            widget.state.book.supportsAccountVisibility
        ? listed && remoteEditing
        : null,
  );

  @override
  void initState() {
    super.initState();
    initial;
  }

  Future<bool> mayClose() async {
    if (widget.state.saving) return false;
    if (initial == _value()) return true;
    return confirm(context, '放弃未保存的修改？', '已保存的设置和聊天草稿不会改变。', '放弃修改');
  }

  Future<void> _save() async {
    if (!widget.state.ready) return;
    if (name.text.trim().isEmpty ||
        role.text.trim().isEmpty ||
        instructions.text.trim().isEmpty) {
      setState(() {
        validation = '请填写名称、职责和行为指令。';
        if (name.text.trim().isEmpty) editingName = true;
      });
      return;
    }
    final profile = limitsFor(widget.state.book.modelOptions, backend);
    if (widget.source?.harnessId.isNotEmpty != true &&
        tuning != null &&
        tuning!.modelId != profile?.initial.modelId) {
      setState(() => validation = '请重新开启独立推理参数或清除旧设置。');
      return;
    }
    final ok = await widget.state.saveAgent(_value());
    if (!mounted) return;
    if (ok) {
      widget.saved();
    } else {
      setState(() => validation = widget.state.error);
    }
  }

  @override
  void dispose() {
    name.dispose();
    role.dispose();
    instructions.dispose();
    super.dispose();
  }

  Widget _field(
    String title,
    TextEditingController input, {
    int lines = 1,
    int limit = 32,
    String? hint,
  }) => FormBlock(
    title,
    TextField(
      controller: input,
      maxLength: limit,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 9,
      style: type(14),
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        fillColor: Colors.white,
        filled: true,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final m = state.session.view?.model;
    final ready = state.modelReady(backend);
    final changed =
        widget.source != null &&
        state.book.agents.any(
          (a) => a.id == id && a.revision != widget.source!.revision,
        );
    final api =
        backend == ChatBackend.DEVICE_API ||
        (backend == ChatBackend.DEVICE_DEFAULT &&
            state.session.view?.apiDefault == true);
    final available = state.session.supportsInference;
    return Material(
      color: const Color(0xfffbfcfa),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(left: BorderSide(color: line)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Container(
                height: 76,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: line)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.source == null ? '添加智能体' : '智能体设置',
                        style: type(18, weight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭侧栏',
                      onPressed: widget.close,
                      icon: const Icon(LucideIcons.x),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
                  children: [
                    Row(
                      children: [
                        Avatar(avatar, size: 49),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.text.trim().isEmpty
                                    ? '新智能体'
                                    : name.text.trim(),
                                style: type(17, weight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(LucideIcons.laptop, size: 15),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      '${state.device} · 本机',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: type(13, color: subtle),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '编辑名称和头像',
                          icon: const Icon(LucideIcons.pencil, size: 16),
                          onPressed: () =>
                              setState(() => editingName = !editingName),
                        ),
                      ],
                    ),
                    if (editingName) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < 5; i++)
                              Semantics(
                                label: '头像 ${i + 1}',
                                selected: avatar == i,
                                button: true,
                                child: InkWell(
                                  onTap: () => setState(() => avatar = i),
                                  customBorder: const CircleBorder(),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: i == avatar
                                            ? accent
                                            : Colors.transparent,
                                        width: 2,
                                      ),
                                    ),
                                    child: Avatar(i, size: 33),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      _field('名称', name, hint: '输入智能体名称', limit: 24),
                    ] else
                      const SizedBox(height: 23),
                    _field('职责', role, hint: '例如，文案编辑'),
                    _field(
                      '行为指令',
                      instructions,
                      lines: 4,
                      limit: 700,
                      hint: '希望它如何与你协作？',
                    ),
                    if (widget.source?.harnessId.isNotEmpty == true)
                      Text(
                        'Harness · ${widget.source!.harnessId} · ACP\n在「设备与 Harness」中更换服务。',
                        style: type(13, color: subtle),
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '使用模型',
                              style: type(13, weight: FontWeight.w600),
                            ),
                          ),
                          TextButton(
                            onPressed: widget.models,
                            child: const Text('管理模型 ↗'),
                          ),
                        ],
                      ),
                      DropdownButtonFormField<ChatBackend>(
                        initialValue: backend,
                        isExpanded: true,
                        style: type(14),
                        items: [
                          for (final option in ChatBackend.values)
                            DropdownMenuItem(
                              value: option,
                              child: Text(backendLabel(option)),
                            ),
                        ],
                        onChanged: !available
                            ? null
                            : (value) => setState(() {
                                if (value == null || value == backend) return;
                                backend = value;
                                if (tuning?.modelId !=
                                    limitsFor(
                                      state.book.modelOptions,
                                      value,
                                    )?.initial.modelId) {
                                  tuning = null;
                                }
                                validation = null;
                              }),
                      ),
                      const SizedBox(height: 9),
                      Row(
                        children: [
                          const Icon(LucideIcons.cpu, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              !available
                                  ? '本机未接入推理'
                                  : !ready
                                  ? (api ? '请先配置模型接口' : '请先安装本地模型')
                                  : api
                                  ? '所选接口将收到消息和近期对话'
                                  : backend == ChatBackend.DEVICE_GGUF
                                  ? state.session.view!.localModel.name
                                  : m!.name,
                              style: type(12, color: subtle),
                            ),
                          ),
                        ],
                      ),
                      if (available && state.book.hasModelOptions()) ...[
                        const SizedBox(height: 14),
                        const Divider(),
                        AgentInferenceControls(
                          profile: limitsFor(state.book.modelOptions, backend),
                          selection: tuning,
                          enabled: state.ready && !changed,
                          changed: (value) => setState(() {
                            tuning = value;
                            validation = null;
                          }),
                        ),
                      ],
                    ],
                    const SizedBox(height: 20),
                    const Divider(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '回复风格',
                            style: type(13, weight: FontWeight.w600),
                          ),
                        ),
                        DropdownButton<String>(
                          value: style,
                          style: type(13, color: subtle),
                          underline: const SizedBox.shrink(),
                          items: replyStyles,
                          onChanged: (value) =>
                              setState(() => style = value ?? style),
                        ),
                      ],
                    ),
                    if (state.book.supportsAccountVisibility) ...[
                      const Divider(),
                      SwitchListTile(
                        key: const ValueKey('account-visibility'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '同账号设备可见',
                          style: type(13, weight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          listed
                              ? '其他设备可以发起私聊或邀请加入群组。'
                              : '关闭跨设备私聊和群邀请，已有记录保留。单独的配对授权不变。',
                          style: type(12, color: subtle, height: 1.5),
                        ),
                        value: listed,
                        onChanged: state.ready
                            ? (value) => setState(() {
                                listed = value;
                                if (!listed) remoteEditing = false;
                              })
                            : null,
                      ),
                      if (state.book.supportsRemoteSettings)
                        SwitchListTile(
                          key: const ValueKey('allow-remote-settings'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '同账号设备可编辑',
                            style: type(13, weight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            listed
                                ? '仅允许修改名称和回复风格。行为指令和模型由本机管理。'
                                : '请先开启同账号设备可见。',
                            style: type(12, color: subtle, height: 1.5),
                          ),
                          value: listed && remoteEditing,
                          onChanged: listed && state.ready
                              ? (value) => setState(() => remoteEditing = value)
                              : null,
                        ),
                    ],
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '资料访问',
                              style: type(13, weight: FontWeight.w600),
                            ),
                          ),
                          Text('聊天中不可读取文件', style: type(12, color: subtle)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (changed || validation != null)
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    changed ? '设置已更新，请关闭侧栏后重新打开。' : validation!,
                    style: type(13, color: danger),
                  ),
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('仅对当前智能体生效', style: type(12, color: subtle)),
                    ),
                    TextButton(
                      onPressed: state.saving ? null : widget.close,
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: state.ready && !changed ? _save : null,
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
