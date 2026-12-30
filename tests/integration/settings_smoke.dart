// End-to-end settings exchange across verified account routes.
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'smoke_support.dart' show check, log;

Future<AgentSettingsResult> exchangeSettings(
  ConversationClient client,
  String thread, [
  AgentSettings? edit,
]) async {
  final id = client.newId();
  final view = await client.request(
    ConversationCommand(
      action: edit == null
          ? ConversationAction.FETCH_AGENT_SETTINGS
          : ConversationAction.UPDATE_AGENT_SETTINGS,
      thread: thread,
      settings: edit,
    ),
    id: id,
  );
  check(view.remoteSettings.requestId == id, 'delivery not identified');
  final stop = DateTime.now().add(const Duration(seconds: 45));
  while (DateTime.now().isBefore(stop)) {
    final result = (await client.read(thread)).remoteSettings;
    if (result.requestId == id &&
        result.state != AgentSettingsState.SETTINGS_PENDING) {
      check(
        result.state != AgentSettingsState.SETTINGS_EXPIRED,
        'settings timed out',
      );
      return result;
    }
    await Future<void>.delayed(const Duration(milliseconds: 375));
  }
  throw StateError('no result for settings request');
}

Future<ChatAgent> setAccess(
  ConversationClient home,
  bool allow, {
  String? style,
}) async {
  final source = (await home.read('')).agents.single.deepCopy()
    ..allowRemoteSettings = allow;
  if (style != null) source.style = style;
  final view = await home.request(
    ConversationCommand(
      action: ConversationAction.SAVE_AGENT,
      thread: 'agent/${source.id}',
      agent: source,
    ),
  );
  return view.agents.single;
}

Future<void> exerciseSettings(
  ConversationClient client,
  ConversationClient home,
  String thread, {
  bool race = true,
}) async {
  final original = (await home.read('')).agents.single;
  final existing = await client.read(thread);
  final denied = await exchangeSettings(client, thread);
  check(
    denied.state == AgentSettingsState.SETTINGS_READ_ONLY && !denied.hasValue(),
    'closed profile disclosed editable settings',
  );
  final allowed = await setAccess(home, true);
  var editable = await exchangeSettings(client, thread);
  check(
    editable.state == AgentSettingsState.SETTINGS_EDITABLE &&
        editable.value.revision == allowed.revision,
    'no matching public projection',
  );
  if (race) {
    await setAccess(home, true, style: 'detailed');
    final conflict = await exchangeSettings(
      client,
      thread,
      editable.value.deepCopy()..name = '过期名称',
    );
    check(
      conflict.state == AgentSettingsState.SETTINGS_CONFLICT &&
          !conflict.hasValue() &&
          (await home.read('')).agents.single.style == 'detailed',
      'stale change won the race',
    );
    log('PASS  local edit wins against an outdated permission and revision');
    editable = await exchangeSettings(client, thread);
  }
  final patch = editable.value.deepCopy()
    ..name = '修订后的编辑'
    ..style = 'concise';
  final saved = await exchangeSettings(client, thread, patch);
  final current = (await home.read('')).agents.single;
  check(
    saved.state == AgentSettingsState.SETTINGS_SAVED &&
        saved.value.revision == patch.revision + 1 &&
        current.revision == saved.value.revision &&
        current.style == 'concise' &&
        current.member.name == patch.name &&
        current.member.instructions == original.member.instructions &&
        current.backend == original.backend &&
        current.role == original.role &&
        current.member.avatar == original.member.avatar &&
        current.allowRemoteSettings,
    'wrong remote edit projection or private field changed',
  );
  final restored = original.deepCopy()
    ..revision = current.revision
    ..allowRemoteSettings = false;
  await home.request(
    ConversationCommand(
      action: ConversationAction.SAVE_AGENT,
      thread: 'agent/${restored.id}',
      agent: restored,
    ),
  );
  final after = await client.read(thread);
  check(
    existing.draft == after.draft &&
        existing.messages.map((m) => m.text).join('|') ==
            after.messages.map((m) => m.text).join('|'),
    'settings exchange modified the private transcript',
  );
  log(
    'PASS  opt-in remote name and style saved by the owning Host with unchanged private fields, chat and drafts',
  );
}
