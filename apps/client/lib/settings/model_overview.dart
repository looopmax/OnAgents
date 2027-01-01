import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../local/setup.dart';
import '../local/inference_queue.dart';
import '../workspace/controller.dart';
import 'model_settings_page.dart';
import 'inference_usage.dart';
import 'rows.dart';

class ModelOverview extends StatefulWidget {
  const ModelOverview({
    super.key,
    required this.state,
    required this.agentRow,
    required this.draft,
  });
  final WorkspaceController state;
  final ModelEditorDraft draft;
  final Widget Function(ChatAgent) agentRow;
  @override
  State<ModelOverview> createState() => _ModelOverviewState();
}

class _ModelOverviewState extends State<ModelOverview> {
  WorkspaceController get state => widget.state;
  ModelProviderSettings? provider;
  String host = '';
  bool saving = false;
  String? message;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!state.session.supportsModels) return;
    if (message != null) setState(() => message = null);
    try {
      final value = await loadModelProviderSettings();
      if (mounted) {
        setState(() {
          provider = value;
          message = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          provider = null;
          message = '无法读取系统钥匙串，请解锁后重试。';
        });
      }
    }
  }

  Future<void> _api({bool makeDefault = false}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ModelSettingsPage(makeDefault: makeDefault, draft: widget.draft),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _choose(String mode) async {
    if (provider == null || saving || mode == provider!.mode) return;
    final api = mode == 'openai';
    if (api && provider!.apiKey.isEmpty) {
      await _api(makeDefault: true);
      return;
    }
    final followers = state.book.agents
        .where((a) => a.backend == ChatBackend.DEVICE_DEFAULT)
        .map((a) => a.member.name)
        .join('、');
    final description = api
        ? '接下来的消息和近期上下文会发给配置的模型接口。'
        : '接下来的请求仅在本机执行。未安装本地模型前无法回复。';
    if (!await confirm(
          context,
          '切换默认模型？',
          '$description\n\n${followers.isEmpty ? '当前没有跟随默认模型的智能体。' : '跟随设备默认的智能体有$followers。'}\n单独选择了模型的智能体不受影响。',
          '确认切换',
        ) ||
        !mounted) {
      return;
    }
    setState(() => saving = true);
    final next = ModelProviderSettings.fromJson(provider!.toJson())
      ..apiKey = provider!.apiKey
      ..mode = mode;
    final error = await saveModelProviderSettings(next);
    if (mounted) {
      setState(() {
        if (error == null) {
          provider = next;
          widget.draft.clear();
        }
        saving = false;
        message = error == null ? null : '未能保存模型选择，请检查接口和本机服务。';
      });
    }
  }

  Widget _icon(IconData icon, Color fg, Color bg) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: 18, color: fg),
  );

  @override
  Widget build(BuildContext context) {
    final s = state.session;
    final devices = s.view?.hosts.peers ?? <LinkedHost>[];
    final peer = devices.where((d) => d.hostId == host).firstOrNull;
    final model = s.view?.localModel;
    final ready = model?.stage == InstallStage.READY;
    final configured = provider?.apiKey.isNotEmpty == true;
    final localModel = model?.name.isNotEmpty == true
        ? model!.name.split(' · ').first
        : 'Qwen3-1.7B';
    final endpoint = Uri.tryParse(provider?.baseUrl ?? '')?.host ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: DropdownButtonFormField<String>(
              key: ValueKey(peer?.hostId ?? ''),
              initialValue: peer?.hostId ?? '',
              isExpanded: true,
              style: type(14),
              decoration: const InputDecoration(
                prefixIcon: Icon(LucideIcons.laptop, size: 17),
                contentPadding: EdgeInsets.symmetric(
                  vertical: 9,
                  horizontal: 11,
                ),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(
                    '${state.device} · 本机',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                for (final item in devices)
                  DropdownMenuItem(
                    value: item.hostId,
                    child: Text(
                      '${item.name} · ${item.online ? '在线' : '离线'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => host = v ?? ''),
            ),
          ),
        ),
        if (peer != null)
          SettingsBlock('远端设备', [
            SettingsRow(
              peer.name,
              '远端模型由所属设备管理，不能查看或编辑密钥。',
              value: !peer.online || !s.online
                  ? '离线'
                  : peer.modelReady
                  ? '可执行'
                  : '未就绪',
            ),
          ])
        else if (!s.supportsModels || !s.online)
          SettingsBlock('模型状态', [
            SettingsRow(
              state.device,
              s.online ? '当前设备尚未接入本机推理。' : '请先启动本机 Harness。',
            ),
          ])
        else if (provider == null && message != null)
          SettingsBlock('模型状态', [
            Semantics(
              liveRegion: true,
              child: Text(message!, style: type(14, color: danger)),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(onPressed: _load, child: const Text('重试')),
            ),
          ])
        else if (provider == null)
          const LinearProgressIndicator(semanticsLabel: '读取模型设置')
        else ...[
          SettingsBlock('默认设置', [
            SettingsRow(
              '设备默认模型',
              '影响跟随默认模型的智能体和后续本机任务',
              control: DecoratedBox(
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: line),
                ),
                child: DropdownButton<String>(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  borderRadius: BorderRadius.circular(14),
                  itemHeight: null,
                  icon: Icon(LucideIcons.chevronDown, size: 16, color: forest),
                  key: const ValueKey('default-model'),
                  isExpanded: true,
                  value: provider!.mode,
                  style: type(14, color: forest),
                  underline: const SizedBox.shrink(),
                  items: [
                    DropdownMenuItem(
                      value: 'local_gguf',
                      child: Text(localModel, overflow: TextOverflow.ellipsis),
                    ),
                    DropdownMenuItem(
                      value: 'openai',
                      child: Text(
                        configured ? provider!.model : '兼容接口',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) {
                          if (v != null) _choose(v);
                        },
                ),
              ),
            ),
          ]),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(message!, style: type(13, color: danger)),
              ),
            ),
          SettingsBlock(
            '可用模型',
            [
              SettingsRow(
                localModel,
                '本地模型 · GGUF${model == null || model.size == 0 ? '' : ' · ${(model.size / 1000000000).toStringAsFixed(2)} GB'}',
                icon: _icon(LucideIcons.cpu, forest, tint),
                value: ready
                    ? '已就绪'
                    : model?.stage == InstallStage.MISSING
                    ? '未安装'
                    : '安装中',
                valueColor: ready ? teal : muted,
                action: () => modelSettings(context, s),
              ),
              SettingsRow(
                configured ? provider!.model : '兼容接口',
                configured ? '接口 · $endpoint' : '设置服务地址、模型和密钥',
                icon: _icon(
                  LucideIcons.cloud,
                  Theme.of(context).colorScheme.primary,
                  Theme.of(context).colorScheme.secondaryContainer,
                ),
                value: configured ? '已配置' : '未配置',
                valueColor: configured ? teal : muted,
                action: _api,
              ),
            ],
            action: TextButton.icon(
              onPressed: _api,
              icon: Icon(
                configured ? LucideIcons.pencil : LucideIcons.plus,
                size: 15,
              ),
              label: Text(configured ? '编辑接口' : '添加接口'),
            ),
          ),
          if (state.book.inferenceUsage.isNotEmpty ||
              (s.view?.inferenceUsage.isNotEmpty ?? false))
            SettingsBlock('本机模型用量', [
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  '按成员、模型和任务查看',
                  style: type(15, weight: FontWeight.w600),
                ),
                subtitle: Text(
                  '当前账号和本机工作区各最近 512 次调用',
                  style: type(13, color: subtle),
                ),
                children: [
                  InferenceUsage([
                    ...state.book.inferenceUsage,
                    ...?s.view?.inferenceUsage,
                  ]),
                ],
              ),
            ]),
          InferenceQueueList(s),
          SettingsBlock('智能体使用情况', [
            if (state.book.agents.isEmpty)
              const SettingsRow('还没有智能体', '添加智能体后，可以单独选择模型。'),
            for (final agent in state.book.agents) widget.agentRow(agent),
          ]),
          const SizedBox(height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(LucideIcons.shieldCheck, size: 17),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '切换模型只影响后续请求。模型不可用时暂停，不会自动切换到外部接口。',
                  style: type(13, color: subtle),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
