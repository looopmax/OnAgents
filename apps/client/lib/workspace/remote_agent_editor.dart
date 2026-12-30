import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'agent_editor.dart' show replyStyles;
import 'controller.dart';

/// Settings have their own request and revision. Never substitute a remote
/// profile for a local ChatAgent or commit the conversation's draft.
class RemoteAgentEditor extends StatefulWidget {
  const RemoteAgentEditor({
    super.key,
    required this.state,
    required this.close,
  });
  final WorkspaceController state;
  final VoidCallback close;

  @override
  State<RemoteAgentEditor> createState() => RemoteAgentEditorState();
}

class RemoteAgentEditorState extends State<RemoteAgentEditor> {
  final _name = TextEditingController();
  late final String _thread;
  late final String _owner;
  AgentSettings? _original;
  AgentSettingsState? _status;
  String _style = 'auto';
  String? _error;
  Timer? _poll, _expiry;
  bool _waiting = false;
  bool _writing = false;
  String? _request;

  bool get _dirty =>
      _original != null &&
      (_name.text.trim() != _original!.name || _style != _original!.style);
  bool get _available =>
      widget.state.book.supportsRemoteSettings &&
      widget.state.selected == _thread &&
      widget.state.remoteOnline &&
      widget.state.remoteDevice?.id == _owner;
  bool get _editable =>
      _available &&
      !_waiting &&
      _status == AgentSettingsState.SETTINGS_EDITABLE &&
      _original != null;

  @override
  void initState() {
    super.initState();
    // Bind the editor to its original route, including if it opens offline.
    _thread = widget.state.selected;
    _owner = widget.state.remoteAgent?.deviceId ?? '';
    if (_available) unawaited(_exchange());
  }

  @override
  void didUpdateWidget(RemoteAgentEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_available && _status == AgentSettingsState.SETTINGS_EDITABLE) {
      _status = null;
      _expiry?.cancel();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _expiry?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<bool> mayClose() async {
    if (_waiting && _writing) {
      return confirm(context, '关闭设置？', '修改已发出，关闭侧栏不会撤回。稍后可重新读取结果。', '关闭');
    }
    if (!_dirty) return true;
    return confirm(context, '放弃未保存的修改？', '所属设备上的设置和聊天草稿不会改变。', '放弃修改');
  }

  Future<void> _reload() async {
    if (_waiting || !_available) return;
    if (_dirty &&
        !await confirm(context, '重新读取设置？', '读取成功后将用所属设备的设置替换当前修改。', '重新读取')) {
      return;
    }
    if (mounted && !_waiting && _available) await _exchange();
  }

  void _save() {
    if (!_editable || !_dirty || _name.text.trim().isEmpty) return;
    unawaited(
      _exchange(
        AgentSettings(
          revision: _original!.revision,
          name: _name.text.trim(),
          style: _style,
        ),
      ),
    );
  }

  Future<void> _exchange([AgentSettings? value]) async {
    final client = widget.state.client;
    final writing = value != null;
    final id = client.newId();
    _expiry?.cancel();
    setState(() {
      _request = id;
      _waiting = true;
      _writing = writing;
      _error = null;
      _status = null;
    });
    _expiry = Timer(const Duration(seconds: 45), () {
      _finish(error: '所属设备未及时确认，请检查连接和版本后重新读取。');
    });
    try {
      if (!writing) {
        // Reopening while a request is in flight resumes observation only.
        final current = (await client.read(_thread)).remoteSettings;
        if (!mounted || _request != id) return;
        if (current.requestId.isNotEmpty &&
            current.state == AgentSettingsState.SETTINGS_PENDING) {
          _request = current.requestId;
          _observe(current);
          return;
        }
      }
      if (!_available) {
        _finish(error: '连接已中断，请重新读取。');
        return;
      }
      final reply = await client.request(
        ConversationCommand(
          thread: _thread,
          action: writing
              ? ConversationAction.UPDATE_AGENT_SETTINGS
              : ConversationAction.FETCH_AGENT_SETTINGS,
          settings: value,
        ),
        id: id,
      );
      if (mounted && _request == id) _observe(reply.remoteSettings);
    } catch (e) {
      if (mounted && _request == id) _fail(e);
    }
  }

  void _fail(Object e) =>
      _finish(error: e is ChatFailure ? e.message : '暂时无法确认设置，请检查连接后重新读取。');

  void _observe(AgentSettingsResult result) {
    if (!_waiting) return;
    if (result.requestId != _request || result.requestId.isEmpty) {
      _finish(error: '设置请求已失效，请重新读取。');
    } else if ((result.state == AgentSettingsState.SETTINGS_EDITABLE ||
            result.state == AgentSettingsState.SETTINGS_SAVED) &&
        (result.value.revision == 0 ||
            result.value.name.isEmpty ||
            !replyStyles.any((option) => option.value == result.value.style))) {
      _finish(error: '所属设备返回的设置不完整，请重新读取。');
    } else if (result.state == AgentSettingsState.SETTINGS_PENDING) {
      final id = _request;
      _poll = Timer(const Duration(milliseconds: 550), () async {
        if (!_available) {
          _finish(error: '连接已中断，请重新读取。');
          return;
        }
        try {
          final reply = await widget.state.client.read(_thread);
          if (mounted && _request == id) _observe(reply.remoteSettings);
        } catch (e) {
          if (mounted && _request == id) _fail(e);
        }
      });
    } else {
      _finish(result: result);
    }
  }

  void _finish({AgentSettingsResult? result, String? error}) {
    _expiry?.cancel();
    _poll?.cancel();
    setState(() {
      _waiting = false;
      _request = null;
      _error = error;
      _status = result?.state;
      if (_status == AgentSettingsState.SETTINGS_READ_ONLY) {
        _original = null;
        _name.clear();
      }
      if (_status == AgentSettingsState.SETTINGS_EDITABLE ||
          _status == AgentSettingsState.SETTINGS_SAVED) {
        _original = result!.value;
        _name.text = result.value.name;
        _style = result.value.style;
      }
    });
    if (_status == AgentSettingsState.SETTINGS_SAVED) {
      unawaited(widget.state.refreshDirectory());
    } else if (_status == AgentSettingsState.SETTINGS_EDITABLE) {
      // The owner checks the grant before writing, including after sleep.
      _expiry = Timer(const Duration(minutes: 5), () {
        _finish(error: '编辑授权已过期，请重新读取设置。');
      });
    }
  }

  String _message(String host) {
    final state = widget.state;
    if (state.remoteUnavailable) return '此智能体已不在同账号目录中，仅保留已有对话。';
    if (!state.book.supportsRemoteSettings) return '当前设备版本仅支持查看公开资料。';
    if (!_available) return '所属设备未连接，仅可查看公开资料。连接恢复后请重新读取。';
    if (_error != null) return _error!;
    if (_waiting) return _writing ? '正在等待 $host 确认修改…' : '正在向 $host 读取设置…';
    return switch (_status) {
      AgentSettingsState.SETTINGS_EDITABLE => '可修改名称和回复风格。行为指令和模型由所属设备管理。',
      AgentSettingsState.SETTINGS_READ_ONLY =>
        '仅可查看公开资料。请在 $host 的智能体设置中开启「同账号设备可编辑」。',
      AgentSettingsState.SETTINGS_CONFLICT => '设置已更改或授权已过期。你的修改尚未保存，请重新读取。',
      AgentSettingsState.SETTINGS_EXPIRED => '未收到所属设备的确认，请重新读取后核对。',
      AgentSettingsState.SETTINGS_SAVED => '已在 $host 上保存。设备列表将自动更新。',
      _ => '连接已恢复，请重新读取设置。',
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final profile = state.remoteAgent;
    final host = state.memberDeviceLabel(_thread);
    final saved = _status == AgentSettingsState.SETTINGS_SAVED;
    final problem =
        _error != null ||
        _status == AgentSettingsState.SETTINGS_CONFLICT ||
        _status == AgentSettingsState.SETTINGS_EXPIRED;
    final showFields = _original != null && (_available || _dirty);
    return Material(
      color: const Color(0xfffbfcfa),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(left: BorderSide(color: line)),
        ),
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 76,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '智能体设置',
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
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
                  children: [
                    Row(
                      children: [
                        Avatar(profile?.avatar ?? 0, size: 49),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                showFields
                                    ? _original!.name
                                    : profile?.name ?? '智能体',
                                style: type(17, weight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Icon(
                                    LucideIcons.monitorSmartphone,
                                    size: 15,
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      '$host · ${state.memberStatus(_thread)}',
                                      style: type(13, color: subtle),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    if (showFields) ...[
                      Text('名称', style: type(13, weight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      TextField(
                        key: const ValueKey('remote-agent-name'),
                        controller: _name,
                        readOnly: !_editable,
                        onChanged: (_) => setState(() {}),
                        maxLength: 24,
                        style: type(14),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: Colors.white,
                          counterText: '',
                          hintText: '输入智能体名称',
                          errorText: _name.text.trim().isEmpty ? '请输入名称' : null,
                        ),
                      ),
                      const SizedBox(height: 15),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '回复风格',
                              style: type(13, weight: FontWeight.w600),
                            ),
                          ),
                          DropdownButton<String>(
                            key: const ValueKey('remote-agent-style'),
                            value: _style,
                            style: type(13, color: subtle),
                            underline: const SizedBox.shrink(),
                            items: replyStyles,
                            onChanged: !_editable
                                ? null
                                : (v) => setState(() => _style = v ?? _style),
                          ),
                        ],
                      ),
                      const Divider(),
                      const SizedBox(height: 14),
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_waiting)
                          const Padding(
                            padding: EdgeInsets.only(top: 3),
                            child: SizedBox.square(
                              dimension: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              saved
                                  ? LucideIcons.checkCircle2
                                  : problem
                                  ? LucideIcons.alertCircle
                                  : LucideIcons.shield,
                              size: 16,
                              color: saved
                                  ? accent
                                  : problem
                                  ? amber
                                  : subtle,
                            ),
                          ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _message(host),
                            style: type(
                              13,
                              color: problem ? amber : subtle,
                              height: 1.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    TextButton.icon(
                      onPressed: !_waiting && _available ? _reload : null,
                      icon: const Icon(LucideIcons.refreshCw, size: 15),
                      label: const Text('重新读取'),
                    ),
                    const Spacer(),
                    if (_original != null && !saved)
                      FilledButton(
                        onPressed:
                            _editable && _dirty && _name.text.trim().isNotEmpty
                            ? _save
                            : null,
                        child: const Text('保存修改'),
                      )
                    else
                      FilledButton(
                        onPressed: widget.close,
                        child: const Text('完成'),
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
