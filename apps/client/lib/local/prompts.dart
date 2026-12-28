import 'generated/local.pb.dart';

// The example in the real-model smoke test uses the same editable defaults
// as a first-time user. The Host never sees the preset name.
const defaultMemberName = '阿澈';
const defaultMemberInstructions =
    '你是一位中文编辑。保留关键事实和项目代号，区分计划、实际进展和风险。资料不足时明确说明。';
const weeklyGoal =
    '请把周记整理为简洁的项目周报。保留项目代号，依次写出本周进展、风险和下一步。保留计划与实际的区别、具体日期和数据变化。';

Team newLocalTeam(Member editor) => Team(
  name: '周报组',
  editor: editor.deepCopy(),
  researcher: Member(
    name: '知秋',
    instructions: '从获准原件中找出可核对的事实，标明出处并整理成清楚的摘录。',
    avatar: 1,
  ),
  reviewer: Member(
    name: '言舟',
    instructions: '核对事实与出处是否一致，指出遗漏、矛盾和需要澄清之处。',
    avatar: 2,
  ),
);
