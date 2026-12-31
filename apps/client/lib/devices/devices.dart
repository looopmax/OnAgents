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
}) => panel<void>(
  context,
  '我的设备',
  _Devices(session, workspace: workspace),
  width: 618,
);

/// Remember exactly which profile was displayed when editing. A refresh may
/// update the session while the name is being typed.
class _Devices extends StatefulWidget {
  const _Devices(this.session, {this.workspace});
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

  Widget _profile(Snapshot view) {
    final d = view.device;
    final live = session.online;
    final busy =
        view.busyTask != 0 || view.hosts.collaboration.activeId.isNotEmpty;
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
        color: const Color(0xfff1f7ef),
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.all(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              DeviceArt(
                shapeFor(d.platform),
                size: MediaQuery.sizeOf(context).width < 500 ? 58 : 94,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 5,
                      children: [
                        Text(d.name, style: type(18, weight: FontWeight.w700)),
                        Label('本机', bg: Colors.white),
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
              decoration: const InputDecoration(
                labelText: '设备名称',
                filled: true,
                fillColor: Colors.white,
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
          const SizedBox(height: 15),
          Divider(color: Color(0xffd6e4d9)),
          const SizedBox(height: 13),
          Wrap(
            spacing: 16,
            runSpacing: 7,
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
              if (live && session.supportsInference)
                Text(
                  busy ? '任务 #${view.busyTask} · $model' : model,
                  style: type(13, color: body),
                ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            session.embedded
                ? '工作台数据仅保存在此设备的应用目录。'
                : '本机运行任务，保存会话和成果。原始资料留在这台设备上。',
            style: type(13, color: subtle, height: 1.55),
          ),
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
          if (widget.workspace != null) ...[
            const SizedBox(height: 12),
            Material(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: const ValueKey('devices-open-topology'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        DeviceTopologyPage(state: widget.workspace!),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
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
                              '连接拓扑与可达性',
                              style: type(14, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '查看设备连接关系，检查设备或 Coordinator 可达性',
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
