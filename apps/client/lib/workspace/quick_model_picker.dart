import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'controller.dart';
import 'inference_controls.dart';

class QuickModelSelect extends StatelessWidget {
  const QuickModelSelect(
    this.state,
    this.settings, {
    super.key,
    required this.builder,
    this.load = loadModelProviderSettings,
    this.save = saveModelProviderSettings,
    this.fetch = fetchProviderModels,
  });
  final WorkspaceController state;
  final VoidCallback settings;
  final Widget Function(VoidCallback?) builder;
  final Future<ModelProviderSettings> Function() load;
  final Future<String?> Function(ModelProviderSettings) save;
  final Future<List<String>> Function(ModelProviderSettings) fetch;

  @override
  Widget build(BuildContext context) {
    final agent = state.agent;
    if (agent == null ||
        state.isRemote ||
        agent.harnessId.isNotEmpty ||
        !state.ready ||
        state.generating) {
      return builder(null);
    }
    return MenuAnchor(
      key: ValueKey(agent.id),
      style: MenuStyle(
        alignment: AlignmentDirectional.bottomEnd,
        backgroundColor: WidgetStatePropertyAll(
          Theme.of(context).colorScheme.surface,
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      builder: (_, menu, _) =>
          builder(menu.isOpen ? menu.close : () => menu.open()),
      menuChildren: [
        SizedBox(
          width: 316,
          child: _QuickModels(state, load, save, fetch, settings),
        ),
      ],
    );
  }
}

class _QuickModels extends StatefulWidget {
  const _QuickModels(
    this.controller,
    this.load,
    this.save,
    this.fetch,
    this.settings,
  );
  final VoidCallback settings;
  final WorkspaceController controller;
  final Future<ModelProviderSettings> Function() load;
  final Future<String?> Function(ModelProviderSettings) save;
  final Future<List<String>> Function(ModelProviderSettings) fetch;

  @override
  State<_QuickModels> createState() => _QuickModelsState();
}

class _QuickModelsState extends State<_QuickModels> {
  WorkspaceController get state => widget.controller;
  ModelProviderSettings? current;
  String error = '';
  bool loading = true;
  bool busy = false;
  late final ChatAgent agent;
  List<String>? catalog;
  int source = 0;
  String query = '';
  String detail = '';
  VoidCallback? apply;
  MenuController get menu => MenuController.maybeOf(context)!;

  @override
  void initState() {
    super.initState();
    agent = state.agent!.deepCopy();
    _load();
  }

  Future<void> _load() async {
    try {
      if (state.session.supportsModels) current = await widget.load();
    } catch (_) {
      error = '无法读取模型接口，请在模型设置中检查密钥访问权限。';
    }
    if (mounted) setState(() => loading = false);
  }

  bool get _fresh =>
      mounted &&
      menu.isOpen &&
      state.ready &&
      !state.generating &&
      state.selected == 'agent/${agent.id}' &&
      state.book.thread == state.selected &&
      state.agent == agent;

  // The confirmed endpoint, key and other presets must still match disk.
  // Comparing just the active name would overwrite edits in another window.
  bool _unchanged(ModelProviderSettings a, ModelProviderSettings b) {
    if (a.apiKey != b.apiKey ||
        !mapEquals(a.toJson(), b.toJson()) ||
        a.providers.length != b.providers.length) {
      return false;
    }
    for (final (i, other) in a.providers.indexed) {
      if (!_unchanged(other, b.providers[i])) return false;
    }
    return true;
  }

  Future<void> _choose(
    ChatBackend backend, {
    int index = 0,
    bool browse = false,
    String? choice,
    bool confirmed = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    const stale = '会话或模型配置已变化，请重新打开模型选择器。';
    final controller = state;
    var changedDevice = false;
    try {
      if (!mounted || !_fresh) {
        error = stale;
        return;
      }
      final provider = current;

      final pin = backend != agent.backend;
      final api =
          backend == ChatBackend.DEVICE_API ||
          (backend == ChatBackend.DEVICE_DEFAULT && provider?.mode == 'openai');
      if ((api || backend == ChatBackend.DEVICE_DEFAULT) &&
          (provider == null || (api && provider.apiKey.isEmpty))) {
        error = '无法核对当前接口，请检查模型设置。';
        return;
      }
      final selected = index == 0 ? provider : provider!.providers[index - 1];
      final model = choice ?? selected?.model ?? '';
      if (browse) {
        final ids = await widget.fetch(selected!.withProviders([]));
        if (!mounted || !_fresh) {
          error = stale;
          return;
        }
        catalog = ids;
        source = index;
        query = '';
        return;
      }
      if (!mounted || !_fresh) {
        error = stale;
        return;
      }
      final switchDevice =
          api && selected != null && (index != 0 || model != selected.model);
      if (!pin && !switchDevice) {
        menu.close();
        return;
      }
      final clearTuning =
          pin &&
          agent.hasTuning() &&
          ((switchDevice &&
                  (selected.chatUrl != provider!.chatUrl ||
                      model != provider.model)) ||
              agent.tuning.modelId !=
                  limitsFor(state.book.modelOptions, backend)?.initial.modelId);
      if (!confirmed && (api || clearTuning)) {
        final host = Uri.tryParse(selected?.baseUrl ?? '')?.host ?? '';
        final recipient = selected == null || selected.displayName == host
            ? host
            : '${selected.displayName}（$host）';
        detail = [
          if (api) '后续消息和近期上下文将发送给 $recipient，使用模型 $model。',
          if (switchDevice)
            '本机所有使用该接口的智能体${provider!.mode == 'openai' ? '和跟随默认的任务' : ''}都将使用新模型。仅影响后续请求。',
          if (clearTuning) '新模型不兼容当前智能体的独立推理参数，确认后将清除这组参数。',
        ].join('\n\n');
        apply = () {
          apply = null;
          _choose(backend, index: index, choice: model, confirmed: true);
        };
        return;
      }
      if (api || backend == ChatBackend.DEVICE_DEFAULT) {
        if (provider == null ||
            selected == null ||
            !_unchanged(provider, await widget.load())) {
          error = stale;
          return;
        }
        if (!mounted || !_fresh) {
          error = stale;
          return;
        }
        if (switchDevice) {
          final entry = selected.withProviders([], selectedMode: provider.mode)
            ..model = model;
          final problem = await widget.save(
            provider.editProvider(index, entry, activate: true),
          );
          if (problem != null) {
            error = problem;
            return;
          }
          changedDevice = true;
        }
      }
      if (pin) {
        final updated = agent.deepCopy()..backend = backend;
        if (clearTuning) updated.clearTuning();
        if (!_fresh || !await state.saveAgent(updated)) {
          error = changedDevice ? '本机接口已切换，但未更新当前智能体。请重新检查选择。' : stale;
          return;
        }
      }
      if (mounted && menu.isOpen) {
        menu.close();
      }
    } on ModelCatalogException catch (e) {
      error = e.message;
    } catch (_) {
      error = changedDevice ? '本机接口已切换，请检查智能体设置。' : '切换未完成，请检查模型设置。';
    } finally {
      if (mounted) setState(() => busy = false);
      if (changedDevice) {
        await controller.session.refresh();
        await controller.refreshDirectory();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = current;
    final options = state.book.modelOptions;
    final providers = [
      if (provider != null && provider.apiKey.isNotEmpty) ...[
        provider,
        ...provider.providers,
      ],
    ];
    Widget row(
      ChatBackend backend,
      String name,
      String description, {
      int? index,
    }) {
      final active = agent.backend == backend && (index ?? 0) == 0;
      final available =
          index != null ||
          state.modelReady(backend) &&
              (backend != ChatBackend.DEVICE_DEFAULT || provider != null);
      return ListTile(
        dense: true,
        minLeadingWidth: 16,
        horizontalTitleGap: 8,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        leading: Icon(
          active ? Icons.check : null,
          color: active ? teal : muted,
          size: 16,
        ),
        title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        enabled: !busy && available,
        onTap: () => _choose(backend, index: index ?? 0),
        trailing: index == null
            ? null
            : IconButton(
                tooltip: '获取模型列表',
                onPressed: busy
                    ? null
                    : () => _choose(backend, index: index, browse: true),
                icon: const Icon(Icons.manage_search),
              ),
      );
    }

    if (apply != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(detail, style: type(13)),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => setState(() => apply = null),
                  child: const Text('返回'),
                ),
                FilledButton(onPressed: apply, child: const Text('确认切换')),
              ],
            ),
          ],
        ),
      );
    }
    final matches = catalog
        ?.where((id) => id.toLowerCase().contains(query))
        .toList();
    if (matches != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: busy
                    ? null
                    : () => setState(() {
                        catalog = null;
                        error = '';
                      }),
                icon: const Icon(Icons.arrow_back, size: 18),
              ),
              Expanded(
                child: TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: '搜索模型',
                    border: InputBorder.none,
                  ),
                  onChanged: (value) =>
                      setState(() => query = value.trim().toLowerCase()),
                ),
              ),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty) Text(error, style: type(13, color: danger)),
          if (matches.isEmpty) const ListTile(title: Text('没有匹配的模型')),
          SizedBox(
            height: (matches.length * 44.0).clamp(0.0, 264.0),
            child: ListView.builder(
              primary: false,
              itemCount: matches.length,
              itemExtent: 44,
              itemBuilder: (_, i) => ListTile(
                dense: true,
                title: Text(
                  matches[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: matches[i] == providers[source].model
                    ? const Icon(Icons.check, size: 16)
                    : null,
                onTap: busy
                    ? null
                    : () => _choose(
                        ChatBackend.DEVICE_API,
                        index: source,
                        choice: matches[i],
                      ),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          ChatBackend.DEVICE_DEFAULT,
          '跟随设备默认',
          limitsFor(options, ChatBackend.DEVICE_DEFAULT)?.name ?? '使用设备默认模型',
        ),
        row(
          ChatBackend.DEVICE_GGUF,
          '本机 GGUF',
          state.modelReady(ChatBackend.DEVICE_GGUF)
              ? options.local.name
              : '尚未就绪',
        ),
        const Divider(),
        if (busy || loading) const LinearProgressIndicator(),
        if (error.isNotEmpty) Text(error, style: type(13, color: danger)),
        for (final (i, p) in providers.indexed)
          row(
            ChatBackend.DEVICE_API,
            p.model,
            i == 0 ? '${p.displayName} · 当前接口' : p.displayName,
            index: i,
          ),
        TextButton(
          onPressed: busy
              ? null
              : () {
                  menu.close();
                  widget.settings();
                },
          child: const Text('管理模型与服务商'),
        ),
      ],
    );
  }
}
