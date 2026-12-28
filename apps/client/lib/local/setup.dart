import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import '../design.dart';
import '../dialogs.dart' show FormBlock, panel, confirm;
import 'generated/local.pb.dart';
import 'prompts.dart';
import 'session.dart';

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
              child: Text('修改只对新任务生效。', style: type(13, color: subtle)),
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
      ListenableBuilder(
        listenable: session,
        builder: (context, _) => _ModelSettings(session),
      ),
      width: 525,
    );

class _ModelSettings extends StatelessWidget {
  const _ModelSettings(this.session);
  final LocalSession session;

  Future<void> _import(BuildContext context) async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'GGUF 模型', extensions: ['gguf']),
        ],
      );
      if (file != null && context.mounted) {
        await session.submit(Operation.IMPORT_MODEL, text: file.path);
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('无法打开文件选择器。')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = session.view!.model;
    final activity = session.view!.activityId;
    final ready = session.ready;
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
            borderRadius: BorderRadius.circular(12),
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
                icon: const Icon(LucideIcons.check, size: 18),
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
                icon: const Icon(LucideIcons.folderOpen, size: 17),
                label: const Text('导入 GGUF'),
              ),
              FilledButton.icon(
                onPressed: canInstall
                    ? () => session.submit(Operation.DOWNLOAD_MODEL)
                    : null,
                icon: const Icon(LucideIcons.download, size: 17),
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

  @override
  Widget build(BuildContext context) {
    final on = session.online;
    final previous = !on && session.view != null;
    final member = session.view?.hasMember() == true;
    final model = session.view?.model;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 634),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Landscape(height: 194, radius: 18),
              const SizedBox(height: 26),
              Text(
                session.connecting
                    ? '正在准备工作台…'
                    : on
                    ? '准备你的第一位成员'
                    : previous
                    ? '继续在本机工作'
                    : '在这台电脑上开始协作',
                style: type(27, weight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                previous
                    ? '成员与历史成果保存在这台电脑。重新连接后即可查看最新状态。'
                    : '使用本地模型处理你选定的资料。关闭窗口后，正在进行的任务仍会继续。',
                style: type(15, color: subtle),
              ),
              const SizedBox(height: 24),
              if (!on) ...[
                _Step(
                  icon: LucideIcons.monitor,
                  title: '本机服务',
                  detail: session.connecting
                      ? '正在连接'
                      : session.legacy
                      ? '发现旧版本'
                      : '尚未连接',
                  done: false,
                  action: session.connecting
                      ? '连接中…'
                      : session.legacy
                      ? '升级服务'
                      : previous
                      ? '重新启动'
                      : '重试',
                  tap: session.connecting
                      ? null
                      : session.legacy
                      ? () => _upgrade(context)
                      : session.connect,
                ),
                const Divider(),
              ],
              _Step(
                icon: LucideIcons.bot,
                title: member ? session.view!.member.name : '创建成员',
                detail: member ? '成员已保存' : '取个名字，写下它的职责与习惯',
                done: member,
                action: '设置成员',
                tap: on && !member ? () => editMember(context, session) : null,
              ),
              const Divider(),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: done || tap != null ? tint : surface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: done || tap != null ? accent : subtle),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: type(16, weight: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(detail, style: type(13, color: subtle)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (done)
          const Icon(LucideIcons.checkCircle2, color: teal)
        else if (tap != null)
          FilledButton(onPressed: tap, child: Text(action))
        else
          const Icon(LucideIcons.lock, size: 16, color: muted),
      ],
    ),
  );
}
