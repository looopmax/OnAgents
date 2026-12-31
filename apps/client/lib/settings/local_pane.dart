import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../devices/devices.dart';
import '../local/setup.dart';
import 'widgets.dart';

class LocalServicePane extends StatelessWidget {
  const LocalServicePane({super.key, this.session, this.dataDirOverride});
  final LocalSession? session;
  final String? dataDirOverride;

  Future<void> _stop(BuildContext context, LocalSession session) async {
    final displayed = session.view!;
    final busy = displayed.busyTask;
    final action = session.installing
        ? '安装将中断，已下载的部分可以续传。'
        : busy != 0
        ? '正在生成的任务会中断，未完成的草稿不会保存。'
        : '停止后无法继续执行任务，历史成果将保留在这台电脑。';
    final yes = await confirm(
      context,
      '停止本机服务？',
      '$action\n\n关闭窗口不会停止服务；停止后重新打开客户端会再次启动 Host。',
      '停止服务',
    );
    if (yes && context.mounted) {
      await session.submit(
        Operation.STOP_HOST,
        expectedActivity: displayed.activityId,
      );
    }
  }

  Widget _body(BuildContext context, Snapshot? view) {
    final narrow = MediaQuery.sizeOf(context).width < 720;
    final live = view != null && session != null && session!.online;
    final dataDir = resolveHostDataDir(override: dataDirOverride);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 28, 18, narrow ? 16 : 28, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsPaneLead('查看本机 Host 运行状态、模型就绪情况与数据目录，并执行常用本机操作。'),
              SettingsCard(
                color: live ? const Color(0xfff2f8f3) : surface,
                borderColor: live ? const Color(0xffcfe2d4) : line,
                child: live
                    ? Row(
                        children: [
                          DeviceArt(shapeFor(view.device.platform), size: 78),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      view.device.name,
                                      style: type(18, weight: FontWeight.w700),
                                    ),
                                    const Label('本机', bg: Colors.white),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  '${view.device.platform} · ${view.device.architecture}',
                                  style: type(13, color: subtle),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Dot(teal),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        session!.ready
                                            ? 'Host 运行中 · 模型已就绪'
                                            : 'Host 运行中 · ${modelStatus(view.model)}',
                                        style: type(12.5, color: body),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              LucideIcons.server,
                              color: subtle,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '服务未连接',
                                  style: type(16, weight: FontWeight.w700),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '本机 Host 未连接或已停止。重新打开客户端会自动启动并连接 Host。',
                                  style: type(12.5, color: subtle, height: 1.5),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 16),
              SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.database,
                          size: 18,
                          color: accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '连接与数据',
                            style: type(15, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Divider(height: 1),
                    SettingsInfoRow(
                      '设备状态',
                      live
                          ? '${view.device.platform} · ${view.device.architecture} · 运行中'
                          : '未连接',
                    ),
                    SettingsInfoRow(
                      '本机模型',
                      live
                          ? (session!.ready
                                ? view.model.name
                                : modelStatus(view.model))
                          : '未知',
                    ),
                    SettingsInfoRow('账号同步', '在「账户登录」中配置 Supabase 会话'),
                    SettingsInfoRow(
                      '数据目录',
                      dataDir ?? '无法确定本机用户目录',
                      selectable: true,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.zap, size: 18, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '快捷操作',
                            style: type(15, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        OutlinedButton.icon(
                          onPressed: live
                              ? () => showDevices(context, session!)
                              : null,
                          icon: const Icon(
                            LucideIcons.monitorSmartphone,
                            size: 16,
                          ),
                          label: const Text('打开我的设备'),
                        ),
                        OutlinedButton.icon(
                          onPressed: live
                              ? () => modelSettings(context, session!)
                              : null,
                          icon: const Icon(LucideIcons.cpu, size: 16),
                          label: const Text('本地模型'),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: danger,
                            side: BorderSide(
                              color: danger.withValues(alpha: 0.35),
                            ),
                          ),
                          onPressed: live && !session!.sending
                              ? () => _stop(context, session!)
                              : null,
                          icon: const Icon(LucideIcons.power, size: 16),
                          label: const Text('停止本机服务'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = session;
    if (current == null) return _body(context, null);
    return StreamBuilder<void>(
      stream: current.changes,
      builder: (context, _) =>
          _body(context, current.online ? current.view : null),
    );
  }
}
