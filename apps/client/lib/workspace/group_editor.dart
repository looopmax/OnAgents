import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';
import 'devices.dart';

Future<bool> editGroup(
  BuildContext context,
  WorkspaceController state, {
  ChatGroup? group,
  ChatAgent? initial,
}) async =>
    await panel<bool>(
      context,
      group == null ? '创建群组' : '群组设置',
      LayoutBuilder(
        builder: (context, limits) {
          final gutter = limits.maxWidth < 400 ? 16.0 : 24.0;
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter, vertical: 16),
            child: _GroupEditor(state, group, initial),
          );
        },
      ),
      width: 510,
      scrollBody: false,
    ) ??
    false;

class _GroupEditor extends StatefulWidget {
  const _GroupEditor(this.state, this.group, this.initial);
  final WorkspaceController state;
  final ChatGroup? group;
  final ChatAgent? initial;

  @override
  State<_GroupEditor> createState() => _GroupEditorState();
}

class _GroupEditorState extends State<_GroupEditor> {
  late final name = TextEditingController(text: widget.group?.name);
  late final id = widget.group?.id ?? widget.state.client.newId();
  late final people = <String>{
    ...?widget.group?.agentIds,
    if (widget.group == null && widget.initial != null) widget.initial!.id,
  };
  late final controllers = <String>{...?widget.group?.controllers};
  bool includesMember(AccountDevice d) =>
      d.agents.any((a) => people.contains('remote/${a.id}'));
  Iterable<AccountDevice> get invitedDevices =>
      widget.state.accountDevices.where((d) => !includesMember(d));
  late String? lead = widget.group?.lead ?? widget.initial?.id;
  String? error;
  bool busy = false;

  List<ChatAgent> get candidates {
    final result = [...widget.state.groupCandidates];
    final ids = result.map((agent) => agent.id).toSet();
    for (final id in widget.group?.agentIds ?? const <String>[]) {
      if (ids.contains(id)) continue;
      final saved = widget.state.findAgent(id);
      result.add(
        saved ??
            ChatAgent(
              id: id,
              member: Member(name: '设备已撤销的成员'),
              role: widget.state.memberDeviceLabel(id),
              style: 'auto',
            ),
      );
      ids.add(id);
    }
    return result;
  }

  Map<String, List<ChatAgent>> get candidatesByDevice {
    final result = <String, List<ChatAgent>>{};
    for (final agent in candidates) {
      result
          .putIfAbsent(widget.state.memberDeviceLabel(agent.id), () => [])
          .add(agent);
    }
    return result;
  }

  String _label(String id) {
    final agent = widget.state.findAgent(id);
    if (agent == null) return '成员已不可用';
    final status = widget.state.memberStatus(id, showHostBusy: false);
    return '${agent.member.name} · ${widget.state.memberDeviceLabel(id)} · $status';
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  bool get shared =>
      controllers.isNotEmpty ||
      widget.group?.homeDeviceId.isNotEmpty == true ||
      people.any((id) => id.startsWith('remote/'));

  bool get hasHiddenMember => widget.state.book.agents.any(
    (a) => people.contains(a.id) && a.hiddenFromAccount,
  );

  bool unavailable(ChatAgent agent) =>
      !people.contains(agent.id) &&
      ((shared && agent.hiddenFromAccount) ||
          (hasHiddenMember && agent.id.startsWith('remote/')));

  Future<void> _save() async {
    if (name.text.trim().isEmpty || people.isEmpty || lead == null) {
      setState(() => error = '请填写群名并选择至少一位成员。');
      return;
    }
    if (shared && !widget.state.directoryReady) {
      setState(() => error = '同账号设备目录尚未同步，请稍后再试。');
      return;
    }
    if (shared && hasHiddenMember) {
      setState(() => error = '请移除未向同账号设备开放的成员，或先在智能体设置中开启。');
      return;
    }
    if (people.length > 16) {
      setState(() => error = '群组最多可选 16 位成员。');
      return;
    }
    setState(() => busy = true);
    final ok = await widget.state.saveGroup(
      ChatGroup(
        id: id,
        revision: widget.group?.revision ?? 0,
        name: name.text.trim(),
        agentIds: people,
        controllers: controllers,
        lead: lead,
        homeDeviceId: widget.group?.homeDeviceId ?? widget.state.localDeviceId,
        archived: widget.group?.archived ?? false,
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        error = widget.state.error;
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: (MediaQuery.sizeOf(context).height * .75).clamp(160.0, 640.0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FormBlock(
                  '群组名称',
                  TextField(
                    controller: name,
                    maxLength: 32,
                    decoration: const InputDecoration(
                      hintText: '为这个群取个名字',
                      counterText: '',
                    ),
                  ),
                ),
                Semantics(
                  header: true,
                  child: Text(
                    '群组成员 · 最多 16 位',
                    style: type(16, weight: FontWeight.w600, color: forest),
                  ),
                ),
                const SizedBox(height: 8),
                if (hasHiddenMember)
                  Text(
                    '已选成员中有智能体未向同账号设备开放，仅可用于本机群组。',
                    style: type(
                      13,
                      color: shared ? danger : subtle,
                      height: 1.5,
                    ),
                  ),
                if (candidates.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      '当前没有可用成员。请先在本机创建智能体，或确认同账号设备已同步。',
                      style: type(13, color: subtle, height: 1.5),
                    ),
                  ),
                for (final device in candidatesByDevice.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 2),
                    child: Row(
                      children: [
                        Icon(Icons.devices_other, size: 15, color: forest),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            device.key,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type(13, weight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          widget.state.memberStatus(device.value.first.id),
                          style: type(12, color: subtle),
                        ),
                      ],
                    ),
                  ),
                  for (final agent in device.value)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      controlAffinity: ListTileControlAffinity.trailing,
                      value: people.contains(agent.id),
                      key: ValueKey('group-candidate-${agent.id}'),
                      secondary: Avatar(agent.member.avatar, size: 36),
                      title: Text(
                        agent.member.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: type(15),
                      ),
                      subtitle: agent.hiddenFromAccount
                          ? const Text('未向同账号设备开放')
                          : agent.role.isEmpty || agent.id.startsWith('remote/')
                          ? null
                          : Text(
                              agent.role,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                      onChanged:
                          busy ||
                              unavailable(agent) ||
                              (people.length >= 16 &&
                                  !people.contains(agent.id))
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                people.add(agent.id);
                                for (final d
                                    in widget.state.accountDevices.where(
                                      includesMember,
                                    )) {
                                  controllers.remove(d.id);
                                }
                                lead ??= agent.id;
                              } else {
                                people.remove(agent.id);
                                if (lead == agent.id) lead = people.firstOrNull;
                              }
                            }),
                    ),
                ],
                if (widget.state.book.supportsGroupControllers &&
                    (invitedDevices.isNotEmpty || controllers.isNotEmpty)) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(
                      '额外接入设备',
                      style: type(16, weight: FontWeight.w600, color: forest),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '群成员所在设备已自动加入。额外勾选的设备可以查看加入后的群消息、发言、发起目标和验收成果，不会增加智能体。',
                    style: type(12, color: subtle),
                  ),
                  for (final device in invitedDevices)
                    CheckboxListTile(
                      key: ValueKey('group-controller-${device.id}'),
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      secondary: Icon(Icons.devices_outlined, size: 20),
                      title: Text(widget.state.accountDeviceLabel(device)),
                      subtitle: Text(device.reachable() ? '在线' : '离线'),
                      value: controllers.contains(device.id),
                      onChanged:
                          busy ||
                              (!controllers.contains(device.id) &&
                                  (hasHiddenMember ||
                                      !device.reachable() ||
                                      controllers.length >= 8))
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                controllers.add(device.id);
                              } else {
                                controllers.remove(device.id);
                              }
                            }),
                    ),
                  for (final removed in controllers.where(
                    (id) => !widget.state.accountDevices.any((d) => d.id == id),
                  ))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: true,
                      title: const Text('已撤销的设备'),
                      subtitle: const Text('取消勾选以移除'),
                      onChanged: busy
                          ? null
                          : (_) => setState(() => controllers.remove(removed)),
                    ),
                ],
                if (people.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  FormBlock(
                    '群组负责人',
                    DropdownButtonFormField<String>(
                      key: ValueKey(lead),
                      initialValue: lead,
                      isExpanded: true,
                      items: [
                        for (final id in people)
                          DropdownMenuItem(
                            value: id,
                            child: Text(
                              _label(id),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: busy ? null : (v) => setState(() => lead = v),
                    ),
                  ),
                ],
                Text(
                  '同账号设备会收到加入后的群消息。成员回复时只能参考本群的近期消息。',
                  style: type(13, color: subtle, height: 1.65),
                ),
                if (error != null) Text(error!, style: type(13, color: danger)),
              ],
            ),
          ),
        ),
        const Divider(height: 16),
        OverflowBar(
          alignment: MainAxisAlignment.end,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 8,
          children: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: busy ? null : _save,
              child: Text(widget.group == null ? '创建' : '保存'),
            ),
          ],
        ),
      ],
    ),
  );
}
