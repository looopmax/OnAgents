import 'dart:math';
import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

Future<void> openArchives(BuildContext context, ConversationClient client) =>
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => _Archives(client)));

class _Archives extends StatefulWidget {
  const _Archives(this.client);
  final ConversationClient client;
  @override
  State<_Archives> createState() => _ArchiveState();
}

class _ArchiveState extends State<_Archives> with WidgetsBindingObserver {
  bool busy = false, contacting = false;
  String error = '', code = '', id = '';
  int offset = 0, visibility = 0;
  List<String> restored = [];
  ArchiveResult? page;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    code = '';
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      visibility++;
      setState(() {
        code = '';
        page = null;
      });
    }
  }

  Future<ArchiveResult> request(ArchiveControl op) async {
    final visible = visibility;
    setState(() => contacting = true);
    try {
      final r = await widget.client.transport.request(
        Command(
          version: protocolVersion,
          commandId: widget.client.newId(),
          operation: Operation.ACCOUNT_BACKUP,
          archive: op..owner = widget.client.owner,
        ),
      );
      if (!mounted || visibility != visible) throw ChatFailure('档案已锁定，请重新打开。');
      if (r.version != protocolVersion ||
          r.error.isNotEmpty ||
          !r.hasArchive()) {
        throw ChatFailure(r.error.isEmpty ? '本机服务尚未支持备份。' : r.error);
      }
      return r.archive;
    } finally {
      if (mounted) setState(() => contacting = false);
    }
  }

  Future<void> guarded(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      await action();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is ChatFailure ? e.message : '未能完成备份操作，请检查连接和文件权限。';
          page = null;
          code = '';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> refresh() async {
    await guarded(() async {
      final result = await request(
        ArchiveControl(action: ArchiveAction.ARCHIVE_LIST),
      );
      if (mounted) setState(() => restored = result.restoredIds.toList());
    });
  }

  Future<(String, bool)?> prompt({
    required bool generate,
    required String title,
    ArchiveResult? source,
  }) async {
    final r = Random.secure();
    final fresh = generate
        ? List.generate(
            32,
            (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join()
        : '';
    var value = '', saved = false, lost = false;
    return showDialog<(String, bool)>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (generate) ...[
                  const Text('请将恢复码与备份文件分开保存。丢失恢复码后无法打开档案。'),
                  const SizedBox(height: 12),
                  SelectableText(fresh),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('已单独保存新的恢复码'),
                    value: saved,
                    onChanged: (b) => update(() => saved = b ?? false),
                  ),
                ] else
                  TextField(
                    autofocus: true,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    maxLength: 64,
                    decoration: const InputDecoration(labelText: '64 位恢复码'),
                    onChanged: (v) => update(() => value = v.trim()),
                  ),
                if (source?.canRetireOrigin == true)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: lost,
                    title: const Text('原设备已遗失，同时撤销原登录和设备注册'),
                    subtitle: Text(
                      '来源设备 ${source?.originDevice}。撤销仅针对登记的登录和证书。已保存的内容仍会保留，手动配对需逐台处理。',
                    ),
                    onChanged: (b) => update(() => lost = b ?? false),
                  ),
                if (source != null && !lost)
                  Text(
                    source.canRetireOrigin
                        ? '未勾选时仅更换恢复码。此档案将登记到本机，之后无法再用它补撤原设备的登录。'
                        : '此档案当前无法撤销来源设备的登录。本次仅更换恢复码，并将档案登记到本机。',
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed:
                  (generate
                      ? saved
                      : RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(value))
                  ? () =>
                        Navigator.pop(context, (generate ? fresh : value, lost))
                  : null,
              child: const Text('确认'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> create() => guarded(() async {
    final path = await chooseArchiveDestination();
    if (path == null || !mounted) return;
    final input = await prompt(generate: true, title: '保存本次备份的恢复码');
    if (input == null || !mounted) return;
    final r = await request(
      ArchiveControl(
        action: ArchiveAction.ARCHIVE_CREATE,
        path: path,
        recoveryCode: input.$1,
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('已导出 ${r.total} 条档案记录。')));
    }
  });
  Future<void> open(String? previous) => guarded(() async {
    final path = previous == null ? await chooseArchiveSource() : null;
    if ((previous == null && path == null) || !mounted) return;
    final input = await prompt(
      generate: false,
      title: previous == null ? '恢复为本机只读档案' : '打开只读档案',
    );
    if (input == null || !mounted) return;
    final r = await request(
      ArchiveControl(
        action: previous == null
            ? ArchiveAction.ARCHIVE_RESTORE
            : ArchiveAction.ARCHIVE_READ,
        archiveId: previous,
        path: path,
        recoveryCode: input.$1,
      ),
    );
    if (!mounted) return;
    setState(() {
      page = r;
      id = r.archiveId;
      code = input.$1;
      offset = 0;
      if (!restored.contains(id)) restored = [...restored, id];
    });
  });
  Future<void> move(int n) => guarded(() async {
    final r = await request(
      ArchiveControl(
        action: ArchiveAction.ARCHIVE_READ,
        archiveId: id,
        recoveryCode: code,
        offset: n,
      ),
    );
    if (mounted) {
      setState(() {
        page = r;
        offset = n;
      });
    }
  });
  Future<void> rotate() => guarded(() async {
    final input = await prompt(
      generate: true,
      title: '更换此档案的恢复码',
      source: page,
    );
    if (input == null || !mounted) return;
    await request(
      ArchiveControl(
        action: ArchiveAction.ARCHIVE_ROTATE,
        archiveId: id,
        recoveryCode: code,
        newCode: input.$1,
        retireOrigin: input.$2,
      ),
    );
    if (mounted) {
      setState(() {
        page = null;
        code = '';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            input.$2
                ? '恢复码已更换，已撤销原登录和设备注册。再次查看需使用新码。'
                : '仅更换了恢复码，未执行撤销。再次查看需使用新码。',
          ),
        ),
      );
    }
  });
  @override
  Widget build(BuildContext context) {
    final data = page;
    return Scaffold(
      appBar: AppBar(title: const Text('备份与恢复')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (contacting) const LinearProgressIndicator(),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (data == null) ...[
                  const Text(
                    '加密文件包含当前账号已发布的消息、会话成员和可定位的成果版本。未发送草稿、设备身份、授权及待执行任务保留在原设备。',
                  ),
                  const SizedBox(height: 12),
                  const Text('恢复需要同账号在线授权和单独保存的恢复码。账号服务仅保存封装后的备份密钥。'),
                  ListTile(
                    leading: const Icon(Icons.file_upload_outlined),
                    title: const Text('导出加密备份'),
                    onTap: busy ? null : create,
                  ),
                  ListTile(
                    leading: const Icon(Icons.file_download_outlined),
                    title: const Text('从文件恢复'),
                    onTap: busy ? null : () => open(null),
                  ),
                  if (restored.isNotEmpty) const Divider(),
                  for (final entry in restored)
                    ListTile(
                      title: const Text('已恢复的只读档案'),
                      subtitle: Text(entry),
                      onTap: busy ? null : () => open(entry),
                    ),
                ] else ...[
                  Text(
                    '只读档案 · ${data.total} 条记录',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  SelectableText(id),
                  Wrap(
                    spacing: 12,
                    children: [
                      TextButton(
                        onPressed: busy ? null : rotate,
                        child: const Text('更换恢复码'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                code = '';
                                page = null;
                              }),
                        child: const Text('关闭档案'),
                      ),
                    ],
                  ),
                  for (final entry in data.entries)
                    ListTile(
                      title: Text(switch (entry.kind) {
                        'member' => '成员 · ${entry.title}',
                        'thread' => '会话 · ${entry.title}',
                        _ => entry.title.isEmpty ? '我' : entry.title,
                      }),
                      subtitle: SelectableText(
                        [
                          entry.thread,
                          if (entry.member.isNotEmpty) entry.member,
                          if (entry.sequence != 0) '消息 #${entry.sequence}',
                          if (entry.goalId.isNotEmpty)
                            '成果 ${entry.goalId} · 第 ${entry.version} 版',
                          if (entry.body.isNotEmpty) entry.body,
                        ].join('\n'),
                      ),
                    ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: busy || offset == 0
                            ? null
                            : () => move(offset - 12),
                        child: const Text('上一页'),
                      ),
                      TextButton(
                        onPressed: busy || offset + 12 >= data.total
                            ? null
                            : () => move(offset + 12),
                        child: const Text('下一页'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
