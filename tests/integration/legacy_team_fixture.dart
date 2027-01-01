import 'package:onagents_client_sdk/onagents_client_sdk.dart';

const defaultMemberName = '阿澈';
const defaultMemberInstructions = '根据用户目标整理信息并给出具体、可执行的建议。缺少依据时明确说明。';

Team newLocalTeam(Member editor) => Team(
  name: '协作小组',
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
