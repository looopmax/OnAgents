part of 'harness_manager.dart';

final _modelActions = {
  ModelAction.MODEL_READ: '查看模型与资源',
  ModelAction.MODEL_INSTALL: '安装 Qwen3 1.7B',
  ModelAction.MODEL_USE_LOCAL: '切到本机模型',
  ModelAction.MODEL_USE_API: '切到已配置的 API',
  ModelAction.MODEL_STOP: '停止当前工作',
};
final _effects = {
  ModelAction.MODEL_READ: '可查看模型状态、安装进度和可用资源。',
  ModelAction.MODEL_INSTALL: '将联网下载约 1.1 GB 的内置模型并校验文件。不会更改默认模型。',
  ModelAction.MODEL_USE_LOCAL: '后续默认在执行设备上推理。',
  ModelAction.MODEL_USE_API: '后续请求的内容可能发送到执行设备上已配置的外部接口。',
  ModelAction.MODEL_STOP: '将中止当前下载或生成，已生成的部分可能丢失。',
};

class _DeviceModels extends StatefulWidget {
  const _DeviceModels({super.key, required this.page});
  final _ManagerState page;
  @override
  State<_DeviceModels> createState() => _DeviceModelsState();
}

class _DeviceModelsState extends State<_DeviceModels> {
  _ManagerState get page => widget.page;
  late final client = DeviceModels(
    page.state.session.transport,
    page.state.account.id,
    page.peer!,
  );
  ModelReport? access, remote;
  String? message;
  Timer? expiry, share, progress;
  bool open = false, working = false;
  bool active() =>
      mounted && page.connected && client.owner == page.state.account.id;
  @override
  void dispose() {
    progress?.cancel();
    expiry?.cancel();
    share?.cancel();
    super.dispose();
  }

  Future<void> perform(
    ModelAction action, {
    ModelAction scope = ModelAction.MODEL_NONE,
  }) async {
    if (working || !active()) return;
    progress?.cancel();
    final local = {
      ModelAction.MODEL_ALLOW,
      ModelAction.MODEL_REVOKE,
      ModelAction.MODEL_ACCESS,
    }.contains(action);
    final grant = action == ModelAction.MODEL_ALLOW;
    final write = DeviceModels.mutations.contains(action);
    final target = grant ? scope : action;
    final previous = grant ? access : remote;
    setState(() {
      working = true;
      message = null;
    });
    try {
      if (grant || write) {
        final ok = await confirm(
          context,
          '${_modelActions[target]}？',
          '${grant ? "允许" : "请求"}「${page.label}」${page.suffix}。\n${_effects[target]}'
              '${grant ? "\n授权持续 5 分钟，将替换对方已有的模型权限。" : " "}'
              '${grant && target != ModelAction.MODEL_READ ? "修改仅限一次，期间可查看模型状态。" : ""}',
          grant ? '确认授权' : '确认操作',
        );
        if (!ok ||
            !active() ||
            (write && previous != remote) ||
            (grant && previous != access)) {
          return;
        }
      }
      final reply = await client.perform(
        action,
        scope: scope,
        confirmed: grant || write,
        previous: previous,
        active: active,
      );
      if (!active()) return;
      if (local) {
        share?.cancel();
        access = null;
      } else {
        expiry?.cancel();
        remote = null;
      }
      if (reply.state == ModelState.MODEL_ALLOWED) {
        if (local) {
          access = reply;
        } else {
          remote = reply;
        }
        final timer = Timer(
          Duration(seconds: local && reply.seconds == 0 ? 300 : reply.seconds),
          () {
            if (mounted) {
              setState(() {
                if (local) {
                  access = null;
                } else {
                  remote = null;
                }
              });
            }
          },
        );
        if (local) {
          share = timer;
        } else {
          expiry = timer;
        }
      } else {
        if (reply.state == ModelState.MODEL_APPLIED &&
            target == ModelAction.MODEL_INSTALL) {
          progress = Timer(const Duration(seconds: 1), () {
            if (mounted && open) unawaited(perform(ModelAction.MODEL_READ));
          });
        }
        message = switch (reply.state) {
          ModelState.MODEL_DENIED => '请在执行设备上单独授权模型访问，然后刷新。',
          ModelState.MODEL_CHANGED => '设备状态已变化，请重新授权。',
          ModelState.MODEL_APPLIED =>
            target == ModelAction.MODEL_INSTALL
                ? '安装已开始，请刷新查看进度。'
                : '操作已完成，一次性授权已使用。',
          ModelState.MODEL_EXPIRED => '未能核实结果，请先刷新状态。',
          _ => '操作未完成，请检查执行设备后重新授权。',
        };
      }
    } catch (e) {
      if (mounted) {
        message = e is DeviceModelFailure ? e.message : '未能核实结果，请检查设备连接。';
        if (!local) remote = null;
      }
    } finally {
      if (mounted) {
        setState(() => working = false);
        if (open && active() && remote?.installing == true) {
          progress = Timer(const Duration(seconds: 3), () {
            if (mounted && open) unawaited(perform(ModelAction.MODEL_READ));
          });
        }
      }
    }
  }

  Future<void> refresh() async {
    if (page.canShare) await perform(ModelAction.MODEL_ACCESS);
    if (!page.controller && active()) await perform(ModelAction.MODEL_READ);
  }

  @override
  Widget build(BuildContext context) {
    final local = access;
    final view = remote;
    final enabled = page.connected && !working && !page.busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextButton.icon(
                key: const ValueKey('device-models'),
                onPressed: working
                    ? null
                    : () {
                        setState(() => open = !open);
                        if (open) unawaited(refresh());
                      },
                style: TextButton.styleFrom(alignment: Alignment.centerLeft),
                icon: Icon(
                  open ? LucideIcons.chevronDown : LucideIcons.chevronRight,
                  size: 15,
                ),
                label: Text(page.controller ? '模型授权' : '模型与资源'),
              ),
            ),
            if (open)
              IconButton(
                tooltip: '刷新模型',
                onPressed: enabled ? refresh : null,
                icon: const Icon(LucideIcons.refreshCw, size: 16),
              ),
          ],
        ),
        if (open) ...[
          if (working) const LinearProgressIndicator(minHeight: 2),
          if (view != null && page.connected) ...[
            Text(
              'Qwen3 1.7B · ${_stage(view)}',
              style: type(14, weight: FontWeight.w600),
            ),
            if (view.installing && view.size > 0)
              LinearProgressIndicator(value: view.received / view.size),
            Text(
              '模型文件 ${view.received ~/ (1024 * 1024)} / ${view.size ~/ (1024 * 1024)} MiB\nAPI · ${view.apiReady ? "已配置" : "未配置"}\n默认使用${view.apiDefault ? " API" : "本机模型"} · ${view.running ? "推理中" : "空闲"}\n可用内存 ${view.memoryMib} MiB · 可用磁盘 ${view.diskMib} MiB\n本机推理需要 ${view.requiredMemoryMib} MiB 内存',
              style: type(13, height: 1.6),
            ),
            Text(
              view.usageReady
                  ? '本账号在这台设备最近 ${view.recentCalls} 次推理（最多 512 次）\n输入 ${view.inputTokens} · 输出 ${view.outputTokens} token'
                        '${view.missingUsage > 0 ? " · ${view.missingUsage} 次缺少用量" : ""}'
                  : '本账号的推理用量暂不可用',
              style: type(13, height: 1.55),
            ),
            if (DeviceModels.mutations.contains(view.scope))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('model-change'),
                  onPressed: enabled ? () => perform(view.scope) : null,
                  child: Text(_modelActions[view.scope]!),
                ),
              ),
          ],
          if (message != null)
            Semantics(
              liveRegion: true,
              child: Text(
                message!,
                style: type(13, color: subtle, height: 1.5),
              ),
            ),
          if (page.canShare) ...[
            const Divider(),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  local == null || local.seconds == 0
                      ? '对方查看或操作本机模型'
                      : '对方可${_modelActions[local.scope]} · 最多 5 分钟',
                  style: type(13),
                ),
                if (local != null && local.seconds > 0)
                  TextButton(
                    onPressed: working
                        ? null
                        : () => perform(ModelAction.MODEL_REVOKE),
                    child: const Text('撤销模型授权'),
                  ),
                PopupMenuButton<ModelAction>(
                  enabled: enabled,
                  key: const ValueKey('model-share'),
                  onSelected: (action) =>
                      perform(ModelAction.MODEL_ALLOW, scope: action),
                  itemBuilder: (_) => [
                    for (final entry in _modelActions.entries)
                      if (available(entry.key, local))
                        PopupMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                    child: Text('选择授权'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  bool available(ModelAction action, ModelReport? local) {
    if (action == ModelAction.MODEL_READ) return true;
    if (local == null) return false;
    final idle = !local.running && !local.installing;
    return switch (action) {
      ModelAction.MODEL_INSTALL => local.canInstall,
      ModelAction.MODEL_STOP => local.canStop,
      ModelAction.MODEL_USE_API => idle && local.apiReady && !local.apiDefault,
      ModelAction.MODEL_USE_LOCAL =>
        idle &&
            local.engine &&
            local.apiDefault &&
            local.stage == InstallStage.READY,
      _ => false,
    };
  }

  String _stage(ModelReport r) {
    if (!r.engine) return '当前版本缺少推理组件';
    if (r.installing && r.size > 0) {
      return switch (r.stage) {
        InstallStage.DOWNLOADING =>
          '下载中 ${(100 * r.received / r.size).floor()}%',
        InstallStage.COPYING => '导入中',
        _ => '校验中',
      };
    }
    if (r.stage == InstallStage.READY) return '已就绪';
    return r.canInstall ? '可安装' : '未安装 · 暂不可安装';
  }
}
