import 'package:flutter/material.dart' hide Step;
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// Shows only the recorded turns for one draft, or the current task run.
class TeamTimeline extends StatelessWidget {
  const TeamTimeline({super.key, required this.task, this.draft});

  final Task task;
  final Draft? draft;

  List<Turn> get _turns => draft?.turns ?? task.turns;

  String _roleName(Step step) {
    if (!task.hasTeam()) {
      return switch (step) {
        Step.COLLECT || Step.ANSWER => '资料员',
        Step.QUESTION => '审校',
        Step.WRITE => task.hasMember() ? task.member.name : '编辑',
        _ => '小组成员',
      };
    }
    return switch (step) {
      Step.COLLECT || Step.ANSWER =>
        task.team.researcher.name.isEmpty ? '资料员' : task.team.researcher.name,
      Step.QUESTION =>
        task.team.reviewer.name.isEmpty ? '审校' : task.team.reviewer.name,
      Step.WRITE =>
        task.team.editor.name.isEmpty
            ? (task.hasMember() ? task.member.name : '编辑')
            : task.team.editor.name,
      _ => '小组成员',
    };
  }

  String _stepLabel(Step step) => switch (step) {
    Step.COLLECT => '资料摘录',
    Step.QUESTION => '复核提问',
    Step.ANSWER => '资料答复',
    Step.WRITE => '撰写',
    _ => '交流',
  };

  String _basename(String path) {
    final parts = path.replaceAll('\\', '/').split('/');
    return parts.isEmpty || parts.last.isEmpty ? path : parts.last;
  }

  Widget _citation(Citation citation) {
    final index = citation.file - 1;
    final path = index >= 0 && index < task.sources.length
        ? _basename(task.sources[index].path)
        : '来源 ${citation.file}';
    final source = Text(
      '$path · 第 ${citation.line} 行',
      style: type(12, color: subtle, weight: FontWeight.w500),
    );
    final quote = Text(
      citation.quote,
      style: type(14, color: body, height: 1.52),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth >= 440 &&
                MediaQuery.textScalerOf(context).scale(14) <= 18
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 150, child: source),
                  const SizedBox(width: 12),
                  Expanded(child: quote),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [source, const SizedBox(height: 2), quote],
              ),
      ),
    );
  }

  Widget _turn(Turn turn, int index) {
    final role = _roleName(turn.step);
    final text = turn.step == Step.WRITE ? '正在撰写。' : turn.text;
    return Padding(
      key: ValueKey('team-turn-$index-${turn.step.value}'),
      padding: const EdgeInsets.only(bottom: 16, top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (task.hasTeam()) ...[
            Avatar(switch (turn.step) {
              Step.COLLECT || Step.ANSWER => task.team.researcher.avatar,
              Step.QUESTION => task.team.reviewer.avatar,
              _ => task.team.editor.avatar,
            }, size: 32),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      role,
                      style: type(14, color: forest, weight: FontWeight.w700),
                    ),
                    Text(_stepLabel(turn.step), style: type(12, color: subtle)),
                  ],
                ),
                if (text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(text, style: type(14, color: body, height: 1.6)),
                ],
                if (turn.step == Step.COLLECT && turn.citations.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final citation in turn.citations)
                          _citation(citation),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  int _exchanges(List<Turn> turns) {
    var open = false;
    var rounds = 0;
    for (final turn in turns) {
      if (turn.step == Step.QUESTION) open = true;
      if (open && turn.step == Step.ANSWER) {
        rounds++;
        open = false;
      }
    }
    return rounds;
  }

  @override
  Widget build(BuildContext context) {
    final selectedTurns = _turns;
    final isDraft = draft != null;
    final heading = isDraft ? '小组交流 · v${draft!.version}' : '小组交流';
    return Card(
      margin: EdgeInsets.zero,
      color: Theme.of(context).colorScheme.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: line),
        borderRadius: BorderRadius.circular(15),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: ValueKey(
          'team-timeline-${isDraft ? 'draft-${draft!.version}' : 'running'}',
        ),
        initiallyExpanded: !isDraft,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(13, 0, 13, 6),
        title: Text(heading, style: type(14, weight: FontWeight.w700)),
        subtitle: Text(
          isDraft
              ? '${selectedTurns.expand((t) => t.citations).length} 段原文 · ${_exchanges(selectedTurns)} 轮核对'
              : '${_roleName(task.step)}正在${switch (task.step) {
                  Step.COLLECT => '选取原文',
                  Step.QUESTION => '核对摘录',
                  Step.ANSWER => '回答问题',
                  Step.WRITE => '撰写成果',
                  _ => '准备协作',
                }}',
          style: type(12, color: subtle),
        ),
        children: [
          if (!isDraft && task.step != Step.IDLE)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '当前步骤 · ${_stepLabel(task.step)}',
                style: type(12, color: forest, weight: FontWeight.w600),
              ),
            ),
          if (selectedTurns.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 0, 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('暂无交流记录', style: type(13, color: subtle)),
              ),
            )
          else
            for (var i = 0; i < selectedTurns.length; i++)
              _turn(selectedTurns[i], i),
        ],
      ),
    );
  }
}
