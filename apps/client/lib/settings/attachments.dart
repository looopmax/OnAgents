import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import '../workspace/devices.dart';

Future<void> offerAttachmentReceipt(
  BuildContext context,
  WorkspaceController state,
  ScopedToolClient source,
  AccessReceipt receipt,
) async {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (!state.directoryReady ||
      state.session.view?.capabilities.deviceAttachments != true ||
      receipt.phase != AccessPhase.ACCESS_READY ||
      receipt.expires <= now ||
      ![
        AccessKind.ACCESS_READ,
        AccessKind.ACCESS_COUNT,
        AccessKind.ACCESS_SORT,
        AccessKind.ACCESS_WEB,
      ].contains(receipt.kind)) {
    return;
  }
  final targets = state.accountDevices
      .where((d) => d.id != state.localDeviceId && d.reachable())
      .toList();
  if (targets.isEmpty) {
    _attachmentNotice(context, '没有可用的同账号目标设备。');
    return;
  }
  final peer = await panel<AccountDevice>(
    context,
    '选择接收设备',
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final device in targets)
          ListTile(
            dense: true,
            title: Text(device.name),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(device.platform)],
            ),
            trailing: const Icon(LucideIcons.chevronRight, size: 16),
            onTap: () => Navigator.pop(context, device),
          ),
      ],
    ),
  );
  if (peer == null || !context.mounted) return;
  final confirmed = await confirm(
    context,
    '共享给 ${peer.name}？',
    '身份指纹：${peer.hostId}\n\n通过同账号加密连接，只发送「${receipt.target}」的只读预览，最多 64 KiB。来源会按显示期限保留。接收端查看或复制后无法收回。',
    '共享只读附件',
  );
  if (!confirmed || !context.mounted) return;
  final current = state.accountDevices
      .where((d) => d.id == peer.id && d.hostId == peer.hostId)
      .firstOrNull;
  if (!state.directoryReady || current?.reachable() != true) {
    _attachmentNotice(context, '设备状态已变化，请刷新后重新确认。');
    return;
  }
  try {
    final result = await DeviceAttachments(
      state.session.transport,
      state.account.id,
      current!,
    ).offer(source, receipt.id);
    if (context.mounted) {
      _attachmentNotice(
        context,
        result.cards.isEmpty ? '附件已共享。' : '已共享给 ${peer.name}。',
      );
    }
  } catch (e) {
    if (context.mounted) _attachmentNotice(context, '共享失败：$e');
  }
}

void showDeviceAttachments(
  BuildContext context,
  WorkspaceController state,
  AccountDevice peer,
) {
  panel<void>(
    context,
    '来自 ${peer.name} 的附件',
    DeviceAttachmentsPanel(
      transport: state.session.transport,
      owner: state.account.id,
      peer: peer.deepCopy(),
      active: () =>
          state.online &&
          state.directoryReady &&
          state.accountDevices.any(
            (d) => d.id == peer.id && d.hostId == peer.hostId && d.reachable(),
          ),
      ownerState: state,
    ),
    width: 532,
  );
}

void _attachmentNotice(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

class DeviceAttachmentsPanel extends StatefulWidget {
  const DeviceAttachmentsPanel({
    super.key,
    required this.transport,
    required this.owner,
    required this.peer,
    this.active,
    this.ownerState,
  });

  final LocalTransport transport;
  final String owner;
  final AccountDevice peer;
  final bool Function()? active;
  final Listenable? ownerState;

  @override
  State<DeviceAttachmentsPanel> createState() => _DeviceAttachmentsPanelState();
}

class _DeviceAttachmentsPanelState extends State<DeviceAttachmentsPanel>
    with WidgetsBindingObserver {
  late DeviceAttachments _client;
  List<AttachmentCard> _cards = [];
  bool _outbox = false, _busy = false, _foreground = true;
  String _problem = '';
  String _opened = '';
  int _openedRevision = 0, _generation = 0;
  List<int> _content = [];
  String _mediaType = '';
  Timer? _refresh, _expiry;

  void _cancelCurrent() {
    ++_generation;
    setState(() {
      _busy = false;
      _clearPreview();
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.ownerState?.addListener(_ownerChanged);
    _client = DeviceAttachments(widget.transport, widget.owner, widget.peer);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant DeviceAttachmentsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.owner != widget.owner ||
        oldWidget.peer.id != widget.peer.id ||
        oldWidget.peer.hostId != widget.peer.hostId) {
      _clearPreview();
      _cards = [];
      _outbox = false;
      ++_generation;
      _client = DeviceAttachments(widget.transport, widget.owner, widget.peer);
      unawaited(_load());
    }
    if (oldWidget.ownerState != widget.ownerState) {
      oldWidget.ownerState?.removeListener(_ownerChanged);
      widget.ownerState?.addListener(_ownerChanged);
    }
  }

  void _ownerChanged() {
    if (!mounted || (widget.active?.call() ?? true)) return;
    ++_generation;
    setState(() {
      _clearPreview();
      _cards = [];
      _problem = '设备身份或连接已变化。';
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_load());
    } else {
      _foreground = false;
      ++_generation;
      if (mounted) {
        setState(() {
          _clearPreview();
          _cards = [];
        });
      } else {
        _clearPreview();
      }
    }
  }

  bool _active(int token) =>
      mounted &&
      token == _generation &&
      _foreground &&
      (widget.active?.call() ?? true);

  void _clearPreview() {
    _refresh?.cancel();
    _expiry?.cancel();
    _opened = '';
    _openedRevision = 0;
    _content.clear();
    _mediaType = '';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ownerState?.removeListener(_ownerChanged);
    ++_generation;
    _clearPreview();
    super.dispose();
  }

  Future<void> _load() async {
    if (_busy || !_foreground || !(widget.active?.call() ?? true)) return;
    final token = ++_generation;
    setState(() {
      _busy = true;
      _problem = '';
    });
    try {
      final result = _outbox
          ? await _client.outbox()
          : await _client.list(active: () => _active(token));
      if (!_active(token)) return;
      setState(() => _cards = result.cards);
      if (_opened.isNotEmpty) {
        final same = result.cards.any(
          (c) => c.id == _opened && c.revision == _openedRevision,
        );
        if (!same || result.leaseSeconds == 0) {
          setState(_clearPreview);
        } else {
          _armLease(result.leaseSeconds);
        }
      }
    } catch (e) {
      if (_active(token)) {
        setState(() {
          _problem = '$e';
          _clearPreview();
        });
      }
    } finally {
      if (mounted) {
        if (token == _generation) setState(() => _busy = false);
      }
    }
  }

  Future<void> _open(AttachmentCard card) async {
    if (_busy || _outbox) return;
    final agreed = await confirm(
      context,
      '打开只读预览？',
      '「${card.name}」来自 ${widget.peer.name}，身份指纹 ${widget.peer.hostId}。文本不会执行，图片只读显示。你查看或复制后无法收回。',
      '打开预览',
    );
    if (!agreed || !mounted) return;
    final token = ++_generation;
    setState(() {
      _busy = true;
      _problem = '';
      _clearPreview();
    });
    try {
      final result = await _client.open(card, active: () => _active(token));
      if (!_active(token)) return;
      setState(() {
        _cards = result.cards;
        _opened = card.id;
        _openedRevision = card.revision;
        _content = List<int>.of(result.content);
        _mediaType = card.mediaType;
      });
      _armLease(result.leaseSeconds);
    } catch (e) {
      if (_active(token)) setState(() => _problem = '$e');
    } finally {
      if (mounted) {
        if (token == _generation) setState(() => _busy = false);
      }
    }
  }

  void _armLease(int seconds) {
    _expiry?.cancel();
    _refresh?.cancel();
    final bounded = seconds.clamp(1, 12);
    _expiry = Timer(Duration(seconds: bounded), () {
      if (mounted) setState(_clearPreview);
    });
    if (!_outbox && _opened.isNotEmpty && bounded > 7) {
      _refresh = Timer(const Duration(seconds: 7), () => unawaited(_load()));
    }
  }

  String _metadata(AttachmentCard card) {
    final type = switch (card.mediaType) {
      'text/plain' => '文本',
      'image/png' => 'PNG 图片',
      'image/jpeg' => 'JPEG 图片',
      _ => '附件',
    };
    final bytes = card.bytes < 1024
        ? '${card.bytes} B'
        : '${(card.bytes / 1024).toStringAsFixed(1)} KiB';
    final until = DateTime.fromMillisecondsSinceEpoch(card.expires * 1000);
    final hh = until.hour.toString().padLeft(2, '0');
    final mm = until.minute.toString().padLeft(2, '0');
    return '$type · $bytes · $hh:$mm 前有效';
  }

  Future<void> _withdraw(AttachmentCard card) async {
    final agreed = await confirm(
      context,
      '撤回「${card.name}」？',
      '尚未读取的接收端会失去访问权限。已经查看或复制的内容无法收回。',
      '撤回附件',
    );
    if (!agreed || !mounted || _busy) return;
    final token = ++_generation;
    setState(() {
      _busy = true;
      _problem = '';
    });
    try {
      final result = await _client.withdraw(card);
      if (_active(token)) setState(() => _cards = result.cards);
    } catch (e) {
      if (_active(token)) setState(() => _problem = '$e');
    } finally {
      if (mounted) {
        if (token == _generation) setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(widget.peer.name, style: Theme.of(context).textTheme.titleSmall),
      Text('同账号加密传输 · 只读列表', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8),
      Row(
        children: [
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _outbox = false;
                      _clearPreview();
                    });
                    unawaited(_load());
                  },
            child: const Text('附件'),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    setState(() {
                      _outbox = true;
                      _clearPreview();
                    });
                    unawaited(_load());
                  },
            child: const Text('已发出'),
          ),
          const Spacer(),
          IconButton(
            tooltip: '刷新附件',
            onPressed: _busy ? null : _load,
            icon: const Icon(LucideIcons.refreshCw, size: 17),
          ),
        ],
      ),
      if (_busy) ...[
        const LinearProgressIndicator(minHeight: 2),
        if (!_outbox)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _cancelCurrent,
              child: const Text('取消'),
            ),
          ),
      ],
      if (_problem.isNotEmpty)
        Text(
          '操作失败：$_problem',
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (_cards.isEmpty && !_busy) const Text('没有可用附件。'),
      for (final card in _cards)
        ListTile(
          dense: true,
          title: Text(card.name, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(_metadata(card)),
          trailing: _outbox
              ? TextButton(
                  onPressed: _busy ? null : () => _withdraw(card),
                  child: const Text('撤回'),
                )
              : TextButton(
                  onPressed: _busy ? null : () => _open(card),
                  child: const Text('打开预览'),
                ),
        ),
      if (_foreground && _opened.isNotEmpty) ...[
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                '只读预览 · $_mediaType',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            TextButton(
              onPressed: () => setState(_clearPreview),
              child: const Text('关闭'),
            ),
          ],
        ),
        if (_mediaType == 'text/plain')
          _content.isEmpty
              ? const Text('空文本文件。')
              : SelectableText(
                  utf8.decode(_content, allowMalformed: true),
                  maxLines: 16,
                ),
        if (_mediaType == 'image/png' || _mediaType == 'image/jpeg')
          Image.memory(
            Uint8List.fromList(_content),
            height: 220,
            width: 520,
            fit: BoxFit.contain,
            cacheWidth: 768,
            cacheHeight: 768,
          ),
      ],
    ],
  );
}
