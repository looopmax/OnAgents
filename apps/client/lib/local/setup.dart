import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'prompts.dart';

Future<void> editMember(BuildContext context, LocalSession session) async {
  final current = session.view!.hasMember() ? session.view!.member : null;
  var avatar = current?.avatar ?? 0;
  var name = current?.name ?? defaultMemberName;
  var instructions = current?.instructions ?? defaultMemberInstructions;
  final result = await panel<Member>(
    context,
    current == null ? '创建本机成员' : '编辑本机成员',
    StatefulBuilder(
      builder: (context, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FormBlock(
            '头像',
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                for (var i = 0; i < 5; i++)
                  Semantics(
                    button: true,
                    selected: avatar == i,
                    label: '头像 ${i + 1}',
                    child: InkWell(
                      onTap: () => update(() => avatar = i),
                      customBorder: const CircleBorder(),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: 2,
                            color: i == avatar ? accent : Colors.transparent,
                          ),
                        ),
                        child: Avatar(i, size: 43),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          FormBlock(
            '名字',
            TextFormField(
              initialValue: name,
              maxLength: 24,
              onChanged: (v) => update(() => name = v),
              decoration: const InputDecoration(counterText: ''),
            ),
          ),
          FormBlock(
            '职责与写作习惯',
            TextFormField(
              initialValue: instructions,
              maxLength: 800,
              minLines: 3,
              maxLines: 6,
              onChanged: (v) => update(() => instructions = v),
            ),
          ),
          if (current != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                session.view!.hosts.collaboration.local.any(
                      (a) => a.slot == 'primary' && a.address.isNotEmpty,
                    )
                    ? '修改后，这位智能体将不再对配对设备开放，未完成的配对任务会失效。'
                    : '修改只对新任务生效。',
                style: type(13, color: subtle),
              ),
            ),
          FilledButton(
            onPressed: name.trim().isEmpty || instructions.trim().isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    Member(
                      name: name.trim(),
                      instructions: instructions.trim(),
                      avatar: avatar,
                    ),
                  ),
            child: Text(current == null ? '创建成员' : '保存修改'),
          ),
        ],
      ),
    ),
  );
  if (result != null && context.mounted) {
    await session.submit(Operation.SAVE_MEMBER, member: result);
  }
}

String modelStatus(Model model) => switch (model.stage) {
  InstallStage.READY => '可离线使用',
  InstallStage.DOWNLOADING => '下载中',
  InstallStage.COPYING => '正在导入',
  InstallStage.VERIFYING => '核对文件摘要',
  InstallStage.TESTING => '正在测试中文问答',
  _ => model.received > 0 ? '下载已暂停' : '未安装',
};

Future<void> modelSettings(BuildContext context, LocalSession session) =>
    panel<void>(
      context,
      '本地模型',
      StreamBuilder<void>(
        stream: session.changes,
        builder: (context, _) => _ModelSettings(session),
      ),
      width: 525,
    );

class _ModelSettings extends StatelessWidget {
  const _ModelSettings(this.session);
  final LocalSession session;

  Future<void> _import(BuildContext context) async {
    try {
      final file = await chooseModel();
      if (file == null || !context.mounted) return;
      final bookmark = await scopedFileBookmark(file);
      if (!context.mounted) return;
      await session.submit(
        Operation.IMPORT_MODEL,
        text: file,
        modelBookmark: bookmark,
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未能取得模型文件的访问权限，请重新选择 GGUF 文件。')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = session.view!.hasLocalModel()
        ? session.view!.localModel
        : session.view!.model;
    final activity = session.view!.activityId;
    final ready = model.stage == InstallStage.READY;
    final active = session.installing;
    final transfer =
        model.stage == InstallStage.DOWNLOADING ||
        model.stage == InstallStage.COPYING;
    final canInstall =
        session.online && !session.sending && !session.working && model.engine;
    final progress = model.size == 0 ? 0.0 : model.received / model.size;
    final resume = !ready && model.received > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 8,
          children: [
            Text(model.name, style: type(18, weight: FontWeight.w700)),
            Label(
              modelStatus(model),
              dot: true,
              fg: ready ? accent : body,
              bg: ready ? tint : surface,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${(model.size / 1048576).toStringAsFixed(1)} MiB  ·  GGUF  ·  中文指令模型',
          style: type(14, color: subtle),
        ),
        const SizedBox(height: 20),
        DecoratedBox(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '可用磁盘 ${model.diskMib} MiB  ·  可用内存 ${model.memoryMib} MiB',
                  style: type(13, weight: FontWeight.w600),
                ),
                const SizedBox(height: 5),
                Text(
                  '启动至少需要 ${model.requiredMemoryMib} MiB 可用内存。',
                  style: type(13, color: subtle),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '从 Docker Hub 的 ai/qwen3 获取，量化包来自 Unsloth。也可离线导入同一文件。下载时只请求模型资源，任务与资料留在这台电脑。',
          style: type(13, color: body, height: 1.65),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () async {
              final license = await rootBundle.loadString(
                'assets/licenses/Apache-2.0.txt',
              );
              if (context.mounted) {
                await panel<void>(
                  context,
                  'Apache License 2.0',
                  SelectableText(license, style: type(13)),
                  width: 640,
                );
              }
            },
            child: const Text('查看 Apache 2.0 许可'),
          ),
        ),
        ExpansionTile(
          title: Text('文件名与 SHA-256', style: type(13, color: subtle)),
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          collapsedShape: const Border(),
          children: [
            SelectableText(
              '${model.fileName}\n${model.sha256}',
              style: type(13, color: body),
            ),
          ],
        ),
        if (active || resume) ...[
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: transfer || !active ? progress : null,
            minHeight: 6,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 8),
          Text(
            transfer || !active
                ? '${(progress * 100).toStringAsFixed(1)}%  ·  ${(model.received / 1048576).toStringAsFixed(1)} MiB'
                : modelStatus(model),
            style: type(13, color: subtle),
          ),
        ],
        if (!model.engine || model.error.isNotEmpty || session.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              !model.engine && model.error.isEmpty
                  ? '此构建未包含推理组件。'
                  : session.error.isNotEmpty
                  ? session.error
                  : model.error,
              style: type(14, color: danger),
            ),
          ),
        const SizedBox(height: 18),
        if (active)
          OutlinedButton(
            onPressed: session.online && !session.sending
                ? () => session.submit(
                    Operation.CANCEL_INSTALL,
                    expectedActivity: activity,
                  )
                : null,
            child: Text(
              model.stage == InstallStage.DOWNLOADING ? '暂停下载' : '取消安装',
            ),
          )
        else if (ready)
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 12,
            runSpacing: 10,
            children: [
              TextButton(
                onPressed: canInstall ? () => _import(context) : null,
                child: const Text('重新导入'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.pop(context),
                icon: Icon(LucideIcons.check, size: 18),
                label: const Text('完成'),
              ),
            ],
          )
        else
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: canInstall ? () => _import(context) : null,
                icon: Icon(LucideIcons.folderOpen, size: 17),
                label: const Text('导入 GGUF'),
              ),
              FilledButton.icon(
                onPressed: canInstall
                    ? () => session.submit(Operation.DOWNLOAD_MODEL)
                    : null,
                icon: Icon(LucideIcons.download, size: 17),
                label: Text(resume ? '继续下载' : '下载模型'),
              ),
            ],
          ),
      ],
    );
  }
}

class LocalSetup extends StatelessWidget {
  const LocalSetup(this.session, {super.key});
  final LocalSession session;

  Future<void> _upgrade(BuildContext context) async {
    final yes = await confirm(
      context,
      '升级本机服务？',
      '将停止空闲的旧版服务，启动当前版本，并在本机备份原数据库。升级后的数据不能用旧版本打开。正在执行的工作不会被打断。',
      '确认升级',
    );
    if (context.mounted && yes) await session.connect(upgrade: true);
  }

  String _title(bool member) {
    if (session.connecting) return '正在准备工作台…';
    if (session.stopped) return '本机服务已停止';
    if (session.online) {
      if (member && !session.supportsModels) return '成员与小组';
      return '准备你的第一位成员';
    }
    if (session.embedded) return '连接本机工作台';
    return session.view != null ? '继续在本机工作' : '在这台电脑上开始协作';
  }

  String _description() {
    if (session.stopped) return '数据保留在此设备上。重新启动服务后即可继续。';
    if (session.embedded) {
      return '成员和小组保存在此设备上。切到后台时服务会暂停，回来后自动恢复。';
    }
    if (!session.online && session.view != null) {
      return '成员与历史成果保存在这台电脑。重新连接后即可查看最新状态。';
    }
    return '使用本地模型处理你选定的资料。关闭窗口后，正在进行的任务仍会继续。';
  }

  Widget _connection(BuildContext context) {
    final connecting = session.connecting;
    final upgrade = session.legacy;
    final restart =
        session.stopped || !session.embedded && session.view != null;
    return _Step(
      icon: session.embedded ? LucideIcons.smartphone : LucideIcons.monitor,
      title: '本机服务',
      detail: connecting
          ? '正在连接'
          : session.stopped
          ? '已停止'
          : upgrade
          ? '发现旧版本'
          : '尚未连接',
      done: false,
      action: connecting
          ? '连接中…'
          : upgrade
          ? '升级服务'
          : restart
          ? '重新启动'
          : '重试',
      tap: connecting
          ? null
          : upgrade
          ? () => _upgrade(context)
          : () => session.connect(restart: session.stopped),
    );
  }

  @override
  Widget build(BuildContext context) {
    final on = session.online;
    final member = session.view?.hasMember() == true;
    final model = session.view?.model;
    final compact = MediaQuery.sizeOf(context).width < 550;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(compact ? 16 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 634),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (MediaQuery.sizeOf(context).height >= 540 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 20) ...[
                Landscape(height: compact ? 120 : 192, radius: 20),
                const SizedBox(height: 24),
              ],
              Text(_title(member), style: type(27, weight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(_description(), style: type(15, color: subtle)),
              const SizedBox(height: 24),
              if (!on) _connection(context),
              if (!on && !session.embedded) Divider(),
              // A newly attached engine cannot inspect a stopped workspace.
              if (on || !session.embedded) ...[
                _Step(
                  icon: LucideIcons.bot,
                  title: member ? session.view!.member.name : '创建成员',
                  detail: member
                      ? '成员已保存'
                      : session.embedded
                      ? '取个名字，写下职责'
                      : '取个名字，写下它的职责与习惯',
                  done: member && session.supportsModels,
                  action: member ? '编辑成员' : '设置成员',
                  tap: on && (!member || !session.supportsModels)
                      ? () => editMember(context, session)
                      : null,
                ),
                Divider(),
              ],
              if (!session.supportsInference && on)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    '当前版本可管理成员、设备和小组，暂不支持模型推理。',
                    style: type(13, color: subtle, height: 1.6),
                  ),
                ),
              if (session.supportsModels && (on || !session.embedded))
                _Step(
                  icon: LucideIcons.cpu,
                  title: '本地模型',
                  detail: model != null
                      ? '${model.name}  ·  ${modelStatus(model)}'
                      : '下载或导入 Qwen3 中文模型',
                  done: model?.stage == InstallStage.READY,
                  action: session.installing ? '查看进度' : '选择模型',
                  tap: on && member && !session.ready
                      ? () => modelSettings(context, session)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.icon,
    required this.title,
    required this.detail,
    required this.done,
    required this.action,
    required this.tap,
  });
  final IconData icon;
  final String title, detail, action;
  final bool done;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final stacked =
          constraints.maxWidth < 360 ||
          MediaQuery.textScalerOf(context).scale(16) > 20;
      final button = FilledButton(onPressed: tap, child: Text(action));
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: done || tap != null ? tint : surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: done || tap != null ? accent : subtle),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: type(16, weight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(detail, style: type(13, color: subtle)),
                  if (stacked && !done && tap != null) ...[
                    const SizedBox(height: 12),
                    button,
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (done)
              Icon(LucideIcons.checkCircle2, color: teal)
            else if (tap != null && !stacked)
              button
            else if (tap == null)
              Icon(LucideIcons.lock, size: 16, color: muted),
          ],
        ),
      );
    },
  );
}
