import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../collaboration/status.dart' show timeLabel;
import 'controller.dart';

/// Keep transient results inside this route. Discard them, including a
/// pending source read, whenever current visibility or membership changes.
Future<String?> chatSearchPanel(
  BuildContext context,
  WorkspaceController state,
) => panel<String>(
  context,
  '搜索聊天记录',
  ListenableBuilder(
    listenable: state,
    builder: (_, _) {
      if (!state.online || !state.book.supportsSearch) {
        return const Text('本机服务已断开，请重新连接后搜索。');
      }
      final scope = [
        state.account.id,
        state.localDeviceId,
        for (final a in state.book.agents) 'a/${a.id}/${a.revision}',
        for (final g in state.book.groups)
          'g/${g.id}/${g.revision}/${g.archived}',
        if (state.directoryReady) ...[
          'ready',
          for (final d in state.accountDevices)
            for (final a in d.agents) 'r/${d.id}/${a.id}',
        ],
      ];
      return _Search(key: ValueKey(scope.join('|')), state: state);
    },
  ),
  width: 630,
);

class _Search extends StatefulWidget {
  const _Search({super.key, required this.state});
  final WorkspaceController state;
  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  WorkspaceController get state => widget.state;
  final input = TextEditingController();
  final focus = FocusNode();
  int ticket = 0;
  String thread = '', device = '', sender = '*';
  String interval = '0';
  bool related = true, filters = false, busy = false;
  String error = '';
  ChatSearch? executed;
  ChatSearchResults? page;
  ChatSearchHit? source;
  int get active => [
    thread.isNotEmpty,
    device.isNotEmpty,
    sender != '*',
    interval != '0',
  ].where((x) => x).length;

  @override
  void dispose() {
    input.dispose();
    focus.dispose();
    super.dispose();
  }

  void _clear() {
    ticket++;
    error = '';
    busy = false;
    source = null;
    page = null;
    executed = null;
  }

  void _edit(VoidCallback change) => setState(() {
    _clear();
    change();
  });

  Future<void> _submit({bool more = false, ChatSearchHit? hit}) async {
    final text = input.text.trim();
    if (text.isEmpty || busy) return;
    focus.unfocus();
    final id = ++ticket;
    final now = DateTime.now();
    final days = int.parse(interval);
    final from = DateTime(now.year, now.month, now.day - days + 1);
    final query = more || hit != null
        ? executed!.deepCopy()
        : ChatSearch(
            text: text,
            related: related,
            deviceId: device,
            thread: thread,
            author: sender == '*' ? null : sender,
            since: days == 0 ? 0 : from.millisecondsSinceEpoch ~/ 1000,
            until: days == 0
                ? 0
                : DateTime(
                        now.year,
                        now.month,
                        now.day + 1,
                      ).millisecondsSinceEpoch ~/
                      1000,
          );
    if (more) query.before = page!.before;
    if (hit != null) {
      query.thread = hit.thread;
      query.source = hit.message.sequence;
    }
    setState(() {
      if (!more && hit == null) {
        executed = query;
        page = null;
      }
      busy = true;
      filters = false;
      error = '';
    });
    try {
      final result = await state.client.search(query);
      if (!mounted || ticket != id) return;
      setState(() {
        if (hit != null) {
          source = result.hits.firstOrNull;
          if (source == null) {
            page = null;
            error = '这条消息已不可用，请重新搜索。';
          }
        } else {
          page = result;
        }
      });
    } catch (_) {
      if (!mounted || ticket != id) return;
      setState(() {
        page = null;
        error = '无法确认本机的搜索范围，请重新搜索。';
      });
    } finally {
      if (mounted && ticket == id) setState(() => busy = false);
    }
  }

  Map<String, String> get authors => {
    for (final a in state.groupCandidates)
      a.id: '${a.member.name} · ${state.memberDeviceLabel(a.id)}',
  };

  Map<String, String> get chats => {
    for (final a in authors.entries)
      a.key.startsWith('remote/') ? a.key : 'agent/${a.key}': a.value,
    for (final g in state.book.groups)
      if (!g.archived && (g.homeDeviceId.isEmpty || state.directoryReady))
        'group/${g.id}': '${g.name} · 群聊',
  };

  Widget _selector(
    String key,
    String label,
    String current,
    Map<String, String> options,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('search-$key-$current'),
    decoration: InputDecoration(labelText: label, isDense: true),
    isExpanded: true,
    initialValue: current,
    menuMaxHeight: 260,
    items: [
      for (final v in options.entries)
        DropdownMenuItem(
          value: v.key,
          child: Text(
            v.value,
            style: type(14),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: (v) {
      if (v != null) _edit(() => change(v));
    },
  );

  Widget _filters() => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth >= 450
          ? (box.maxWidth - 16) / 2
          : box.maxWidth;
      final fields = [
        _selector('device', '私聊所在设备或群内发言设备', device, {
          '': '全部设备',
          'local': '本机 · ${state.device}',
          if (state.directoryReady)
            for (final d in state.accountDevices)
              d.id: state.accountDeviceLabel(d),
        }, (v) => device = v),
        _selector('author', '发言人', sender, {
          '*': '所有人',
          '': '我',
          ...authors,
        }, (v) => sender = v),
        _selector('thread', '会话', thread, {
          '': '所有会话',
          ...chats,
        }, (v) => thread = v),
        _selector('time', '发送时间', interval, {
          '0': '全部时间',
          '1': '今天',
          '7': '近 7 天',
          '30': '近 30 天',
          '90': '近 90 天',
        }, (v) => interval = v),
      ];
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Wrap(
          spacing: 16,
          runSpacing: 18,
          children: [
            for (final field in fields) SizedBox(width: width, child: field),
            if (active > 0)
              TextButton(
                onPressed: () => _edit(() {
                  thread = device = '';
                  sender = '*';
                  interval = '0';
                }),
                child: const Text('清除筛选'),
              ),
          ],
        ),
      );
    },
  );

  String _detail(ChatSearchHit hit) {
    final m = hit.message;
    final year = DateTime.fromMillisecondsSinceEpoch(m.created * 1000).year;
    final who = m.author.isEmpty ? '我' : m.name;
    final host = hit.deviceId.isEmpty
        ? null
        : hit.deviceId == 'local'
        ? '本机'
        : state.accountDeviceLabel(
            state.accountDevices.where((d) => d.id == hit.deviceId).firstOrNull,
          );
    return [
      who,
      ?host,
      '$year 年 ${timeLabel(m.created, date: true)}',
    ].join('  ·  ');
  }

  Widget _heading(ChatSearchHit hit) => Row(
    children: [
      Icon(
        hit.thread.startsWith('group/')
            ? LucideIcons.users
            : LucideIcons.messageCircle,
        size: 16,
        color: accent,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          hit.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type(15, weight: FontWeight.w600),
        ),
      ),
      if (hit.related) Text('相关表达', style: type(12, color: accent)),
    ],
  );

  Widget _hit(ChatSearchHit hit) => InkWell(
    key: ValueKey('search-hit-${hit.message.sequence}'),
    borderRadius: BorderRadius.circular(10),
    onTap: busy ? null : () => _submit(hit: hit),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(hit),
          const SizedBox(height: 5),
          Text(_detail(hit), style: type(12, color: subtle)),
          const SizedBox(height: 7),
          Text(
            hit.message.text,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: type(15, color: body, height: 1.6),
          ),
        ],
      ),
    ),
  );

  Widget _source(ChatSearchHit hit) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => source = null),
          icon: const Icon(LucideIcons.arrowLeft, size: 16),
          label: const Text('返回结果'),
        ),
      ),
      const SizedBox(height: 16),
      _heading(hit),
      const SizedBox(height: 7),
      Text(_detail(hit), style: type(13, color: subtle)),
      const SizedBox(height: 18),
      SelectableText(hit.message.text, style: type(16, height: 1.7)),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: () => Navigator.pop(context, hit.thread),
        child: const Text('打开对话'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (source case final hit?) return _source(hit);
    final term = input.text.trim().toLowerCase();
    final names = term.isEmpty || active != 0
        ? const <MapEntry<String, String>>[]
        : chats.entries
              .where((e) => e.value.toLowerCase().contains(term))
              .take(6)
              .toList();
    final results = page;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('chat-search-input'),
          controller: input,
          focusNode: focus,
          autofocus: true,
          maxLength: 64,
          textInputAction: TextInputAction.search,
          enableSuggestions: false,
          autocorrect: false,
          onChanged: (_) => setState(_clear),
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: '输入关键词或问题',
            counterText: '',
            suffixIcon: IconButton(
              tooltip: '查找消息',
              icon: const Icon(LucideIcons.search, size: 19),
              onPressed: term.isEmpty || busy ? null : () => _submit(),
            ),
          ),
        ),
        const SizedBox(height: 9),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('相关表达'),
              selected: related,
              onSelected: (v) => _edit(() => related = v),
            ),
            TextButton.icon(
              key: const ValueKey('chat-search-filters'),
              onPressed: () => setState(() => filters = !filters),
              icon: const Icon(LucideIcons.slidersHorizontal, size: 15),
              label: Text(
                filters
                    ? '收起筛选'
                    : active > 0
                    ? '筛选 · $active'
                    : '筛选',
              ),
            ),
          ],
        ),
        if (filters) _filters(),
        const SizedBox(height: 14),
        Text('只查本机保存的当前账号消息。搜索内容不会发送给模型或其他设备。', style: type(13, color: subtle)),
        if (!state.directoryReady)
          Text('设备目录暂不可用，仅查本机私聊和本机群聊。', style: type(13, color: amber)),
        if (related && results == null && !busy)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '尝试查找同义词。例如搜「哪天发版」，也能找到「周五发布」。',
              style: type(13, color: subtle),
            ),
          ),
        if (names.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            '智能体与群聊',
            style: type(13, color: subtle, weight: FontWeight.w600),
          ),
          for (final name in names)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                name.key.startsWith('group/')
                    ? LucideIcons.users
                    : LucideIcons.messageCircle,
                size: 18,
                color: accent,
              ),
              title: Text(
                name.value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: type(15),
              ),
              onTap: () => Navigator.pop(context, name.key),
            ),
        ],
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(error, style: type(14, color: danger)),
          ),
        if (results != null) ...[
          const SizedBox(height: 18),
          Text(
            results.hits.isEmpty
                ? results.before != 0
                      ? '这批记录没有匹配消息'
                      : '没有找到更多匹配的消息'
                : '匹配的消息 · 点按查看原文',
            style: type(13, color: subtle, weight: FontWeight.w600),
          ),
          const SizedBox(height: 7),
          for (final hit in results.hits) ...[
            const Divider(height: 1),
            _hit(hit),
          ],
          if (results.before != 0)
            TextButton(
              onPressed: busy ? null : () => _submit(more: true),
              child: const Text('查找更早的消息'),
            ),
        ],
      ],
    );
  }
}
