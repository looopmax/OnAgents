import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show chooseScopedToolDirectory, scopedDirectoryBookmark;
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';
import 'pane_layout.dart';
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

Widget _sectionTitle(String label) => Semantics(
  header: true,
  child: Text(
    label,
    style: type(16, color: forest, weight: FontWeight.w600),
  ),
);

class AgentIdentity extends StatelessWidget {
  const AgentIdentity({
    super.key,
    required this.avatar,
    required this.name,
    required this.location,
    this.edit,
  });

  final int avatar;
  final String name, location;
  final VoidCallback? edit;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(14),
    ),
    padding: const EdgeInsetsDirectional.fromSTEB(12, 16, 8, 16),
    child: Row(
      children: [
        Avatar(avatar, size: 48),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  name,
                  style: type(17, weight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      edit == null
                          ? LucideIcons.monitorSmartphone
                          : LucideIcons.laptop,
                      size: 16,
                      color: subtle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(location, style: type(13, color: subtle)),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (edit != null)
          IconButton(
            tooltip: '编辑名称和头像',
            icon: const Icon(LucideIcons.pencil, size: 16),
            onPressed: edit,
          ),
      ],
    ),
  );
}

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
      decoration: InputDecoration(hintText: hint, counterText: ''),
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
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Container(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: line)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              InspectorHeader(
                widget.source == null ? '添加智能体' : '智能体设置',
                widget.close,
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
                  children: [
                    AgentIdentity(
                      avatar: avatar,
                      name: name.text.trim().isEmpty
                          ? '新智能体'
                          : name.text.trim(),
                      location: '${state.device} · 本机',
                      edit: () => setState(() => editingName = !editingName),
                    ),
                    if (editingName) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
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
                                    child: Avatar(i, size: 34),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      _field('名称', name, hint: '输入智能体名称', limit: 24),
                    ] else
                      const SizedBox(height: 24),
                    _field('职责', role, hint: '简述智能体负责的工作'),
                    _field(
                      '行为指令',
                      instructions,
                      lines: 4,
                      limit: 700,
                      hint: '希望它如何与你协作？',
                    ),
                    const Divider(height: 24),
                    if (widget.source?.harnessId.isNotEmpty == true)
                      Text(
                        'Harness · ${widget.source!.harnessId} · ACP\n在「设备与 Harness」中更换服务。',
                        style: type(13, color: subtle),
                      )
                    else ...[
                      Row(
                        children: [
                          Expanded(child: _sectionTitle('使用模型')),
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
                      const SizedBox(height: 8),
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
                        const SizedBox(height: 16),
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
                    Divider(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '回复风格',
                            style: type(14, weight: FontWeight.w600),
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
                      const Divider(height: 32),
                      _sectionTitle('跨设备协作'),
                      SwitchListTile(
                        key: const ValueKey('account-visibility'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '同账号设备可见',
                          style: type(14, weight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          listed ? '其他设备可以发起私聊或邀请加入群组。' : '关闭跨设备私聊和群邀请，已有记录保留。',
                          style: type(13, color: subtle, height: 1.5),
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
                            style: type(14, weight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            listed
                                ? '仅允许修改名称和回复风格。行为指令和模型由本机管理。'
                                : '请先开启同账号设备可见。',
                            style: type(13, color: subtle, height: 1.5),
                          ),
                          value: listed && remoteEditing,
                          onChanged: listed && state.ready
                              ? (value) => setState(() => remoteEditing = value)
                              : null,
                        ),
                    ],
                    Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '资料访问',
                              style: type(14, weight: FontWeight.w600),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              widget.source?.harnessId.isNotEmpty == true
                                  ? '由外部程序管理'
                                  : state.supportsAgentTools &&
                                        (state.toolPolicy?.enabled ??
                                            state.book.supportsToolApproval)
                                  ? '按基础工具授权'
                                  : '聊天中不可读取文件',
                              style: type(13, color: subtle),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.source != null &&
                        widget.source!.harnessId.isEmpty &&
                        state.agent?.id == widget.source!.id &&
                        !state.isRemote &&
                        state.supportsAgentTools) ...[
                      const Divider(),
                      const SizedBox(height: 8),
                      AgentToolsCard(
                        key: ValueKey('agent-tools-card-${state.agent!.id}'),
                        state: state,
                      ),
                    ],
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
              Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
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

String agentToolModeLabel(AgentToolMode mode) => switch (mode) {
  AgentToolMode.ASK => '询问',
  AgentToolMode.AUTO => '自主授权',
  AgentToolMode.FULL => '完全授权',
  _ => '旧版授权',
};

AgentToolMode effectiveToolMode(AgentToolPolicy? policy) {
  if (policy == null) return AgentToolMode.AUTO;
  if (policy.mode != AgentToolMode.AGENT_TOOL_MODE_UNSPECIFIED) {
    return policy.mode;
  }
  return policy.enabled ? AgentToolMode.AUTO : AgentToolMode.ASK;
}

class AgentToolsCard extends StatefulWidget {
  const AgentToolsCard({
    super.key,
    required this.state,
    this.onSaved,
    this.chooseDirectory = chooseScopedToolDirectory,
    this.bookmark = scopedDirectoryBookmark,
  });

  final WorkspaceController state;
  final VoidCallback? onSaved;
  final Future<String?> Function() chooseDirectory;
  final Future<List<int>> Function(String path) bookmark;

  @override
  State<AgentToolsCard> createState() => _AgentToolsCardState();
}

class _AgentToolsCardState extends State<AgentToolsCard> {
  late final String _thread;
  late bool _enabled, _allowShell, _allowWrite;
  late AgentToolMode _mode;
  late String _target;
  final _root = TextEditingController();
  ({String path, List<int> bytes})? _directory;
  String? _directoryError;
  AgentToolPolicy? _seen;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _thread = widget.state.selected;
    _load(widget.state.toolPolicy);
  }

  void _load(AgentToolPolicy? policy) {
    _seen = policy;
    _directory = null;
    _directoryError = null;
    _enabled = policy?.enabled ?? widget.state.book.supportsToolApproval;
    _mode = effectiveToolMode(policy);
    // A saved full grant must not become an implicit exception in Auto.
    _allowShell = _mode == AgentToolMode.AUTO && policy?.allowShell == true;
    _allowWrite = _mode == AgentToolMode.AUTO && policy?.allowWrite == true;
    _target = policy?.targetDeviceId ?? '';
    _root.text = policy?.rootDir ?? '';
  }

  @override
  void didUpdateWidget(covariant AgentToolsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final policy = widget.state.toolPolicy;
    if (widget.state.selected == _thread && policy != _seen) _load(policy);
  }

  @override
  void dispose() {
    _root.dispose();
    super.dispose();
  }

  Future<void> _pickDirectory() async {
    final policy = _seen;
    bool current() =>
        mounted &&
        widget.state.selected == _thread &&
        widget.state.toolPolicy == policy &&
        _enabled &&
        _target.isEmpty;
    setState(() {
      _saving = true;
      _directoryError = null;
    });
    try {
      final path = await widget.chooseDirectory();
      if (!current() || path == null || path.isEmpty) return;
      if (path.trim() != path) {
        _directoryError = '目录路径首尾含空格，请选择其他目录。';
        return;
      }
      final bytes = await widget.bookmark(path);
      if (!current()) return;
      _root.text = path;
      _directory = (path: path, bytes: bytes);
    } catch (_) {
      if (current()) _directoryError = '无法获取目录权限，请重新选择。';
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    final state = widget.state;
    if (_saving ||
        !state.ready ||
        state.selected != _thread ||
        !state.book.supportsToolApproval ||
        state.toolPolicy != _seen) {
      return;
    }
    setState(() => _saving = true);
    final ok = await state.saveToolPolicy(
      enabled: _enabled,
      mode: _mode,
      allowShell:
          _enabled &&
          (_mode == AgentToolMode.FULL ||
              (_mode == AgentToolMode.AUTO && _allowShell)),
      allowWrite:
          _enabled &&
          (_mode == AgentToolMode.FULL ||
              (_mode == AgentToolMode.AUTO && _allowWrite)),
      rootDir: _root.text.trim(),
      targetDeviceId: _target,
      directoryBookmark:
          _enabled && _target.isEmpty && _directory?.path == _root.text
          ? _directory!.bytes
          : const [],
    );
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok && state.selected == _thread) _load(state.toolPolicy);
    });
    final message = ok
        ? '已保存基础工具设置'
        : (widget.state.error.isEmpty ? '保存失败，请检查连接后重试。' : widget.state.error);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    if (ok &&
        state.selected == _thread &&
        ModalRoute.isCurrentOf(context) == true) {
      widget.onSaved?.call();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.state,
    builder: (context, _) {
      final book = widget.state.book;
      if (_thread != widget.state.selected ||
          widget.state.toolPolicy != _seen) {
        return const Text('会话或工具权限已变化，请重新打开设置。');
      }
      if (!book.supportsToolApproval) {
        return Text(
          '当前 Host 使用旧版工具权限。请升级 Host 后设置授权模式。',
          style: type(13, color: subtle),
        );
      }
      final automatic = _mode == AgentToolMode.AUTO;
      final full = _mode == AgentToolMode.FULL;
      final devices = book.hasAccountDirectory()
          ? book.accountDirectory.devices
          : widget.state.accountDevices;
      final directoryLocal = book.hasAccountDirectory()
          ? book.accountDirectory.localDeviceId
          : '';
      final localId = directoryLocal.isNotEmpty
          ? directoryLocal
          : widget.state.localDeviceId;
      final options = <String, String>{'': '当前模型所在设备（默认）'};
      for (final device in devices) {
        if (device.id.isEmpty ||
            device.id == localId ||
            !device.online ||
            options.containsKey(device.id)) {
          continue;
        }
        options[device.id] = device.name.isEmpty ? device.id : device.name;
      }
      if (_target.isNotEmpty && !options.containsKey(_target)) {
        options[_target] = '所选设备（离线或未列出）';
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            key: const ValueKey('agent-tools-enabled'),
            contentPadding: EdgeInsets.zero,
            title: _sectionTitle('基础工具'),
            subtitle: _enabled ? null : const Text('已关闭，智能体无法调用文件和命令工具。'),
            value: _enabled,
            onChanged: _saving
                ? null
                : (value) => setState(() {
                    _enabled = value;
                    _directory = null;
                    _directoryError = null;
                  }),
          ),
          if (_enabled) ...[
            SegmentedButton<AgentToolMode>(
              key: const ValueKey('agent-tools-mode'),
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                textStyle: type(13, weight: FontWeight.w600),
              ),
              segments: [
                for (final mode in const [
                  AgentToolMode.ASK,
                  AgentToolMode.AUTO,
                  AgentToolMode.FULL,
                ])
                  ButtonSegment(
                    value: mode,
                    label: Text(agentToolModeLabel(mode)),
                  ),
              ],
              selected: {_mode},
              onSelectionChanged: _saving
                  ? null
                  : (values) => setState(() => _mode = values.single),
            ),
            const SizedBox(height: 8),
            Text(switch (_mode) {
              AgentToolMode.ASK => '每次读取、写入或执行命令前都会询问，等待你决定。',
              AgentToolMode.AUTO => '可直接列目录、读文件。以下操作只有预先授权才会直接执行，否则逐次询问。',
              _ => '可直接读取、写入文件和执行脚本，不再逐次询问。仍受执行设备和系统权限限制。',
            }, style: type(13, color: full ? danger : subtle, height: 1.5)),
            if (widget.state.generating || book.hasToolApproval())
              Text(
                '新级别用于后续调用，已显示的请求仍需单独决定。工作目录和设备变更从下一轮回复生效。',
                style: type(13, color: subtle),
              ),
            if (automatic) ...[
              SwitchListTile(
                key: const ValueKey('agent-tools-shell'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '自动执行 Shell / 脚本',
                  style: type(14, weight: FontWeight.w600),
                ),
                value: _allowShell,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _allowShell = value),
              ),
              SwitchListTile(
                key: const ValueKey('agent-tools-write'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '自动写入文件（File:Write）',
                  style: type(14, weight: FontWeight.w600),
                ),
                value: _allowWrite,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _allowWrite = value),
              ),
            ],
            if (full || (automatic && _allowShell))
              Text(
                'Shell 可在系统允许的范围内修改工作目录以外的文件。',
                style: type(13, color: danger),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('agent-tools-target'),
              initialValue: _target,
              isExpanded: true,
              style: type(13),
              decoration: const InputDecoration(labelText: '工具执行设备'),
              items: [
                for (final option in options.entries)
                  DropdownMenuItem<String>(
                    value: option.key,
                    child: Text(option.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() {
                      _target = value ?? '';
                      _directory = null;
                      _directoryError = null;
                    }),
            ),
            const SizedBox(height: 12),
            if (_target.isEmpty)
              TextField(
                key: const ValueKey('agent-tools-root'),
                controller: _root,
                enabled: !_saving,
                style: type(13),
                onChanged: (_) {
                  if (_directory != null || _directoryError != null) {
                    setState(() {
                      _directory = null;
                      _directoryError = null;
                    });
                  }
                },
                decoration: InputDecoration(
                  labelText: '工作目录（留空用私有目录）',
                  helperText:
                      '请填写绝对路径。macOS 上手填路径不会授予沙箱访问权限。Host 重启后需重新选择外部目录。',
                  helperMaxLines: 5,
                  errorText: _directoryError,
                  errorMaxLines: 3,
                  suffixIcon: TextButton(
                    onPressed: _saving ? null : _pickDirectory,
                    child: const Text('选择目录'),
                  ),
                ),
              )
            else
              Text('工作目录和可用权限由执行设备的授权设置决定。', style: type(13, color: subtle)),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              key: const ValueKey('save-agent-tools'),
              onPressed: _saving || !widget.state.ready ? null : _save,
              child: const Text('保存基础工具'),
            ),
          ),
        ],
      );
    },
  );
}
