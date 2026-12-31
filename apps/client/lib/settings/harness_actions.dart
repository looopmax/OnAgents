part of 'harness_manager.dart';

extension _HarnessActions on _ManagerState {
  Future<void> changePermission() async {
    if (sharedUntil != null) {
      await access(HarnessAction.HARNESS_REVOKE);
      return;
    }
    if (await confirm(
          context,
          '允许 $label 管理本机？',
          '请核对设备指纹$suffix。5 分钟内，对方可以管理已挂接的服务，创建智能体，以及修改允许远程编辑的智能体。对方无法安装程序或读取私聊。',
          '允许管理 5 分钟',
        ) &&
        mounted &&
        connected) {
      await access(HarnessAction.HARNESS_GRANT);
    }
  }

  Future<void> changeService(HarnessAction action, String id) async {
    final name = _names[id] ?? id;
    final prompt = switch (action) {
      HarnessAction.HARNESS_MOUNT => (
        '挂接 $name？',
        '将在本机隔离目录启动程序并检测 ACP。不会导入当前工作区或登录凭据。握手成功后仍需服务支持推理。',
        '检测并挂接',
      ),
      HarnessAction.HARNESS_PAUSE => (
        '停用 $name？',
        '将关闭已有连接。已绑定的智能体将暂停回复，聊天和草稿都会保留。',
        '停用',
      ),
      HarnessAction.HARNESS_REMOVE => (
        '移除 $name？',
        '仅移除这台设备上的挂接，保留程序和聊天记录。',
        '移除挂接',
      ),
      _ => null,
    };
    final snapshot = data;
    if (prompt != null &&
        !await confirm(context, prompt.$1, prompt.$2, prompt.$3)) {
      return;
    }
    if (mounted && data == snapshot) await run(action, harnessId: id);
  }

  Future<void> assign(ManagedAgent agent, String id) async {
    final snapshot = data;
    final ok = await confirm(
      context,
      '将 ${agent.name} 移至 ${_names[id] ?? id}？',
      id == _builtin
          ? '将恢复此智能体的设备模型设置。聊天和草稿保留在原设备。'
          : '今后的消息、指令和参与的群聊上下文会发给该服务。单独授权的记忆仅本次使用。不会自动转交以往私聊。',
      '确认改绑',
    );
    if (ok && mounted && data == snapshot) {
      await run(HarnessAction.HARNESS_ASSIGN, harnessId: id, agentId: agent.id);
    }
  }

  Future<void> editName(HarnessEntry? service, [ManagedAgent? agent]) async {
    final snapshot = data;
    final name = await panel<String>(
      context,
      agent == null ? '新建智能体' : '重命名',
      _NameField(
        initial: agent?.name ?? '',
        service: service?.id,
        remote: !local,
      ),
    );
    if (name == null || name == agent?.name || !mounted || data != snapshot) {
      return;
    }
    await run(
      agent == null
          ? HarnessAction.HARNESS_CREATE_AGENT
          : HarnessAction.HARNESS_RENAME_AGENT,
      harnessId: service?.id ?? '',
      agentId: agent?.id ?? '',
      name: name,
    );
  }
}

class _NameField extends StatefulWidget {
  const _NameField({
    required this.initial,
    required this.service,
    required this.remote,
  });
  final String initial;
  final String? service;
  final bool remote;
  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late String value = widget.initial;
  bool get valid => DeviceNaming.validName(value) && value != widget.initial;
  void save() {
    if (valid) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.service != null) ...[
        Text(
          [
            _names[widget.service] ?? widget.service!,
            if (widget.service != _builtin) '该服务将收到新消息和指令',
            if (widget.remote) '允许远程编辑',
          ].join(' · '),
          style: type(13, color: subtle),
        ),
        const SizedBox(height: 12),
      ],
      TextFormField(
        key: const ValueKey('managed-agent-name'),
        initialValue: widget.initial,
        autofocus: true,
        maxLength: 32,
        decoration: InputDecoration(
          labelText: '智能体名称',
          errorText: value.isNotEmpty && !DeviceNaming.validName(value)
              ? '名称包含无效字符或过长'
              : null,
        ),
        onChanged: (text) => setState(() => value = text.trim()),
        onFieldSubmitted: (_) => save(),
      ),
      FilledButton(
        key: const ValueKey('save-managed-agent'),
        onPressed: valid ? save : null,
        child: Text(widget.service != null ? '创建' : '保存'),
      ),
    ],
  );
}
