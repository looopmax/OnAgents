import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';

class ToolPermissionSettings extends StatefulWidget {
  const ToolPermissionSettings({super.key, required this.controller});

  final WorkspaceController controller;

  @override
  State<ToolPermissionSettings> createState() => _ToolPermissionSettingsState();
}

class _ToolPermissionSettingsState extends State<ToolPermissionSettings> {
  late bool _allowRemote =
      widget.controller.toolPermission?.allowRemote ?? false;
  late bool _allowShell = widget.controller.toolPermission?.allowShell ?? false;
  late bool _allowWrite = widget.controller.toolPermission?.allowWrite ?? false;
  late final TextEditingController _root = TextEditingController(
    text: widget.controller.toolPermission?.rootDir ?? '',
  );
  late DeviceToolPermission? _seen = widget.controller.toolPermission;
  bool _saving = false;

  @override
  void didUpdateWidget(covariant ToolPermissionSettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    final permission = widget.controller.toolPermission;
    if (permission == _seen) return;
    _seen = permission;
    _allowRemote = permission?.allowRemote ?? false;
    _allowShell = permission?.allowShell ?? false;
    _allowWrite = permission?.allowWrite ?? false;
    _root.text = permission?.rootDir ?? '';
  }

  @override
  void dispose() {
    _root.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final ok = await widget.controller.saveDeviceToolPermission(
      allowRemote: _allowRemote,
      allowShell: _allowShell,
      allowWrite: _allowWrite,
      rootDir: _root.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? '已保存本机基础工具权限'
              : (widget.controller.error.isEmpty
                    ? '保存失败，请检查连接后重试。'
                    : widget.controller.error),
        ),
      ),
    );
  }

  Widget _switchRow({
    required Key key,
    required String title,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: type(
              13,
              color: onChanged == null ? subtle : null,
              weight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Switch(key: key, value: value, onChanged: onChanged),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => Material(
      color: Theme.of(context).colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('本机基础工具权限（同账号调用）', style: type(14, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              '默认关闭。开启后，同一 OnAgents 账号下的 agent 可请求在本机执行 File:Read / File:ReadDir，并按下方开关执行命令或写入文件。目标目录以本机设置为准。',
              style: type(12, color: subtle, height: 1.6),
            ),
            const SizedBox(height: 10),
            _switchRow(
              key: const ValueKey('device-tool-allow-remote'),
              title: '允许本机执行远程 agent 工具请求',
              value: _allowRemote,
              onChanged: (value) => setState(() => _allowRemote = value),
            ),
            _switchRow(
              key: const ValueKey('device-tool-allow-shell'),
              title: '允许 Shell / 脚本（bash/powershell/sh/javascript）',
              value: _allowShell,
              onChanged: _allowRemote
                  ? (value) => setState(() => _allowShell = value)
                  : null,
            ),
            _switchRow(
              key: const ValueKey('device-tool-allow-write'),
              title: '允许 File:Write 写入文件',
              value: _allowWrite,
              onChanged: _allowRemote
                  ? (value) => setState(() => _allowWrite = value)
                  : null,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('device-tool-root'),
              controller: _root,
              style: type(13),
              decoration: const InputDecoration(
                labelText: '允许访问的根目录（留空用设备私有目录）',
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const ValueKey('save-device-tool-permission'),
                onPressed: _saving ? null : _save,
                child: const Text('保存本机权限'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
