import 'generated/demo.pb.dart';

const wireVersion = 1;
const defaultGoal = '整理本周项目进展和风险，每项附上出处，先给我一版草稿。';
const sources = [
  (name: '周一 · 迭代计划.md', quote: '本周计划于周四发布新版工作台。'),
  (name: '周五 · 发布记录.md', quote: '新版工作台已于周五上线，首批用户已完成迁移。'),
  (name: '周五 · 风险清单.md', quote: '回滚演练尚未完成，发布负责人需在下周一前补齐。'),
];

String timeLabel(DateTime time) =>
    '${time.hour.toString().padLeft(2, "0")}:${time.minute.toString().padLeft(2, "0")}';

extension RoomState on Room {
  Task? get current => tasks.lastOrNull;
  bool get active => current != null && !current!.finished;
  bool get needsMe => [
    Phase.REQUESTED,
    Phase.DECLINED,
    Phase.REVIEW,
    Phase.PAUSED,
  ].contains(current?.phase);
}

extension TaskState on Task {
  bool get finished => phase == Phase.ACCEPTED || phase == Phase.CANCELLED;
  String get label => switch (phase) {
    Phase.REQUESTED => '等待授权',
    Phase.DECLINED => '等待决策',
    Phase.RUNNING => '执行中',
    Phase.PAUSED => '已暂停',
    Phase.REVIEW => '待验收',
    Phase.ACCEPTED => '已验收',
    Phase.CANCELLED => '已取消',
    _ => '未开始',
  };
}

extension Lookup on Workspace {
  Room? findRoom(String id) => rooms.where((r) => r.spec.id == id).firstOrNull;
  Agent member(String id) => agents.firstWhere((a) => a.id == id);
  String title(RoomSpec spec) =>
      spec.direct ? member(spec.lead).name : spec.name;
}

Workspace sampleWorkspace() {
  final agents = [
    Agent(
      id: 'editor',
      name: '阿澈',
      role: '主编',
      style: 0,
      instructions: '拆解周报目标，汇总证据并提交草稿。',
    ),
    Agent(
      id: 'reader',
      name: '小芽',
      role: '资料员',
      style: 1,
      instructions: '从已获准的周记中提取事实和引用。',
    ),
    Agent(
      id: 'reviewer',
      name: '柚子',
      role: '审校',
      style: 2,
      instructions: '核对数据和日期，指出矛盾与缺口。',
    ),
    Agent(
      id: 'ideas',
      name: '蓝鲸',
      role: '策划',
      style: 3,
      instructions: '整理选题，评估创意的可行性。',
    ),
  ];
  return Workspace(
    agents: agents,
    rooms: [
      Room(
        spec: RoomSpec(
          id: 'weekly',
          name: '项目周报组',
          members: ['editor', 'reader', 'reviewer'],
          lead: 'editor',
        ),
      ),
      Room(
        spec: RoomSpec(
          id: 'ideas',
          name: '灵感研究所',
          members: ['ideas', 'reader', 'editor'],
          lead: 'ideas',
        ),
      ),
      Room(
        spec: RoomSpec(
          id: 'reading',
          name: '阅读小组',
          members: ['reader', 'reviewer'],
          lead: 'reader',
        ),
      ),
      for (final a in agents) directRoom(a),
    ],
  );
}

Room directRoom(Agent a) => Room(
  spec: RoomSpec(id: 'dm-${a.id}', lead: a.id, members: [a.id], direct: true),
);

Report buildReport(Task task, {String request = ''}) {
  final plan = task.sources.contains(1);
  final released = task.sources.contains(2);
  final risk = task.sources.contains(3);
  final brief = request.contains('精简');
  return Report(
    version: task.reports.length + 1,
    request: request,
    riskFirst: request.contains('风险'),
    summary: [
      if (plan) '原计划周四发布新版工作台。[1]',
      if (released) brief ? '周五实际发布。[2]' : '周五正式上线，首批用户迁移完成。[2]',
      if (!released) '实际发布时间尚未核实，缺少发布记录。',
      if (!plan) '未授权迭代计划，无法核对计划日期。',
    ].join(' '),
    risks: risk
        ? (brief ? '回滚演练待补齐。[3]' : '回滚演练尚未完成，建议发布负责人下周一前补齐。[3]')
        : '未授权风险清单，当前风险尚未核实。',
  );
}
