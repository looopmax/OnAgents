import 'package:flutter/material.dart' hide Action;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:onagents_demo/onagents_demo.dart';

import 'design.dart';
import 'session.dart';

Future<T?> panel<T>(
  BuildContext context,
  String title,
  Widget content, {
  double width = 460,
  bool scrollBody = true,
}) {
  return showDialog<T>(
    context: context,
    builder: (context) {
      final short = MediaQuery.sizeOf(context).height < 520;
      return Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: short ? 8 : 24,
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: short
                    ? const EdgeInsets.fromLTRB(22, 2, 12, 2)
                    : const EdgeInsets.fromLTRB(22, 15, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: type(20, weight: FontWeight.bold),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(LucideIcons.x),
                    ),
                  ],
                ),
              ),
              const Divider(),
              Flexible(
                child: scrollBody
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(22),
                        child: content,
                      )
                    : content,
              ),
            ],
          ),
        ),
      );
    },
  );
}

class FormBlock extends StatelessWidget {
  const FormBlock(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: type(13, color: body, weight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String hint,
  String label,
) async =>
    await panel<bool>(
      context,
      title,
      Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(hint, style: type(14, color: body, height: 1.7)),
            const SizedBox(height: 22),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: danger),
              onPressed: () => Navigator.pop(context, true),
              child: Text(label),
            ),
          ],
        ),
      ),
      width: 385,
    ) ??
    false;

Future<void> startTask(BuildContext context, Session session, Room room) async {
  if (room.active) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('请先完成或取消当前任务。')));
    return;
  }
  var goal = defaultGoal;
  final ws = session.workspace!;
  await panel(
    context,
    '发起任务',
    StatefulBuilder(
      builder: (ctx, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormBlock(
            '任务目标',
            TextFormField(
              initialValue: goal,
              minLines: 3,
              maxLines: 6,
              maxLength: 500,
              onChanged: (s) => update(() => goal = s),
              decoration: const InputDecoration(hintText: '写下你希望成员完成的工作'),
            ),
          ),
          FormBlock(
            '参与成员',
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (final id in room.spec.members)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Avatar(ws.member(id).style, size: 26),
                      const SizedBox(width: 6),
                      Text(
                        ws.member(id).name +
                            (id == room.spec.lead ? ' · 负责人' : ''),
                        style: type(13, color: body),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          FormBlock(
            '资料与交付',
            Text(
              '项目周记 · 3 份示例记录，授权后只读。\n交付带出处的项目周报草稿，由你验收。',
              style: type(14, color: body, height: 1.7),
            ),
          ),
          Text('模拟模式仅演示周报流程，不调用真实模型。', style: type(12, color: subtle)),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: goal.trim().isEmpty
                ? null
                : () {
                    if (session.submit(Action.START, room: room, text: goal)) {
                      Navigator.pop(ctx);
                    }
                  },
            child: const Text('开始任务'),
          ),
        ],
      ),
    ),
  );
}

Future<void> agentEditor(
  BuildContext context,
  Session session, [
  Agent? agent,
]) async {
  final data = agent?.deepCopy() ?? Agent(style: 3);
  await panel(
    context,
    agent == null ? '新建智能体' : '编辑智能体',
    StatefulBuilder(
      builder: (ctx, update) {
        final duplicate = session.workspace!.agents.any(
          (a) => a.name == data.name.trim() && a.id != data.id,
        );
        final valid =
            data.name.trim().isNotEmpty &&
            data.role.trim().isNotEmpty &&
            !duplicate;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormBlock(
              '选择头像',
              Wrap(
                spacing: 9,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < 6; i++)
                    Semantics(
                      label: '头像 ${i + 1}',
                      button: true,
                      selected: data.style == i,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(32),
                        onTap: () => update(() => data.style = i),
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: data.style == i
                                  ? accent
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Avatar(i, size: 40),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            FormBlock(
              '名称',
              TextFormField(
                initialValue: data.name,
                maxLength: 12,
                onChanged: (s) => update(() => data.name = s),
                decoration: InputDecoration(
                  hintText: '例如：小满',
                  errorText: duplicate ? '名称已存在' : null,
                  counterText: '',
                ),
              ),
            ),
            FormBlock(
              '职责',
              TextFormField(
                initialValue: data.role,
                maxLength: 16,
                onChanged: (s) => update(() => data.role = s),
                decoration: const InputDecoration(
                  hintText: '例如：产品研究员',
                  counterText: '',
                ),
              ),
            ),
            FormBlock(
              '工作说明',
              TextFormField(
                initialValue: data.instructions,
                minLines: 2,
                maxLines: 5,
                maxLength: 300,
                onChanged: (s) => data.instructions = s,
                decoration: const InputDecoration(hintText: '希望这位成员怎样工作？'),
              ),
            ),
            Text('模拟模式会保存配置，本轮会话使用固定示例回复。', style: type(12, color: subtle)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: !valid
                  ? null
                  : () {
                      if (session.submit(Action.SAVE_AGENT, agent: data)) {
                        Navigator.pop(ctx);
                      }
                    },
              child: Text(agent == null ? '创建并打开对话' : '保存修改'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> roomEditor(
  BuildContext context,
  Session session, [
  Room? room,
]) async {
  final spec = room?.spec.deepCopy() ?? RoomSpec();
  final ws = session.workspace!;
  final locked = room?.active == true;
  await panel(
    context,
    room == null ? '新建群聊' : '群聊成员',
    StatefulBuilder(
      builder: (ctx, update) {
        final valid =
            spec.members.length >= 2 &&
            spec.name.trim().isNotEmpty &&
            spec.members.contains(spec.lead);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FormBlock(
              '群名称',
              TextFormField(
                initialValue: spec.name,
                maxLength: 24,
                readOnly: locked,
                onChanged: (s) => update(() => spec.name = s),
                decoration: const InputDecoration(
                  hintText: '例如：产品设计组',
                  counterText: '',
                ),
              ),
            ),
            Text(
              locked ? '当前任务结束后可调整成员。' : '选择至少两位成员，点击星标指定负责人。',
              style: type(13, color: subtle),
            ),
            const SizedBox(height: 10),
            for (final a in ws.agents)
              if (!locked || spec.members.contains(a.id))
                Row(
                  children: [
                    Checkbox(
                      value: spec.members.contains(a.id),
                      onChanged: locked
                          ? null
                          : (checked) => update(() {
                              if (checked == true) {
                                spec.members.add(a.id);
                              } else {
                                spec.members.remove(a.id);
                              }
                              if (!spec.members.contains(spec.lead)) {
                                spec.lead = spec.members.firstOrNull ?? '';
                              }
                            }),
                    ),
                    Avatar(a.style, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.name,
                            style: type(14, weight: FontWeight.w600),
                          ),
                          Text(a.role, style: type(12, color: subtle)),
                        ],
                      ),
                    ),
                    if (spec.members.contains(a.id))
                      IconButton(
                        tooltip: spec.lead == a.id ? '当前负责人' : '指定负责人',
                        onPressed: locked
                            ? null
                            : () => update(() => spec.lead = a.id),
                        icon: Icon(
                          spec.lead == a.id
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          color: spec.lead == a.id
                              ? const Color(0xffdc902a)
                              : muted,
                        ),
                      ),
                  ],
                ),
            if (!locked) ...[
              const SizedBox(height: 14),
              FilledButton(
                onPressed: !valid
                    ? null
                    : () {
                        if (session.submit(Action.SAVE_ROOM, spec: spec)) {
                          Navigator.pop(ctx);
                        }
                      },
                child: Text(room == null ? '创建群聊' : '保存群聊'),
              ),
            ],
          ],
        );
      },
    ),
  );
}

Future<void> preferences(BuildContext context) => panel(
  context,
  '设置',
  Consumer(
    builder: (ctx, ref, _) {
      final session = ref.watch(sessionProvider);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Brand(size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'OnAgents',
                  style: type(19, weight: FontWeight.bold),
                ),
              ),
              const Label('M0 模拟'),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            session.network
                ? '已配置模拟 WSS。此空间由所有连接客户端共享，仅用于合成数据。'
                : '当前为单机模拟。使用内置样例，不读取真实文件，不调用模型。重启会恢复初始数据。',
            style: type(14, color: body, height: 1.7),
          ),
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 16),
          Row(
            children: [
              Dot(session.online ? teal : amber, size: 8),
              const SizedBox(width: 10),
              Expanded(
                child: Text(switch (session.status) {
                  Connection.online => '已连接模拟服务',
                  Connection.offline => '已离线',
                  Connection.syncing => '同步中…',
                }, style: type(14, weight: FontWeight.w600)),
              ),
              OutlinedButton(
                onPressed: session.status == Connection.syncing
                    ? null
                    : () {
                        if (session.online) {
                          session.disconnect();
                        } else {
                          session.connect();
                        }
                        Navigator.pop(ctx);
                      },
                child: Text(session.online ? '模拟断线' : '重新连接'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '断线后可查看已有记录和编辑草稿，审批、验收等操作需重新连接后确认。',
            style: type(13, color: subtle),
          ),
          const SizedBox(height: 20),
          if (!session.network)
            OutlinedButton.icon(
              onPressed: !session.ready
                  ? null
                  : () async {
                      if (await confirm(
                            ctx,
                            '重置示例空间？',
                            '本次体验中创建的智能体、群聊、草稿和任务将被清除。',
                            '确认重置',
                          ) &&
                          ctx.mounted) {
                        session.submit(Action.RESET);
                        Navigator.pop(ctx);
                      }
                    },
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('重置示例空间'),
            ),
        ],
      );
    },
  ),
);
