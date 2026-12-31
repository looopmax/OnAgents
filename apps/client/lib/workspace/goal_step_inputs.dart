import 'package:onagents_client_sdk/onagents_client_sdk.dart';

Iterable<int> goalDependencies(ChatGoal goal, int index) {
  final step = goal.steps[index];
  if (step.role == GoalRole.GOAL_SYNTHESIZE || step.requires.isEmpty) {
    return Iterable<int>.generate(index);
  }
  return <int>{0, ...step.requires};
}

String goalInputLabel(ChatGoal goal, int index, {bool? dependenciesOnly}) {
  if (goal.revisionRequest.isNotEmpty && index == goal.steps.length - 1) {
    return '团队目标、修订要求和上一版已交付成果';
  }
  final deps = goalDependencies(goal, index).map((n) => n + 1).join('、');
  final restricted =
      dependenciesOnly ?? goal.steps[index].contract.dependenciesOnly;
  return [
    '团队目标',
    if (deps.isNotEmpty) '第 $deps 步产物',
    if (goal.hasConsultation() &&
        goal.consultation.asker == index &&
        goal.consultation.answerSeq != 0)
      '本步求助答复',
    if (!restricted) '可用的群聊记录及已批准的目标资料',
  ].join('、');
}
