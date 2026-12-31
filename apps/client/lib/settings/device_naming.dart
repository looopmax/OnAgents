import 'dart:async';

import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../workspace/controller.dart';
import '../workspace/devices.dart';

bool canNameDevice(WorkspaceController state, AccountDevice peer) =>
    state.directoryReady &&
    state.session.view?.capabilities.deviceNaming == true &&
    peer.id.isNotEmpty &&
    peer.id != state.localDeviceId &&
    RegExp(r'^[0-9a-f]{64}$').hasMatch(peer.hostId) &&
    state.accountDevices.any(
      (d) => d.id == peer.id && d.hostId == peer.hostId && d.reachable(),
    );

Future<void> editDeviceName(
  BuildContext context,
  WorkspaceController state,
  AccountDevice peer,
) async {
  if (!canNameDevice(state, peer)) return;
  final saved = await panel<String>(
    context,
    '修改设备名称',
    _Editor(state, peer.deepCopy()),
  );
  if (saved != null && context.mounted) {
    unawaited(state.refreshDirectory());
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已确认设备名称为“$saved”')));
  }
}

class _Editor extends StatefulWidget {
  const _Editor(this.state, this.peer);
  final WorkspaceController state;
  final AccountDevice peer;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final client = DeviceNaming(
    widget.state.session.transport,
    widget.state.account.id,
  );
  final input = TextEditingController();
  DeviceNameResult? current;
  String? error;
  // Keep the last read as a comparison point, never as a write lease after
  // an uncertain result. The input controller belongs to the user.
  bool needsRead = true;
  bool conflict = false;
  bool busy = false;
  bool disconnected = false;
  bool get available =>
      mounted && !disconnected && canNameDevice(widget.state, widget.peer);

  @override
  void initState() {
    super.initState();
    widget.state.addListener(directoryChanged);
    unawaited(exchange());
  }

  void directoryChanged() {
    // A revoked or replaced route invalidates the whole edit, even if another
    // device with the same display name comes online immediately afterwards.
    if (!disconnected && !available) setState(() => disconnected = true);
  }

  @override
  void dispose() {
    widget.state.removeListener(directoryChanged);
    input.dispose();
    super.dispose();
  }

  Future<void> exchange({bool save = false}) async {
    if (!available || busy || (save && needsRead)) return;
    final name = save ? input.text.trim() : '';
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final elapsed = Stopwatch()..start();
      const ttl = Duration(seconds: 30);

      var result = await client
          .perform(
            widget.peer,
            save
                ? DeviceNameAction.SET_DEVICE_NAME
                : DeviceNameAction.REQUEST_DEVICE_NAME,
            revision: save ? current!.revision : 0,
            name: name,
          )
          .timeout(ttl);
      while (result.state == DeviceNameState.NAME_PENDING && available) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        if (!available) return;
        if (elapsed.elapsed >= ttl) {
          throw TimeoutException('请求已过期');
        }
        result = await client
            .perform(
              widget.peer,
              DeviceNameAction.CHECK_DEVICE_NAME,
              requestId: result.requestId,
            )
            .timeout(ttl - elapsed.elapsed);
      }
      if (!mounted || !available) return;
      if (result.state == DeviceNameState.NAME_READY && save) {
        if (result.name != name || result.revision <= current!.revision) {
          throw const DeviceNameFailure('未能确认修改，请重新读取。');
        }
        Navigator.pop(context, result.name);
        return;
      }
      if (result.state == DeviceNameState.NAME_READY ||
          result.state == DeviceNameState.NAME_CONFLICT) {
        final previous = current;
        if (previous == null) {
          input.text = result.name;
        } else if (result.name == input.text.trim()) {
          // An expired receipt can still correspond to a completed write.
          // The fresh read confirms the name, not which writer set it.
          Navigator.pop(context, result.name);
          return;
        }
        conflict =
            result.state == DeviceNameState.NAME_CONFLICT ||
            (previous != null &&
                (conflict ||
                    result.revision != previous.revision ||
                    result.name != previous.name));
        current = result;
        needsRead = false;
        if (conflict) error = '名称已变为“${result.name}”。要用你的输入替换它吗？';
      } else {
        needsRead = true;
        error = result.state == DeviceNameState.NAME_EXPIRED
            ? '请求已过期，请重新读取设备名称。'
            : '暂时无法修改，请确认设备在线并支持改名。';
      }
    } on TimeoutException {
      needsRead = true;
      error = '请求已过期，请重新读取设备名称。';
    } catch (_) {
      needsRead = true;
      error = '未能确认设备名称，请重新读取。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = input.text.trim();
    final invalid = !DeviceNaming.validName(value);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!available)
          const Text('设备已离线或关联已变更，请关闭后重新选择。')
        else ...[
          if (current != null)
            TextField(
              controller: input,
              enabled: !busy && !needsRead,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: '设备名称',
                errorText: invalid ? '请输入 1 到 32 个可见字符' : null,
              ),
            ),
          if (busy) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Text(needsRead ? '正在读取设备名称…' : '正在等待设备确认…'),
          ] else ...[
            if (error != null) Text(error!, style: type(14, color: amber)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (needsRead || conflict)
                  TextButton(
                    onPressed: () => exchange(),
                    child: const Text('重新读取'),
                  ),
                if (!needsRead)
                  FilledButton(
                    onPressed: invalid || value == current!.name
                        ? null
                        : () => exchange(save: true),
                    child: Text(conflict ? '确认替换' : '保存'),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
