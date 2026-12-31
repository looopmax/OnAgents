import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
  final owner = state.account.id;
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
  if (peer == null || !context.mounted || owner != state.account.id) return;
  final confirmed = await confirm(
    context,
    '共享给 ${peer.name}？',
    '身份指纹：${peer.hostId}\n\n通过同账号加密连接，只发送「${receipt.target}」的只读预览，最多 64 KiB。来源会按显示期限保留。接收端查看或复制后无法收回。',
    '共享只读附件',
  );
  if (!confirmed || !context.mounted || owner != state.account.id) return;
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

enum AttachmentAvailability {
  online,
  offline,
  directoryUnavailable,
  identityChanged,
}

void showDeviceAttachments(
  BuildContext context,
  WorkspaceController state,
  AccountDevice peer,
) {
  final owner = state.account.id;
  final pinned = peer.deepCopy();
  final localId = state.localDeviceId;
  AttachmentAvailability connection() {
    if (state.account.id != owner ||
        (localId.isNotEmpty &&
            state.localDeviceId.isNotEmpty &&
            localId != state.localDeviceId)) {
      return AttachmentAvailability.identityChanged;
    }
    final current = state.accountDevices
        .where((d) => d.id == pinned.id)
        .firstOrNull;
    if ((current != null && current.hostId != pinned.hostId) ||
        (state.directoryReady && current == null)) {
      return AttachmentAvailability.identityChanged;
    }
    if (!state.online ||
        !state.directoryReady ||
        state.directoryPaused ||
        current == null) {
      return AttachmentAvailability.directoryUnavailable;
    }
    return current.reachable()
        ? AttachmentAvailability.online
        : AttachmentAvailability.offline;
  }

  panel<void>(
    context,
    '设备附件',
    DeviceAttachmentsPanel(
      transport: state.session.transport,
      owner: owner,
      peer: pinned,
      availability: connection,
      canShare: state.session.supportsInference,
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
    this.availability,
    this.canShare = true,
    this.ownerState,
  });

  final LocalTransport transport;
  final String owner;
  final AccountDevice peer;
  final bool Function()? active;
  final AttachmentAvailability Function()? availability;
  final bool canShare;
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

  late AttachmentAvailability _connection;

  AttachmentAvailability get _current => widget.active?.call() == false
      ? AttachmentAvailability.identityChanged
      : widget.availability?.call() ?? AttachmentAvailability.online;
  bool get _remote => _connection == AttachmentAvailability.online;
  bool get _local =>
      widget.canShare &&
      (_remote || _connection == AttachmentAvailability.offline);
  bool get _enabled => _foreground && (_outbox ? _local : _remote);

  // Invalidate the in-flight operation before dropping UI state. Its finally
  // belongs to the old generation and must never settle a newer request.
  ModalRoute<dynamic>? _confirmation;

  // A confirmation is a separate route. Clearing the list alone would leave
  // the previous account's file name and peer fingerprint visible above it.
  void _invalidate() {
    final dialog = _confirmation;
    _confirmation = null;
    if (dialog != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (dialog.isActive) dialog.navigator?.removeRoute(dialog);
      });
    }
    ++_generation;
    _busy = false;
    _problem = '';
    _cards = [];
    _clearPreview();
  }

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
    _bind();
  }

  void _bind() {
    _client = DeviceAttachments(widget.transport, widget.owner, widget.peer);
    _outbox = false;
    _reset();
  }

  void _reset() {
    _invalidate();
    _connection = _current;
    // Local receipts remain withdrawable without contacting an offline peer.
    _outbox = _local && (_outbox || !_remote);
    if (_enabled) unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant DeviceAttachmentsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.ownerState != widget.ownerState) {
      oldWidget.ownerState?.removeListener(_ownerChanged);
      widget.ownerState?.addListener(_ownerChanged);
    }
    if (oldWidget.owner != widget.owner ||
        oldWidget.transport != widget.transport ||
        oldWidget.peer.id != widget.peer.id ||
        oldWidget.peer.hostId != widget.peer.hostId ||
        oldWidget.canShare != widget.canShare) {
      _bind();
    } else if (_connection != _current) {
      _reset();
    }
  }

  void _ownerChanged() {
    if (!mounted || _connection == _current) return;
    setState(_reset);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (!mounted || _foreground == foreground) return;
    setState(() {
      _foreground = foreground;
      _reset();
    });
  }

  bool _active(int token) =>
      mounted && token == _generation && _enabled && _current == _connection;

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
    if (_busy || _confirmation != null || !_active(_generation)) return;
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

  Future<bool> _review(String title, String hint, String label) async {
    final token = _generation;
    final accepted = await panel<bool>(
      context,
      title,
      Builder(
        builder: (dialogContext) {
          final route = ModalRoute.of(dialogContext);
          if (!_active(token)) {
            // A directory update can race the dialog's very first build.
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (route != null && route.isActive) {
                route.navigator?.removeRoute(route);
              }
            });
            return const SizedBox.shrink();
          }
          _confirmation = route;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(hint, style: type(14, color: body, height: 1.7)),
              const SizedBox(height: 22),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: danger),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(label),
              ),
            ],
          );
        },
      ),
      width: 385,
    );
    if (!_active(token)) return false;
    _confirmation = null;
    return accepted == true;
  }

  Future<void> _open(AttachmentCard card) async {
    if (_busy || _outbox || !_active(_generation)) return;
    final agreed = await _review(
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
      'image/png' => 'PNG',
      'image/jpeg' => 'JPEG',
      _ => '附件',
    };
    final kib = (card.bytes / 1024)
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
    final bytes = card.bytes < 1024 ? '${card.bytes} B' : '$kib KiB';
    final until = DateTime.fromMillisecondsSinceEpoch(card.expires * 1000);
    final hh = until.hour.toString().padLeft(2, '0');
    final mm = until.minute.toString().padLeft(2, '0');
    return '$type · $bytes · $hh:$mm 到期';
  }

  Future<void> _withdraw(AttachmentCard card) async {
    if (_busy || !_outbox || !_active(_generation)) return;
    final agreed = await _review(
      '撤回附件？',
      '撤回「${card.name}」后，尚未读取的接收端会失去访问权限。已经查看或复制的内容无法收回。',
      '撤回附件',
    );
    if (!agreed || !mounted) return;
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

  void _select(bool sent) {
    setState(() {
      _invalidate();
      _outbox = sent;
    });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    if (!_foreground) return const SizedBox.shrink();
    if (_connection == AttachmentAvailability.identityChanged) {
      return const Text('账号或设备身份已变化，请重新打开附件。');
    }
    if (_connection == AttachmentAvailability.directoryUnavailable) {
      return const Text('设备目录暂不可用，请恢复同步后重试。');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              widget.peer.name,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              _remote
                  ? '同账号加密传输 · 只读列表'
                  : _local
                  ? '对方离线，仅可管理本机已发出的附件。'
                  : '对方离线，请在设备上线后刷新。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            TextButton(
              onPressed: _busy || !_remote ? null : () => _select(false),
              child: const Text('附件'),
            ),
            if (widget.canShare)
              TextButton(
                onPressed: _busy || !_local ? null : () => _select(true),
                child: const Text('已发出'),
              ),
            const Spacer(),
            IconButton(
              tooltip: '刷新附件',
              onPressed: _busy || !_enabled ? null : _load,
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
        if (_cards.isEmpty && !_busy && _enabled && _problem.isEmpty)
          const Text('没有可用附件。'),
        for (final card in _cards)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            horizontalTitleGap: 8,
            title: Text(
              card.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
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
}
