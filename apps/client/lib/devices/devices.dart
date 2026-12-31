import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show MobileTransport, NearbyMac;
import 'package:onagents_ui/onagents_ui.dart';

import 'host_space.dart';

Future<void> showDevices(BuildContext context, LocalSession session) =>
    panel<void>(context, '我的设备', _Devices(session), width: 618);

/// Remember exactly which profile was displayed when editing. A refresh may
/// update the session while the name is being typed.
class _Devices extends StatefulWidget {
  const _Devices(this.session);
  final LocalSession session;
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

  Future<void> _submit(
    Operation operation, {
    DeviceProfile? device,
    String? activity,
  }) async {
    if (session.sending) return;
    final ok = await session.submit(
      operation,
      device: device,
      expectedActivity: activity,
      text: operation == Operation.RENAME_DEVICE ? name.text.trim() : null,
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
                        const Label('本机', bg: Colors.white),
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
              if (editing == null && live && !view.hasDiscovery())
                IconButton(
                  tooltip: '修改设备名称',
                  icon: const Icon(LucideIcons.pencil, size: 16),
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
                      : () => _submit(Operation.RENAME_DEVICE, device: editing),
                  child: const Text('保存名称'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 15),
          const Divider(color: Color(0xffd6e4d9)),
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

  Widget _nearby(Snapshot view) {
    final active = view.hasDiscovery() && session.online;
    final state = view.discovery;
    final peers = state.nearby;
    final enabled = session.online && !session.sending && editing == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(
              active ? '附近设备 · ${peers.length}' : '附近设备',
              style: type(16, weight: FontWeight.w700),
            ),
            if (active) Label('剩余 ${state.secondsLeft} 秒', dot: true),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          !session.online
              ? '本机服务未连接，重新连接后可查看附近设备。'
              : active
              ? '在另一台电脑上打开 OnAgents，进入「我的设备」并开启发现。发现不代表已配对。'
              : '在可信局域网内相互发现。开启后将展示设备名、系统和临时标识，持续 2 分钟。不会共享会话或文件。',
          style: type(14, color: subtle, height: 1.58),
        ),
        if (active && peers.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 4),
            child: Row(
              children: [
                const Icon(LucideIcons.radio, size: 19, color: teal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('正在寻找其他开启发现的设备…', style: type(14, color: body)),
                ),
              ],
            ),
          ),
        if (active)
          for (final peer in peers) _PeerTile(peer, key: ValueKey(peer.token)),
        if (active && peers.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '附近的名称由对方提供，身份尚未验证。仅凭名称不能关联设备。',
              style: type(13, color: amber, height: 1.5),
            ),
          ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (active)
              OutlinedButton.icon(
                onPressed: enabled
                    ? () => _submit(
                        Operation.END_DISCOVERY,
                        activity: state.activityId,
                      )
                    : null,
                icon: const Icon(LucideIcons.radio, size: 17),
                label: const Text('关闭发现'),
              )
            else
              FilledButton.icon(
                onPressed: enabled
                    ? () => _submit(
                        Operation.DISCOVER_DEVICES,
                        device: view.device,
                      )
                    : null,
                icon: const Icon(LucideIcons.radioTower, size: 17),
                label: const Text('开启 2 分钟发现'),
              ),
            if (!view.hasHosts())
              TextButton.icon(
                onPressed: () => previewDevices(context),
                icon: const Icon(LucideIcons.monitorSmartphone, size: 17),
                label: const Text('查看多设备示例'),
              ),
          ],
        ),
      ],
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
          if (session.transport case MobileTransport(
            nearby: final NearbyMac route,
          ))
            _NearbyPanel(route),
          if (view.hasHosts()) ...[
            const SizedBox(height: 23),
            HostSpace(
              session: session,
              directory: view.hosts,
              enabled: session.online && !session.sending && editing == null,
            ),
            const SizedBox(height: 20),
            const Divider(),
          ],
          if (session.supportsDiscovery) ...[
            const SizedBox(height: 23),
            _nearby(view),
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

class _PeerTile extends StatelessWidget {
  const _PeerTile(this.peer, {super.key});
  final NearbyDevice peer;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    decoration: BoxDecoration(
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(14),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    child: Row(
      children: [
        DeviceArt(shapeFor(peer.platform), size: 54),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                peer.name,
                style: type(15, weight: FontWeight.w600),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 3),
              Text(peer.platform, style: type(13, color: subtle)),
            ],
          ),
        ),
        const SizedBox(width: 6),
        const Label('未配对', fg: amber, bg: Color(0xfffff1de)),
      ],
    ),
  );
}

/// A frozen fact, separate from today's online status or discovery list.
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
          const Icon(LucideIcons.monitor, size: 18, color: accent),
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
              icon: const Icon(LucideIcons.chevronRight, size: 17),
            ),
        ],
      ),
    );
  }
}

class _NearbyPanel extends StatelessWidget {
  const _NearbyPanel(this.route);
  final NearbyMac route;

  Future<void> _pair(
    BuildContext context,
    String service,
    AccountDevice device,
  ) async {
    final proceed = await confirm(
      context,
      '核对「${device.name}」的指纹',
      '在这台 Mac 的“我的设备”中核对本机指纹。只有指纹一致才继续。\n\n${device.hostId}',
      '连接这台 Mac',
    );
    if (proceed &&
        context.mounted &&
        route.peers[service]?.hostId == device.hostId) {
      route.choose(service);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: route.changes,
    builder: (context, _) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('附近的 Mac', style: type(16, weight: FontWeight.w600)),
            const SizedBox(height: 5),
            Text(
              route.status.isEmpty
                  ? '在同一 Wi-Fi 上查找同账号的 Mac。连接前将核对设备指纹。'
                  : route.status,
              style: type(13, color: route.verified ? teal : body, height: 1.5),
            ),
            if (route.active)
              for (final entry in route.peers.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.value.name,
                        style: type(15, weight: FontWeight.w600),
                      ),
                      SelectableText(
                        entry.value.hostId,
                        style: type(12, color: subtle),
                      ),
                      TextButton(
                        onPressed: () => _pair(context, entry.key, entry.value),
                        child: const Text('核对并连接'),
                      ),
                    ],
                  ),
                ),
            Wrap(
              children: [
                if (route.denied)
                  TextButton(
                    onPressed: route.settings,
                    child: const Text('打开设置'),
                  ),
                if (!route.active)
                  TextButton(
                    onPressed: route.browse,
                    child: Text(route.denied ? '重新检查' : '查找附近的 Mac'),
                  ),
                if (route.active)
                  TextButton(
                    onPressed: route.stop,
                    child: const Text('停止查找和直连'),
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}
