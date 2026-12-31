part of 'harness_manager.dart';

String agentSuffix(String id, Iterable<String> peers) {
  final others = peers.where((other) => other != id);
  if (others.isEmpty) return '';
  var length = id.length.clamp(0, 8);
  while (length < id.length &&
      others.any((other) => other.startsWith(id.substring(0, length)))) {
    length++;
  }
  return '#${id.substring(0, length)}';
}

extension _HarnessRows on _ManagerState {
  Widget directoryView() {
    final directory = data;
    return Column(
      key: const ValueKey('harness-directory'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(16, weight: FontWeight.w600),
                  ),
                  Text(
                    [
                      if (local) '本机' else '${peer!.platform}$suffix',
                      if (directory != null)
                        '${directory.entries.length} 个服务 · ${directory.agents.length} 个智能体',
                    ].join(' · '),
                    style: type(12, color: subtle),
                  ),
                ],
              ),
            ),
            if (local && directory != null) mountButton(directory),
            if (!local &&
                current != null &&
                (canShare || current!.reachable()) &&
                state.session.view?.capabilities.deviceAttachments == true)
              TextButton.icon(
                key: ValueKey('device-attachments-${peer!.id}'),
                onPressed: busy
                    ? null
                    : () => showDeviceAttachments(context, state, current!),
                icon: const Icon(LucideIcons.paperclip, size: 16),
                label: const Text('附件'),
              ),
            IconButton(
              key: const ValueKey('refresh-harnesses'),
              tooltip: '刷新设备',
              onPressed: busy ? null : refresh,
              icon: const Icon(LucideIcons.refreshCw, size: 17),
            ),
          ],
        ),
        if (!local && state.session.view?.capabilities.modelControl == true)
          _DeviceModels(key: ValueKey('models-${peer!.hostId}'), page: this),
        if (busy) const LinearProgressIndicator(minHeight: 2),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(problem!, style: type(13, color: amber, height: 1.4)),
            ),
          ),
        if (directory != null)
          for (final item in directory.entries) ...[
            const Divider(),
            entry(item, directory),
          ],
        if (canShare) ...[const Divider(), permission()],
      ],
    );
  }

  Widget permission() {
    final end = sharedUntil;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          end == null
              ? '允许对方管理本机'
              : '已授权至 ${TimeOfDay.fromDateTime(end).format(context)}',
          style: type(13, color: end != null ? teal : body),
        ),
        TextButton(
          key: const ValueKey('harness-grant'),
          onPressed: busy || (!connected && end == null)
              ? null
              : changePermission,
          child: Text(end == null ? '开启 5 分钟' : '立即撤销'),
        ),
      ],
    );
  }

  Widget mountButton(HarnessDirectory directory) {
    final available = directory.installable;
    if (available.isEmpty) {
      return IconButton(
        tooltip: '挂接 Harness',
        onPressed: () => panel<void>(
          context,
          '挂接 Harness',
          Text(
            '没有找到其他可挂接的程序。请在这台 Mac 安装受支持的 ACP 客户端后刷新。可识别 ${_names.values.skip(1).join('、')}。',
            style: type(14, color: body),
          ),
        ),
        icon: const Icon(LucideIcons.plus, size: 18),
      );
    }
    return PopupMenuButton<String>(
      key: const ValueKey('mount-harness'),
      enabled: !busy,
      tooltip: '挂接 Harness',
      icon: const Icon(LucideIcons.plus, size: 19),
      onSelected: (id) => changeService(HarnessAction.HARNESS_MOUNT, id),
      itemBuilder: (_) => [
        for (final id in available)
          PopupMenuItem(value: id, child: Text('挂接 ${_names[id] ?? id}')),
      ],
    );
  }

  Widget entry(HarnessEntry item, HarnessDirectory directory) {
    final id = item.id;
    final builtin = id == _builtin;
    final members = directory.agents.where((a) => a.harnessId == id);
    final info = item.service;
    final open = expanded == id;
    final usable = item.available && item.enabled;
    final status = !item.available
        ? '不可用'
        : !item.enabled
        ? '已停用'
        : item.busy
        ? '使用中'
        : item.connected
        ? '已连接'
        : builtin
        ? '内置'
        : '已挂接';
    final versions = info.supportedProtocolVersions.isEmpty
        ? [info.protocolVersion]
        : info.supportedProtocolVersions;
    final checked = DateTime.fromMillisecondsSinceEpoch(item.checkedAt * 1000);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                expanded: open,
                button: true,
                child: InkWell(
                  key: ValueKey('harness-$id'),
                  onTap: () => toggle(id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Icon(
                          open
                              ? LucideIcons.chevronDown
                              : LucideIcons.chevronRight,
                          size: 16,
                          color: subtle,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _names[id] ?? id,
                                style: type(15, weight: FontWeight.w600),
                              ),
                              Text(
                                '$status · ${members.length} 个智能体',
                                style: type(12, color: usable ? teal : subtle),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (usable)
              IconButton(
                key: ValueKey('create-agent-$id'),
                tooltip: '在 ${_names[id] ?? id} 新建智能体',
                icon: const Icon(LucideIcons.userPlus, size: 17),
                onPressed: busy ? null : () => editName(item),
              ),
            if (!builtin)
              PopupMenuButton<HarnessAction>(
                key: ValueKey('service-menu-$id'),
                enabled: !busy && !item.busy,
                tooltip: '管理 ${_names[id] ?? id}',
                icon: const Icon(LucideIcons.moreHorizontal, size: 18),
                onSelected: (action) => changeService(action, id),
                itemBuilder: (_) => [
                  if (local)
                    PopupMenuItem(
                      value: HarnessAction.HARNESS_PROBE,
                      enabled: item.available,
                      child: const Text('检测 ACP 服务'),
                    ),
                  if (item.enabled)
                    const PopupMenuItem(
                      value: HarnessAction.HARNESS_PAUSE,
                      child: Text('停用'),
                    )
                  else
                    PopupMenuItem(
                      value: HarnessAction.HARNESS_ENABLE,
                      enabled: item.available,
                      child: const Text('启用'),
                    ),
                  PopupMenuItem(
                    value: HarnessAction.HARNESS_REMOVE,
                    enabled: members.isEmpty,
                    child: Text(members.isEmpty ? '移除挂接' : '先改绑智能体再移除'),
                  ),
                ],
              ),
          ],
        ),
        if (open) ...[
          Padding(
            padding: const EdgeInsets.only(left: 23, bottom: 6),
            child: Text(
              [
                if (info.name.isNotEmpty) info.name,
                if (info.version.isNotEmpty) info.version,
                for (final version in versions)
                  version == 2 ? 'ACP v2（预览）' : 'ACP v$version',
                info.transport,
                if (info.textPrompt) '文本',
                if (info.cancellation) '可取消',
                if (!builtin && item.checkedAt > 0)
                  '上次握手 ${checked.month}/${checked.day} ${TimeOfDay.fromDateTime(checked).format(context)}',
                if (!builtin && !item.connected) '推理未验证',
              ].join(' · '),
              style: type(12, color: subtle, height: 1.4),
            ),
          ),
          if (members.isEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 23, bottom: 9),
              child: Text(
                local ? '暂无智能体' : '暂无开放的智能体',
                style: type(13, color: subtle),
              ),
            ),
          for (final agent in members) memberRow(agent, directory),
        ],
      ],
    );
  }

  Widget memberRow(ManagedAgent agent, HarnessDirectory directory) {
    final targets = directory.entries.where(
      (e) => e.id != agent.harnessId && e.available && e.enabled,
    );
    final suffix = agentSuffix(
      agent.id,
      directory.agents.where((e) => e.name == agent.name).map((e) => e.id),
    );
    return Padding(
      key: ValueKey('managed-agent-${agent.id}'),
      padding: const EdgeInsets.only(left: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Row(
          children: [
            Avatar(agent.avatar, size: 26),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    agent.name,
                    style: type(14, weight: FontWeight.w500),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (suffix.isNotEmpty || !agent.listed || !agent.editable)
                    Text(
                      [
                        if (suffix.isNotEmpty) suffix,
                        if (!agent.listed) '仅本机' else if (!agent.editable) '只读',
                      ].join(' · '),
                      style: type(12, color: subtle),
                    ),
                ],
              ),
            ),
            if (agent.editable)
              PopupMenuButton<String>(
                key: ValueKey('agent-menu-${agent.id}'),
                enabled: !busy,
                tooltip: '管理 ${agent.name}$suffix',
                icon: const Icon(LucideIcons.moreHorizontal, size: 17),
                onSelected: (id) =>
                    id == 'rename' ? editName(null, agent) : assign(agent, id),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'rename', child: Text('重命名')),
                  for (final target in targets)
                    PopupMenuItem(
                      value: target.id,
                      child: Text('移至 ${_names[target.id] ?? target.id}'),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
