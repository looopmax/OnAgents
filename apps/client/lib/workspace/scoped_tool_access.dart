import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show
        chooseScopedToolFile,
        chooseScopedToolDirectory,
        scopedFileBookmark,
        scopedDirectoryBookmark;

/// Compact, local-only approval surface. A selected file path is handed to the
/// harness for inspection; this widget never opens it.
class ScopedToolAccessButton extends StatelessWidget {
  const ScopedToolAccessButton({
    super.key,
    required this.client,
    this.onAttachReceipt,
    this.expanded = false,
  });
  final bool expanded;
  final ScopedToolClient client;
  final ValueChanged<AccessReceipt>? onAttachReceipt;

  @override
  Widget build(BuildContext context) {
    void open() => showDialog<void>(
      context: context,
      builder: (_) => ScopedToolAccessDialog(
        client: client,
        onAttachReceipt: onAttachReceipt,
      ),
    );
    if (expanded) {
      return Tooltip(
        message: '本机文件与工具',
        child: TextButton.icon(
          onPressed: open,
          icon: const Icon(LucideIcons.layers, size: 15),
          label: const Text('资料与工具'),
        ),
      );
    }
    return IconButton(
      tooltip: '本机文件与工具',
      icon: const Icon(Icons.attach_file, size: 19),
      onPressed: open,
    );
  }
}

class ScopedToolAccessDialog extends StatefulWidget {
  const ScopedToolAccessDialog({
    super.key,
    required this.client,
    this.onAttachReceipt,
  });
  final ScopedToolClient client;
  final ValueChanged<AccessReceipt>? onAttachReceipt;

  @override
  State<ScopedToolAccessDialog> createState() => _ScopedToolAccessDialogState();
}

class _ScopedToolAccessDialogState extends State<ScopedToolAccessDialog> {
  final _target = TextEditingController();
  final _text = TextEditingController();
  final _directory = TextEditingController();
  List<int> _bookmark = const [];
  bool _singleFile = false;
  int _scope = 0;
  AccessKind _kind = AccessKind.ACCESS_READ;
  int _seconds = 0;
  bool _busy = false;
  String _message = '';
  List<AccessReceipt> _items = [];
  String _receipt = '', _mediaType = '';
  List<int> _content = [];
  Timer? _poll;
  Timer? _clearPreview;
  ScopedToolClient get client => widget.client;

  @override
  void didUpdateWidget(covariant ScopedToolAccessDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client.owner != widget.client.owner ||
        oldWidget.client.agentId != widget.client.agentId ||
        oldWidget.client.taskId != widget.client.taskId ||
        oldWidget.client.revision != widget.client.revision) {
      _scope++;
      _busy = false;
      _clearSensitive();
      _target.clear();
      _directory.clear();
      _text.clear();
      _message = '';
      _items = [];
      _receipt = '';
      unawaited(_list());
    }
  }

  void _clearSensitive() {
    _poll?.cancel();
    _clearPreview?.cancel();
    _bookmark = const [];
    _singleFile = false;
    _content.clear();
    _mediaType = '';
  }

  @override
  void initState() {
    super.initState();
    unawaited(_list());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _clearPreview?.cancel();
    _target.dispose();
    _text.dispose();
    _directory.dispose();
    _content.clear();
    super.dispose();
  }

  Future<void> _run(
    Future<ToolAccessReply> Function() action, {
    bool preparing = false,
  }) async {
    if (_busy) return;
    final scope = _scope;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final reply = await action();
      if (!mounted || scope != _scope) return;
      final hasPreview = reply.mediaType.isNotEmpty;
      setState(() {
        _items = reply.items;
        if (reply.receipt.isNotEmpty) {
          _receipt = reply.receipt;
        } else if ((preparing || _receipt.isEmpty) && reply.items.isNotEmpty) {
          _receipt = reply.items.first.id;
        }
        if (reply.mediaType.isNotEmpty) {
          _mediaType = reply.mediaType;
          _content = List<int>.of(reply.content);
          _clearPreview?.cancel();
          final expiry = _active?.expires ?? 0;
          final remaining =
              expiry - DateTime.now().millisecondsSinceEpoch ~/ 1000;
          if (expiry > 0 && remaining > 0) {
            _clearPreview = Timer(Duration(seconds: remaining), () {
              if (mounted) {
                setState(() {
                  _content.clear();
                  _mediaType = '';
                });
              }
            });
          }
        }
        if (!hasPreview &&
            _active != null &&
            [
              AccessPhase.ACCESS_EXPIRED,
              AccessPhase.ACCESS_REVOKED,
              AccessPhase.ACCESS_CONSUMED,
            ].contains(_active!.phase)) {
          _content.clear();
          _mediaType = '';
        }
      });
    } catch (e) {
      if (!mounted || scope != _scope) return;
      setState(() {
        _clearSensitive();
        _message = e is ScopedToolFailure ? e.message : '操作未完成，请重新选择目标后重试。';
      });
    } finally {
      if (mounted && scope == _scope) setState(() => _busy = false);
    }
  }

  Future<void> _list() => _run(client.list);

  AccessReceipt? get _active =>
      _items.where((r) => r.id == _receipt).firstOrNull;
  bool get _readOperation =>
      _active != null &&
      [
        AccessKind.ACCESS_READ,
        AccessKind.ACCESS_COUNT,
        AccessKind.ACCESS_SORT,
        AccessKind.ACCESS_WEB,
      ].contains(_active!.kind);
  bool get _canCancelRead {
    final active = _active;
    if (active == null || active.phase != AccessPhase.ACCESS_RUNNING) {
      return false;
    }
    return switch (active.kind) {
      AccessKind.ACCESS_READ => active.seconds == 0 || active.seconds == 300,
      AccessKind.ACCESS_COUNT ||
      AccessKind.ACCESS_SORT ||
      AccessKind.ACCESS_WEB => active.seconds == 0,
      _ => false,
    };
  }

  void _watch(String id) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 900), (_) async {
      if (!mounted || _receipt != id || _busy) return;
      final scope = _scope;
      await _run(() => client.list(id));
      if (!mounted || scope != _scope || _receipt != id) return;
      final phase = _active?.phase;
      if (phase != AccessPhase.ACCESS_RUNNING &&
          phase != AccessPhase.ACCESS_PENDING) {
        _poll?.cancel();
      }
    });
  }

  Future<void> _choose({required bool file}) async {
    final scope = _scope;
    setState(() {
      _busy = true;
      _message = '';
      _clearSensitive();
      _target.clear();
      _directory.clear();
    });
    try {
      final path = await (file
          ? chooseScopedToolFile()
          : chooseScopedToolDirectory());
      if (!mounted || scope != _scope) return;
      if (path == null || path.isEmpty) {
        setState(() => _message = '已取消选择。');
        return;
      }
      final bookmark = await (file
          ? scopedFileBookmark(path)
          : scopedDirectoryBookmark(path));
      if (!mounted || scope != _scope) return;
      setState(() {
        _singleFile = file;
        _bookmark = bookmark;
        if (file) {
          final i = path.lastIndexOf(path.contains('/') ? '/' : r'\');
          _directory.text = i < 0 ? '' : path.substring(0, i == 0 ? 1 : i);
          _target.text = path.substring(i + 1);
        } else {
          _directory.text = path;
        }
      });
    } catch (_) {
      if (mounted && scope == _scope) {
        setState(() => _message = '未能取得访问权限，请重新选择文件或目录。');
      }
    } finally {
      if (mounted && scope == _scope) setState(() => _busy = false);
    }
  }

  bool get _canPickFile => const {
    AccessKind.ACCESS_READ,
    AccessKind.ACCESS_COUNT,
    AccessKind.ACCESS_SORT,
  }.contains(_kind);

  Future<void> _prepare() async {
    final target = _singleFile ? _target.text : _target.text.trim();
    if (_kind == AccessKind.ACCESS_REMOVE &&
        (target.contains('/') ||
            target.contains(r'\') ||
            target == '.' ||
            target == '..')) {
      setState(() => _message = '请先选择目录，再输入其中的文件名。');
      return;
    }
    final uri = _kind == AccessKind.ACCESS_WEB ? Uri.tryParse(target) : null;
    if (target.isEmpty) {
      setState(() => _message = '先选择文件或输入目标。');
      return;
    }
    if (_kind == AccessKind.ACCESS_WEB &&
        (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.hasQuery ||
            uri.hasFragment ||
            uri.userInfo.isNotEmpty ||
            (uri.port != 443 && uri.hasPort))) {
      setState(() => _message = '仅支持公开 HTTPS 地址，不能带查询参数或锚点。');
      return;
    }
    await _run(
      () => client.prepare(
        kind: _kind,
        directory: _kind == AccessKind.ACCESS_WEB ? '' : _directory.text,
        target: target,
        text: _kind == AccessKind.ACCESS_WRITE ? _text.text : '',
        seconds: _kind == AccessKind.ACCESS_READ ? _seconds : 0,
        directoryBookmark: _singleFile || _kind == AccessKind.ACCESS_WEB
            ? const []
            : _bookmark,
        fileBookmark: _singleFile && _canPickFile ? _bookmark : const [],
      ),
      preparing: true,
    );
  }

  String _phase(AccessPhase p) => switch (p) {
    AccessPhase.ACCESS_PENDING => '待确认',
    AccessPhase.ACCESS_RUNNING => '执行中',
    AccessPhase.ACCESS_READY => '已完成',
    AccessPhase.ACCESS_REFUSED => '已拒绝',
    AccessPhase.ACCESS_CANCELLED => '已取消',
    AccessPhase.ACCESS_REVOKED => '已撤权',
    AccessPhase.ACCESS_EXPIRED => '已过期',
    AccessPhase.ACCESS_FAILED => '失败',
    AccessPhase.ACCESS_INTERRUPTED => '结果待核对',
    AccessPhase.ACCESS_RECONCILED => '已核对',
    AccessPhase.ACCESS_CONSUMED => '已使用',
    _ => '未知状态',
  };

  String _expiry(AccessReceipt receipt) {
    if (receipt.expires == 0) return '已完成';
    final time = DateTime.fromMillisecondsSinceEpoch(receipt.expires * 1000);
    String two(int value) => value.toString().padLeft(2, '0');
    final duration = receipt.seconds == 300 ? '临时只读 5 分钟' : '单次操作';
    return '$duration · ${two(time.hour)}:${two(time.minute)}:${two(time.second)} 到期';
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final revealable =
        active != null &&
        _readOperation &&
        [
          AccessPhase.ACCESS_READY,
          AccessPhase.ACCESS_EXPIRED,
          AccessPhase.ACCESS_REVOKED,
        ].contains(active.phase);
    return AlertDialog(
      title: const Text('本机文件与工具'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('每次操作都需要确认。内容只在你选择预览后显示。'),
              const SizedBox(height: 12),
              DropdownButtonFormField<AccessKind>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: '操作'),
                items: const [
                  DropdownMenuItem(
                    value: AccessKind.ACCESS_READ,
                    child: Text('预览文件'),
                  ),
                  DropdownMenuItem(
                    value: AccessKind.ACCESS_WRITE,
                    child: Text('写入文本'),
                  ),
                  DropdownMenuItem(
                    value: AccessKind.ACCESS_REMOVE,
                    child: Text('删除文件'),
                  ),
                  DropdownMenuItem(
                    value: AccessKind.ACCESS_COUNT,
                    child: Text('统计行数'),
                  ),
                  DropdownMenuItem(
                    value: AccessKind.ACCESS_SORT,
                    child: Text('排序文本'),
                  ),
                  DropdownMenuItem(
                    value: AccessKind.ACCESS_WEB,
                    child: Text('读取公开网页'),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                        _kind = v ?? _kind;
                        _target.clear();
                        _directory.clear();
                        _text.clear();
                        _message = '';
                        _clearSensitive();
                      }),
              ),
              if (_kind == AccessKind.ACCESS_READ)
                DropdownButtonFormField<int>(
                  initialValue: _seconds,
                  decoration: const InputDecoration(labelText: '授权时长'),
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('单次预览')),
                    DropdownMenuItem(value: 300, child: Text('临时只读 · 5 分钟')),
                  ],
                  onChanged: _busy
                      ? null
                      : (v) => setState(() {
                          _seconds = v ?? 0;
                          _clearSensitive();
                        }),
                ),
              if (_kind != AccessKind.ACCESS_WEB) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _directory,
                        enabled: !_busy,
                        onChanged: (_) => setState(() {
                          _clearSensitive();
                          _message = _directory.text.isEmpty
                              ? ''
                              : '目录已更改，如需授权请重新选择目录。';
                        }),
                        decoration: const InputDecoration(
                          labelText: '目录（留空为个人工作目录）',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: '选择目录',
                      onPressed: _busy ? null : () => _choose(file: false),
                      icon: const Icon(Icons.folder_open),
                    ),
                  ],
                ),
              ],
              TextField(
                controller: _target,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: _kind == AccessKind.ACCESS_WEB
                      ? 'HTTPS 地址'
                      : _kind == AccessKind.ACCESS_REMOVE
                      ? '待删除的文件名'
                      : '文件或目标',
                ),
                onChanged: (_) {
                  if (_singleFile) {
                    setState(() {
                      _clearSensitive();
                      _message = '文件名已更改，请重新选择文件或目录。';
                    });
                  }
                },
              ),
              if (_canPickFile)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : () => _choose(file: true),
                    icon: const Icon(Icons.attach_file),
                    label: const Text('从设备选择文件'),
                  ),
                ),
              if (_kind == AccessKind.ACCESS_WRITE)
                TextField(
                  controller: _text,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: '写入内容（.txt 或 .md）',
                  ),
                ),
              if (_message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (active != null) ...[
                const Divider(height: 22),
                Semantics(
                  container: true,
                  liveRegion: true,
                  label: '操作回执 ${_phase(active.phase)}',
                ),
                Text(
                  '${active.actor} · ${active.location} · ${_phase(active.phase)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  '影响：${active.impact} · 接收方：${active.recipient} · 字节：${active.bytes} · 超时：${active.timeoutSeconds}s',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Text(
                  _expiry(active),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                SelectableText(active.target),
                if (active.command.isNotEmpty)
                  Text(
                    active.command,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (active.recovery.isNotEmpty)
                  Text(
                    active.recovery,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                if (active.issue.isNotEmpty)
                  Text(
                    active.issue,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    if (active.phase == AccessPhase.ACCESS_PENDING) ...[
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : () {
                                _run(() => client.allow(active.id));
                                _watch(active.id);
                              },
                        child: Text(
                          active.kind == AccessKind.ACCESS_READ &&
                                  active.seconds == 300
                              ? '允许只读 5 分钟'
                              : '允许一次',
                        ),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() => client.refuse(active.id)),
                        child: const Text('拒绝'),
                      ),
                    ],
                    if (_canCancelRead)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () {
                                _poll?.cancel();
                                _run(() => client.cancel(active.id));
                              },
                        child: const Text('取消读取'),
                      ),
                    if (active.phase == AccessPhase.ACCESS_INTERRUPTED)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() => client.acknowledge(active.id)),
                        child: const Text('核对结果'),
                      ),
                    if (revealable)
                      FilledButton.tonal(
                        onPressed: _busy
                            ? null
                            : () => _run(() => client.reveal(active.id)),
                        child: const Text('显示预览'),
                      ),
                    if (active.phase == AccessPhase.ACCESS_READY &&
                        !_readOperation)
                      const Chip(label: Text('操作已完成')),
                    if (active.phase == AccessPhase.ACCESS_READY &&
                        _readOperation)
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(() => client.revoke(active.id)),
                        child: const Text('撤销访问'),
                      ),
                    if (active.phase == AccessPhase.ACCESS_READY &&
                        _readOperation &&
                        active.expires >
                            DateTime.now().millisecondsSinceEpoch ~/ 1000 &&
                        widget.onAttachReceipt != null)
                      OutlinedButton.icon(
                        onPressed: () => widget.onAttachReceipt!(active),
                        icon: const Icon(Icons.share_outlined, size: 17),
                        label: const Text('共享此结果'),
                      ),
                  ],
                ),
              ],
              if (_items.isNotEmpty) ...[
                const SizedBox(height: 6),
                for (final item in _items.take(24))
                  ListTile(
                    dense: true,
                    selected: item.id == _receipt,
                    title: Text(
                      item.target,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text('${item.actor} · ${_phase(item.phase)}'),
                    onTap: () => setState(() {
                      _receipt = item.id;
                      _content.clear();
                      _mediaType = '';
                    }),
                  ),
              ],
              if (_content.isNotEmpty) ...[
                const Divider(),
                Text(
                  '预览 · $_mediaType',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                if (_mediaType.startsWith('text/'))
                  SelectableText(
                    utf8.decode(_content, allowMalformed: true),
                    maxLines: 12,
                  ),
                if (_mediaType == 'image/png' || _mediaType == 'image/jpeg')
                  Image.memory(
                    Uint8List.fromList(_content),
                    fit: BoxFit.contain,
                    height: 220,
                  ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _list,
                child: const Text('刷新最近 24 条'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: _busy ? null : _prepare,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('准备操作'),
        ),
      ],
    );
  }
}
