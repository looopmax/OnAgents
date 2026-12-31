import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import '../workspace/devices.dart';
import 'attachments.dart';

part 'harness_rows.dart';
part 'device_models.dart';
part 'harness_actions.dart';

const _builtin = 'onagents';
const _names = {
  'onagents': 'OnAgents',
  'commandcode': 'Command Code',
  'opencode': 'OpenCode',
  'claude': 'Claude Code',
  'pi': 'Pi',
  'kimi': 'Kimi Code',
  'deepseek': 'DeepSeek Harness',
  'minimax': 'MiniMax Code',
};

Future<void> showHarnessManager(
  BuildContext context,
  WorkspaceController state, [
  AccountDevice? peer,
]) async {
  await panel<void>(
    context,
    'Harness 与智能体',
    _Manager(state: state, peer: peer?.deepCopy()),
    width: 532,
  );
}

class _Manager extends StatefulWidget {
  const _Manager({required this.state, required this.peer});
  final WorkspaceController state;
  final AccountDevice? peer;
  @override
  State<_Manager> createState() => _ManagerState();
}

class _ManagerState extends State<_Manager> {
  WorkspaceController get state => widget.state;
  AccountDevice? get peer => widget.peer;
  late final manager = HarnessManager(
    state.session.transport,
    state.account.id,
    peer: peer,
  );
  bool get local => peer == null;
  bool get canShare => !local && state.session.supportsInference;
  bool get controller => peer?.platform == 'iOS';
  AccountDevice? get current => state.accountDevices
      .where((d) => d.id == peer?.id && d.hostId == peer?.hostId)
      .firstOrNull;
  bool get connected =>
      state.online &&
      state.session.view?.capabilities.harnessManagement == true &&
      (local || (state.directoryReady && current?.reachable() == true));
  String get label => current?.name ?? peer?.name ?? state.device;
  String get suffix => peer == null
      ? ''
      : ' · ${peer!.hostId.substring(0, peer!.hostId.length.clamp(0, 8))}';
  bool busy = false;
  String? problem;
  HarnessDirectory? data;
  DateTime? sharedUntil;
  Timer? expiry, grant;
  int generation = 0;
  String? expanded;
  bool initiated = false;
  late bool online;

  @override
  void initState() {
    super.initState();
    online = connected;
    state.addListener(onChange);
    unawaited(refresh());
  }

  @override
  void dispose() {
    ++generation;
    state.removeListener(onChange);
    expiry?.cancel();
    grant?.cancel();
    super.dispose();
  }

  void onChange() {
    if (!mounted || online == connected) return;
    online = connected;
    invalidate(online ? '设备已恢复，请刷新。' : '设备离线或身份已变化，已停止管理。');
  }

  bool valid(int token) => mounted && token == generation;
  Future<void> refresh() async {
    if (busy) return;
    if (canShare) await access(HarnessAction.HARNESS_ACCESS);
    if (!mounted || controller) return;
    if (connected) {
      await run(HarnessAction.HARNESS_LIST);
    } else {
      setState(() => problem = '设备离线或身份已变化。');
    }
  }

  Future<void> access(HarnessAction action) async {
    if (!mounted || busy) return;
    final token = generation;
    setState(() => busy = true);
    try {
      final result = await manager.perform(action, active: () => valid(token));
      if (!valid(token)) return;
      if (result.state != HarnessState.HARNESS_READY) {
        throw const HarnessFailure('未能确认管理权限。');
      }
      grant?.cancel();
      final ttl = Duration(seconds: result.seconds);
      setState(() {
        sharedUntil = result.seconds > 0 ? DateTime.now().add(ttl) : null;
        if (action != HarnessAction.HARNESS_ACCESS) problem = null;
      });
      if (sharedUntil != null) {
        grant = Timer(ttl, () {
          if (mounted) setState(() => sharedUntil = null);
        });
      }
    } catch (e) {
      if (valid(token)) {
        setState(
          () => problem = e is HarnessFailure ? e.message : '暂时无法核对管理权限。',
        );
      }
    } finally {
      if (valid(token)) setState(() => busy = false);
    }
  }

  Future<void> run(
    HarnessAction action, {
    String harnessId = '',
    String agentId = '',
    String name = '',
  }) async {
    if (!mounted || !connected || busy) return;
    final previous = data;
    final read = action == HarnessAction.HARNESS_LIST;
    if (!read && previous == null) return;
    final token = ++generation;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final next = await manager.perform(
        action,
        previous: previous,
        harnessId: harnessId,
        agentId: agentId,
        name: name,
        active: () => valid(token) && connected,
      );
      if (!valid(token) || !connected) return;
      if (next.state != HarnessState.HARNESS_READY) {
        final detail = switch (next.state) {
          HarnessState.HARNESS_DENIED =>
            '无管理权限。请在对方的「设备与 Harness」选择这台设备，开启 5 分钟管理。',
          HarnessState.HARNESS_STALE => '目录已更新，请刷新后再操作。',
          HarnessState.HARNESS_BUSY => '服务正在使用或仍有绑定，请先结束任务或改绑智能体。',
          HarnessState.HARNESS_UNAVAILABLE => '程序不可用或已停用，请在所属设备上检查。',
          _ => '授权或请求已过期，请刷新确认。',
        };
        if (next.state == HarnessState.HARNESS_BUSY ||
            next.state == HarnessState.HARNESS_UNAVAILABLE) {
          setState(() => problem = detail);
        } else {
          invalidate(detail);
        }
        return;
      }
      expiry?.cancel();
      setState(() {
        data = next;
        if (!initiated ||
            action == HarnessAction.HARNESS_MOUNT ||
            action == HarnessAction.HARNESS_ASSIGN ||
            action == HarnessAction.HARNESS_CREATE_AGENT) {
          expanded = harnessId.isEmpty ? _builtin : harnessId;
        }
        if (expanded != null && !next.entries.any((e) => e.id == expanded)) {
          expanded = _builtin;
        }
        initiated = true;
      });
      if (!local) {
        expiry = Timer(
          Duration(seconds: next.seconds),
          () => invalidate('管理权限已到期，请重新授权。'),
        );
      }
      if (!read) unawaited(state.refreshDirectory());
    } catch (e) {
      if (!valid(token)) return;
      final message = e is HarnessFailure ? e.message : '未能确认操作结果，请刷新核对。';
      if (local && !read && e is HarnessFailure) {
        setState(() => problem = message);
      } else {
        invalidate(message);
      }
    } finally {
      if (valid(token)) setState(() => busy = false);
    }
  }

  void invalidate(String reason) {
    if (!mounted) return;
    ++generation;
    expiry?.cancel();
    setState(() {
      data = null;
      busy = false;
      problem = reason;
    });
  }

  void toggle(String id) =>
      setState(() => expanded = expanded == id ? null : id);

  @override
  Widget build(BuildContext context) => directoryView();
}
