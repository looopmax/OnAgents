import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import 'host_space.dart';
import 'topology.dart';

Future<void> showDevices(
  BuildContext context,
  LocalSession session, {
  WorkspaceController? workspace,
  VoidCallback? openTopology,
}) async {
  final jump = await panel<bool>(
    context,
    '我的设备',
    _Devices(
      session,
      workspace: workspace,
      externalTopology: openTopology != null,
    ),
    width: 560,
  );
  if (jump == true && context.mounted) openTopology?.call();
}

/// Remember exactly which profile was displayed when editing. A refresh may
/// update the session while the name is being typed.
class _Devices extends StatefulWidget {
  const _Devices(
    this.session, {
    this.workspace,
    required this.externalTopology,
  });
  final bool externalTopology;
  final LocalSession session;
  final WorkspaceController? workspace;
  @override
  State<_Devices> createState() => _DevicesState();
}

class _DevicesState extends State<_Devices> {
  LocalSession get session => widget.session;
  DeviceProfile? editing;
  final name = TextEditingController();
  String? error;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _rename(DeviceProfile device) async {
    if (session.sending) return;
    final ok = await session.submit(
      Operation.RENAME_DEVICE,
      device: device,
      text: name.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      error = ok ? null : session.error;
      if (ok) editing = null;
    });
  }

  Color get card => Theme.of(context).colorScheme.surface;

  void _topology() {
    if (widget.externalTopology) {
      Navigator.pop(context, true);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DeviceTopologyPage(state: widget.workspace!),
      ),
    );
  }

  String _capacity(int mib) {
    if (!session.online || mib <= 0) return '—';
    return mib < 1024 ? '$mib MiB' : '${(mib / 1024).toStringAsFixed(1)} GiB';
  }

  Widget _overview(WorkspaceController state) => ListenableBuilder(
    listenable: state,
    builder: (context, _) {
      final devices = state.devices;
      final online = devices.where((d) => d.accountOnline).length;
      final summary = !state.directoryReady
          ? state.directoryPaused
                ? '设备目录正在重连'
                : '正在同步设备目录'
          : devices.isEmpty
          ? '暂无其他设备'
          : '其他设备在线 $online / ${devices.length} 台';
      return Container(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(LucideIcons.monitorSmartphone, size: 19, color: subtle),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text('同账号设备', style: type(14, weight: FontWeight.w600)),
                  Text(summary, style: type(13, color: subtle)),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _profile(Snapshot view) {
    final d = view.device;
    final live = session.online;
    final resources = view.hasLocalModel() ? view.localModel : view.model;
    final busy =
        view.busyTask != 0 || view.hosts.collaboration.activeId.isNotEmpty;
    final compact =
        MediaQuery.sizeOf(context).width < 400 ||
        MediaQuery.textScalerOf(context).scale(14) > 18;
    final model = session.installing
        ? '正在安装模型'
        : session.ready
        ? '${view.model.name.split(' · ').first} · 本机推理'
        : '本机模型未就绪';
    final status = !live
        ? '服务未连接'
        : busy
        ? '正在执行'
        : '运行中';
    return Container(
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: compact ? 40 : 56,
                height: compact ? 40 : 56,
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  session.embedded
                      ? LucideIcons.smartphone
                      : LucideIcons.monitor,
                  size: compact ? 20 : 28,
                  color: forest,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            d.name,
                            style: type(18, weight: FontWeight.w700),
                          ),
                        ),
                        Label('本机', bg: card),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${d.platform} · ${d.architecture}',
                      style: type(13, color: subtle),
                    ),
                  ],
                ),
              ),
              if (editing == null && live)
                IconButton(
                  tooltip: '修改设备名称',
                  icon: Icon(LucideIcons.pencil, size: 16),
                  onPressed: session.sending
                      ? null
                      : () {
                          setState(() {
                            editing = d.deepCopy();
                            name.text = d.name;
                            error = null;
                          });
                        },
                ),
            ],
          ),
          if (editing != null) ...[
            const SizedBox(height: 16),
            TextField(
              autofocus: true,
              controller: name,
              enabled: !session.sending,
              maxLength: 32,
              decoration: InputDecoration(
                labelText: '设备名称',
                filled: true,
                fillColor: card,
                counterText: '',
              ),
              onChanged: (_) => setState(() => error = null),
            ),
            const SizedBox(height: 7),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: session.sending
                      ? null
                      : () => setState(() {
                          editing = null;
                          error = null;
                        }),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed:
                      !live ||
                          session.sending ||
                          name.text.trim().isEmpty ||
                          name.text.trim() == editing!.name
                      ? null
                      : () => _rename(editing!),
                  child: const Text('保存名称'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Divider(height: 1, color: line),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Dot(live ? teal : muted, size: 7),
                  const SizedBox(width: 7),
                  Text(
                    status,
                    style: type(
                      13,
                      color: live ? forest : subtle,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Text(
                '可用内存 ${_capacity(resources.memoryMib)}',
                style: type(13, color: body),
              ),
              Text(
                '可用磁盘 ${_capacity(resources.diskMib)}',
                style: type(13, color: body),
              ),
            ],
          ),
          if (live && session.supportsInference) ...[
            const SizedBox(height: 8),
            Text(
              busy ? '任务 #${view.busyTask} · $model' : model,
              style: type(12, color: subtle),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: session.changes,
    builder: (context, _) {
      final view = session.view;
      if (view == null || !view.hasDevice()) {
        return const Text('尚未获取设备信息，请重新连接本机服务。');
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _profile(view),
          if (widget.workspace != null || widget.externalTopology) ...[
            const SizedBox(height: 12),
            Material(
              color: card,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: line),
                borderRadius: BorderRadius.circular(14),
              ),
              child: InkWell(
                key: const ValueKey('devices-open-topology'),
                borderRadius: BorderRadius.circular(14),
                onTap: _topology,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.network, size: 19, color: accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '查看网络拓扑与可达性',
                              style: type(14, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '设置 → 设备与 Harness → 网络拓扑',
                              style: type(12, color: subtle, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                      Icon(LucideIcons.chevronRight, size: 17, color: muted),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (widget.workspace != null) ...[
            const SizedBox(height: 12),
            _overview(widget.workspace!),
          ],
          if (view.hasHosts()) ...[
            const SizedBox(height: 23),
            HostSpace(
              session: session,
              directory: view.hosts,
              enabled: session.online && !session.sending && editing == null,
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: type(13, color: danger)),
            ),
          const SizedBox(height: 20),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 6,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
              if (widget.workspace != null || widget.externalTopology)
                FilledButton(onPressed: _topology, child: const Text('打开网络拓扑')),
            ],
          ),
        ],
      );
    },
  );
}

/// A frozen fact, separate from today's online status.
class ExecutionDevice extends StatelessWidget {
  const ExecutionDevice({super.key, required this.task, required this.session});
  final Task task;
  final LocalSession session;
  @override
  Widget build(BuildContext context) {
    final saved = task.executionDevice;
    final known = task.hasExecutionDevice();
    final current = session.view?.device;
    final local = known && saved.id == current?.id;
    return Padding(
      padding: const EdgeInsets.only(top: 13),
      child: Row(
        children: [
          Icon(LucideIcons.monitor, size: 18, color: accent),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('执行设备', style: type(12, color: subtle)),
                Text(
                  known ? '${saved.name} · ${saved.platform}' : '本机 · 旧版记录',
                  style: type(14, weight: FontWeight.w600),
                ),
                if (local && saved.name != current?.name)
                  Text('现名 ${current!.name}', style: type(12, color: subtle)),
              ],
            ),
          ),
          if (session.view?.hasDevice() == true)
            IconButton(
              onPressed: () => showDevices(context, session),
              tooltip: '查看设备',
              icon: Icon(LucideIcons.chevronRight, size: 17),
            ),
        ],
      ),
    );
  }
}
