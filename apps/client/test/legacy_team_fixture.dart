import 'package:onagents_client_sdk/onagents_client_sdk.dart';

Team savedTeam(Member editor) => Team(
  id: 1,
  revision: 1,
  name: '协作小组',
  editor: editor.deepCopy(),
  researcher: Member(name: '知秋', instructions: '整理资料', avatar: 1),
  reviewer: Member(name: '言舟', instructions: '核对事实', avatar: 2),
);
