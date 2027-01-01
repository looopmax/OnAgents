import 'package:flutter/material.dart';
import 'package:onagents_chat/onagents_chat.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';

/// The marker is a lookup hint, never authority to read or share anything.
/// Resolve only through the signed-in user's current transcript.
class GoalSource {
  const GoalSource(this.id, this.version);
  final String id;
  final int version;

  String get marker => '【重新核查 $id 第 $version 版】\n';
  static final _pattern = RegExp(
    r'^【重新核查 ([a-zA-Z0-9_-]{1,64}) 第 ([1-6]) 版】\n',
  );

  static GoalSource? parse(String text) {
    final match = _pattern.firstMatch(text);
    return match == null ? null : GoalSource(match[1]!, int.parse(match[2]!));
  }
}

class CompareGoalSource extends StatefulWidget {
  const CompareGoalSource({
    super.key,
    required this.state,
    required this.goal,
    required this.version,
    required this.source,
  });
  final WorkspaceController state;
  final ChatGoal goal;
  final int version;
  final GoalSource source;

  @override
  State<CompareGoalSource> createState() => _CompareGoalSourceState();
}

class _CompareGoalSourceState extends State<CompareGoalSource> {
  bool loading = false;
  String? error;

  Future<void> compare() async {
    if (loading) return;
    final state = widget.state;
    final thread = state.selected;
    final revision = state.goalRevision;
    final source = widget.source;
    final version = widget.version;
    final current = widget.goal;
    setState(() {
      loading = true;
      error = null;
    });
    final original = await state.readGroupResult(source.id);
    if (!mounted) return;
    setState(() => loading = false);
    if (state.selected != thread ||
        state.goalRevision != revision ||
        version != widget.version ||
        current.id != widget.goal.id) {
      return;
    }
    if (original == null ||
        original.id == current.id ||
        source.version > original.editions.length ||
        original.editions[source.version - 1].body.isEmpty) {
      setState(() => error = '本设备没有对应的原稿，请在收到原稿的设备上对比。');
      return;
    }
    await compareDrafts(
      context,
      Draft(
        version: source.version,
        text: original.editions[source.version - 1].body,
      ),
      Draft(version: version, text: current.editions[version - 1].body),
      recheck: true,
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton.icon(
        onPressed: loading ? null : compare,
        icon: const Icon(Icons.compare_arrows, size: 18),
        label: Text(loading ? '读取原稿…' : '对比核查前原稿'),
      ),
      if (error != null) Text(error!, style: type(13, color: amber)),
    ],
  );
}
