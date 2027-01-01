import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'goal_source.dart';

Future<void> savePersonalTemplate(
  BuildContext context,
  PersonalTemplateStore store,
  ChatGoal goal,
) async {
  if (!goal.accepted || goal.editions.isEmpty) return;
  final saved = await panel<bool>(
    context,
    '保存为个人模板',
    _SaveTemplate(store, goal),
    width: 480,
  );
  if (context.mounted && saved == true) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已保存到本机，可在提交新目标时选择“个人模板”。')));
  }
}

class _SaveTemplate extends StatefulWidget {
  const _SaveTemplate(this.store, this.goal);
  final PersonalTemplateStore store;
  final ChatGoal goal;
  @override
  State<_SaveTemplate> createState() => _SaveTemplateState();
}

class _SaveTemplateState extends State<_SaveTemplate> {
  final name = TextEditingController();
  late final objective = TextEditingController(
    text: widget.goal.objective.substring(
      GoalSource.parse(widget.goal.objective)?.marker.length ?? 0,
    ),
  );
  bool busy = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    objective.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    final item = (
      name: name.text.trim(),
      objective: objective.text.trim(),
      consult: widget.goal.allowConsult,
    );
    if (item.name.isEmpty ||
        item.name.runes.length > 48 ||
        item.objective.isEmpty ||
        item.objective.runes.length > 600) {
      setState(() => error = '请填写模板名称和目标，名称最多 48 字，目标最多 600 字。');
      return;
    }
    setState(() => busy = true);
    try {
      final saved = await widget.store.add(item);
      if (!mounted) return;
      if (saved) {
        Navigator.pop(context, true);
        return;
      }
      error = '已有同名模板，请换一个名称。';
    } catch (_) {
      error = '无法在本机保存模板，请检查存储空间和权限。';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '仅保存到本机的当前账号。请先删去敏感内容。不会保存成果、成员、文件、记忆、预算或授权。',
        style: type(14, color: subtle),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: name,
        autofocus: true,
        enabled: !busy,
        maxLength: 48,
        decoration: const InputDecoration(labelText: '模板名称'),
      ),
      TextField(
        controller: objective,
        enabled: !busy,
        minLines: 3,
        maxLines: 6,
        maxLength: 600,
        decoration: const InputDecoration(labelText: '可复用的目标'),
      ),
      if (widget.goal.allowConsult) const Text('用于支持协作的群时，将勾选“允许成员向同伴求助”。'),
      if (error != null) Text(error!, style: type(13, color: danger)),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? '正在保存…' : '保存模板'),
      ),
    ],
  );
}

Future<PersonalTemplate?> choosePersonalTemplate(
  BuildContext context,
  PersonalTemplateStore store,
) => panel<PersonalTemplate>(context, '个人模板', _TemplateList(store), width: 480);

class _TemplateList extends StatefulWidget {
  const _TemplateList(this.store);
  final PersonalTemplateStore store;
  @override
  State<_TemplateList> createState() => _TemplateListState();
}

class _TemplateListState extends State<_TemplateList> {
  late Future<List<PersonalTemplate>> load = widget.store.load();
  String? error;
  bool busy = false;

  Future<void> remove(PersonalTemplate item) async {
    if (!await confirm(
          context,
          '删除模板？',
          '将从本机删除“${item.name}”。已提交的目标不受影响。',
          '确认删除',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      await widget.store.remove(item);
      if (!mounted) return;
      load = widget.store.load();
      error = null;
    } catch (_) {
      error = '删除未完成，请稍后重试。';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<PersonalTemplate>>(
    future: load,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Column(
          children: [
            const Text('无法读取本机模板，原有文件已保留。'),
            TextButton(
              onPressed: () => setState(() => load = widget.store.load()),
              child: const Text('重试'),
            ),
          ],
        );
      }
      final items = snapshot.data;
      if (items == null || snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (items.isEmpty) return const Text('本机还没有个人模板。验收后打开“查看成果”，即可保存为个人模板。');
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('选择后可继续编辑目标，确认开始后才会执行。', style: type(14, color: subtle)),
          if (error != null) Text(error!, style: type(13, color: danger)),
          for (final item in items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.name),
              subtitle: Text(
                item.objective,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: busy ? null : () => Navigator.pop(context, item),
              trailing: IconButton(
                tooltip: '删除模板',
                icon: const Icon(Icons.delete_outline),
                onPressed: busy ? null : () => remove(item),
              ),
            ),
        ],
      );
    },
  );
}
