import 'dart:async';

import 'package:flutter/material.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

class RemoteSessionsPage extends StatefulWidget {
  const RemoteSessionsPage({super.key, this.client});

  final RemoteSyncClient? client;

  @override
  State<RemoteSessionsPage> createState() => _RemoteSessionsPageState();
}

class _RemoteSessionsPageState extends State<RemoteSessionsPage> {
  late final RemoteSyncClient _client = widget.client ?? UnixSyncRpcClient();
  final TextEditingController _input = TextEditingController();

  Map<String, dynamic> _status = const {};
  List<RemoteSession> _sessions = const [];
  String? _selectedUid;
  List<RemoteSessionEvent> _events = const [];

  bool _loading = true;
  bool _busy = false;
  bool _refreshing = false;
  Timer? _timer;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _autoRefresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final status = await _client.status();
      if (status['device_only'] != true ||
          status['task_sync_enabled'] != true) {
        if (!mounted) return;
        setState(() {
          _status = status;
          _selectedUid = null;
          _sessions = const [];
          _events = const [];
          _loading = false;
          _notice = _error = null;
          _input.clear();
        });
        return;
      }
      final sessions = await _client.listSessions(limit: 100);
      List<RemoteSessionEvent> events = const [];
      if (_selectedUid != null) {
        try {
          events = await _client.listEvents(_selectedUid!, limit: 200);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _status = status;
        _sessions = sessions;
        _events = events;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Bad state: ', '');
        _loading = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _autoRefresh() async {
    if (!mounted || _busy) return;
    await _refresh();
  }

  Future<void> _openSession(RemoteSession s) async {
    setState(() {
      _selectedUid = s.sessionUid;
      _events = const [];
    });
    try {
      final events = await _client.listEvents(s.sessionUid, limit: 200);
      if (!mounted || _selectedUid != s.sessionUid) return;
      setState(() => _events = events);
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = '加载会话内容失败：$e');
    }
  }

  Future<void> _sendContinuation() async {
    final uid = _selectedUid;
    final text = _input.text.trim();
    if (uid == null) {
      setState(() => _notice = '请先在左侧选择一个要接续的会话。');
      return;
    }
    if (text.isEmpty) {
      setState(() => _notice = '请输入要继续的任务内容。');
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final r = await _client.sendContinuation(uid, text);
      if (!mounted) return;
      final routed = r['routed'];
      _input.clear();
      setState(() {
        _notice = switch (routed) {
          'device' => '接续请求已在本机排队。双方在线后加密发送，5 分钟内未送达会过期。',
          'local' => '已在本机开始接续执行。',
          _ => '暂时无法确认接续状态，请稍后刷新。',
        };
      });
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = '发送失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _short(String s, [int n = 12]) =>
      s.length <= n ? s : s.substring(0, n);

  String _time(int secs) {
    if (secs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(secs * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final online = _status['live_connected'] == true;
    final notice =
        _notice ?? (_status['last_continuation_notice']?.toString() ?? '');
    final lastError = _status['last_error']?.toString() ?? '';
    return Scaffold(
      backgroundColor: paper,
      appBar: AppBar(
        backgroundColor: sidebar,
        foregroundColor: navText,
        title: const Text('跨设备会话'),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading || _refreshing ? null : _refresh,
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _status['device_only'] != true
            ? Center(child: Text(_error ?? '请升级本机 Harness 后再使用跨设备会话。'))
            : _status['task_sync_enabled'] != true
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '本机未开启任务同步',
                        style: type(18, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '前往「设置 → 会话与同步」查看共享范围。\n私聊和群组依然可用。',
                        style: type(14, color: subtle, height: 1.6),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: line),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    online
                                        ? Icons.cloud_done_outlined
                                        : Icons.cloud_off_outlined,
                                    size: 18,
                                    color: online
                                        ? Colors.green.shade700
                                        : subtle,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    online ? '实时转发已连接' : '实时转发未连接',
                                    style: type(13, weight: FontWeight.w600),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '对方已确认 ${_status['session_pushes'] ?? 0} · 本机已接收 ${_status['session_events_pulled'] ?? 0} · 待处理接续 ${_status['pending_continuations'] ?? 0}',
                                style: type(12, color: subtle),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '这里显示本机已收到的会话。双方都开启同步并在线时，接续请求会加密送至原设备执行。未送达的请求只在本机排队。',
                                style: type(12, color: subtle, height: 1.4),
                              ),
                              if (lastError.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  lastError,
                                  style: type(
                                    12,
                                    color: Colors.orange.shade800,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (_error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 6,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade50,
                              border: Border.all(color: Colors.orange.shade200),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Expanded(child: Text(_error!, style: type(12))),
                                TextButton(
                                  onPressed: _refresh,
                                  child: const Text('重试'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                width: 300,
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    border: Border.all(color: line),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: _sessions.isEmpty
                                      ? Center(
                                          child: Padding(
                                            padding: const EdgeInsets.all(20),
                                            child: Text(
                                              '暂无其他设备同步来的会话。\n另一台桌面设备开启同步并创建新任务后，请保持两台设备同时在线。',
                                              textAlign: TextAlign.center,
                                              style: type(
                                                12,
                                                color: subtle,
                                                height: 1.5,
                                              ),
                                            ),
                                          ),
                                        )
                                      : ListView.builder(
                                          itemCount: _sessions.length,
                                          itemBuilder: (context, i) {
                                            final s = _sessions[i];
                                            final selected =
                                                s.sessionUid == _selectedUid;
                                            return ListTile(
                                              key: ValueKey(
                                                'remote-session-${s.sessionUid}',
                                              ),
                                              selected: selected,
                                              title: Text(
                                                '会话 ${_short(s.sessionUid, 10)}',
                                                style: type(
                                                  13,
                                                  weight: FontWeight.w600,
                                                ),
                                              ),
                                              subtitle: Text(
                                                '源设备 ${_short(s.originDeviceId, 8)} · 轮次 ${s.sequence} · ${_time(s.updatedAt)}',
                                                style: type(11, color: subtle),
                                              ),
                                              onTap: () => _openSession(s),
                                            );
                                          },
                                        ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    border: Border.all(color: line),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: _selectedUid == null
                                      ? Center(
                                          child: Text(
                                            '选择左侧会话查看同步下来的对话记录',
                                            style: type(13, color: subtle),
                                          ),
                                        )
                                      : Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            Text(
                                              '会话 $_selectedUid',
                                              style: type(
                                                13,
                                                weight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Expanded(
                                              child: _events.isEmpty
                                                  ? Center(
                                                      child: Text(
                                                        '正在加载或暂无同步记录…',
                                                        style: type(
                                                          12,
                                                          color: subtle,
                                                        ),
                                                      ),
                                                    )
                                                  : ListView.builder(
                                                      itemCount: _events.length,
                                                      itemBuilder: (context, i) {
                                                        final e = _events[i];
                                                        return Padding(
                                                          padding:
                                                              const EdgeInsets.only(
                                                                bottom: 10,
                                                              ),
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Text(
                                                                '轮次 ${e.seq} · ${e.goal}',
                                                                style: type(
                                                                  13,
                                                                  weight:
                                                                      FontWeight
                                                                          .w500,
                                                                ),
                                                              ),
                                                              if (e
                                                                  .replyText
                                                                  .isNotEmpty)
                                                                Padding(
                                                                  padding:
                                                                      const EdgeInsets.only(
                                                                        top: 4,
                                                                      ),
                                                                  child: Text(
                                                                    e.replyText,
                                                                    style: type(
                                                                      12,
                                                                      color:
                                                                          subtle,
                                                                      height:
                                                                          1.45,
                                                                    ),
                                                                  ),
                                                                ),
                                                            ],
                                                          ),
                                                        );
                                                      },
                                                    ),
                                            ),
                                            const Divider(height: 20),
                                            TextField(
                                              key: const ValueKey(
                                                'continuation-input',
                                              ),
                                              controller: _input,
                                              minLines: 1,
                                              maxLines: 3,
                                              decoration: const InputDecoration(
                                                hintText: '输入要接续的任务内容，由主写设备执行…',
                                                border: OutlineInputBorder(),
                                                isDense: true,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    notice,
                                                    style: type(
                                                      12,
                                                      color: subtle,
                                                    ),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                FilledButton(
                                                  key: const ValueKey(
                                                    'continuation-send',
                                                  ),
                                                  onPressed: _busy
                                                      ? null
                                                      : _sendContinuation,
                                                  child: Text(
                                                    _busy ? '发送中…' : '发送接续',
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
