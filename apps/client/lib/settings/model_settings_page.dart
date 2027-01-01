import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'rows.dart';

class _ProviderPreset {
  const _ProviderPreset(this.name, this.baseUrl, this.model);
  final String name, baseUrl, model;
}

const _presets = [
  _ProviderPreset('OpenAI', 'https://api.openai.com/v1', 'gpt-4o-mini'),
  _ProviderPreset('DeepSeek', 'https://api.deepseek.com/v1', 'deepseek-chat'),
  _ProviderPreset('Moonshot', 'https://api.moonshot.cn/v1', 'moonshot-v1-8k'),
  _ProviderPreset('Ollama 本机', 'http://127.0.0.1:11434/v1', 'qwen2.5:7b'),
];

/// Owned by one settings window. Never retain the key or unvalidated URLs.
class ModelEditorDraft {
  ({
    String url,
    String model,
    String tokens,
    String timeout,
    double temperature,
    bool useApi,
  })?
  _values;

  void clear() => _values = null;
}

/// The API can be configured without making it the default for other agents.
class ModelSettingsPage extends StatefulWidget {
  const ModelSettingsPage({super.key, this.makeDefault = false, this.draft});

  final bool makeDefault;
  final ModelEditorDraft? draft;

  @override
  State<ModelSettingsPage> createState() => _ModelSettingsPageState();
}

class _ModelSettingsPageState extends State<ModelSettingsPage> {
  final form = GlobalKey<FormState>();
  final url = TextEditingController();
  final key = TextEditingController();
  final model = TextEditingController();
  final tokens = TextEditingController();
  final timeout = TextEditingController();
  ModelProviderSettings? original;
  bool edited = false;
  bool useApi = false;
  double temperature = .7;
  bool hidden = true;
  bool saving = false;
  bool checking = false;
  bool success = false;
  String status = '';
  bool get busy => saving || checking;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    late final ModelProviderSettings s;
    try {
      s = await loadModelProviderSettings();
    } catch (_) {
      if (mounted) setState(() => status = '无法读取系统钥匙串，请解锁设备后重试。');
      return;
    }
    if (!mounted) return;
    setState(() {
      original = s;
      final draft = widget.draft?._values;
      useApi = widget.makeDefault || (draft?.useApi ?? s.mode == 'openai');
      url.text = draft?.url ?? s.baseUrl;
      key.text = draft == null ? s.apiKey : '';
      model.text = draft?.model ?? s.model;
      tokens.text = draft?.tokens ?? '${s.maxTokens}';
      timeout.text = draft?.timeout ?? '${s.timeoutSecs}';
      temperature = draft?.temperature ?? s.temperature.clamp(0, 2).toDouble();
    });
  }

  @override
  void dispose() {
    if (edited && widget.draft != null) {
      widget.draft!._values = (
        url: _urlProblem(url.text) == null ? url.text : '',
        model: model.text,
        tokens: tokens.text,
        timeout: timeout.text,
        temperature: temperature,
        useApi: useApi,
      );
    }
    for (final field in [url, key, model, tokens, timeout]) {
      field.dispose();
    }
    super.dispose();
  }

  void _markEdited(String _) {
    edited = true;
  }

  String? _urlProblem(String? value) {
    final uri = Uri.tryParse(value?.trim() ?? '');
    if (uri == null ||
        !{'https', 'http'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return '请输入完整的 HTTP 或 HTTPS 服务地址，不要在地址中填写密钥。';
    }
    return null;
  }

  String? _secretProblem(String? value) {
    if (value == null ||
        value.trim().isEmpty ||
        value.contains(RegExp(r'[\r\n]'))) {
      return '请填写接口密钥。本地免密服务可填写本机服务名。';
    }
    if (value.trim() == original?.apiKey &&
        url.text.trim() != original?.baseUrl &&
        _urlProblem(url.text) == null) {
      final old = Uri.tryParse(original!.baseUrl);
      final next = Uri.parse(url.text.trim());
      if (old?.scheme != next.scheme || old?.authority != next.authority) {
        return '服务地址已更换。请使用新服务的密钥。';
      }
    }
    return null;
  }

  ModelProviderSettings? _collect() {
    if (busy || !form.currentState!.validate()) return null;
    final max = int.tryParse(tokens.text.trim()) ?? 0;
    final seconds = int.tryParse(timeout.text.trim()) ?? 0;
    if (max < 16 || max > 8192 || seconds < 5 || seconds > 900) {
      setState(() {
        status = '高级设置中，最大输出需为 16 到 8192，超时需为 5 到 900 秒。';
        success = false;
      });
      return null;
    }
    return ModelProviderSettings(
      mode: useApi ? 'openai' : 'local_gguf',
      baseUrl: url.text.trim(),
      apiKey: key.text.trim(),
      model: model.text.trim(),
      temperature: temperature,
      maxTokens: max,
      timeoutSecs: seconds,
    );
  }

  Future<void> _save() async {
    final s = _collect();
    if (s == null) return;
    if (useApi &&
        (original!.mode != 'openai' ||
            original!.baseUrl != s.baseUrl ||
            original!.apiKey.isEmpty)) {
      final proceed = await confirm(
        context,
        '将接口设为默认模型？',
        '跟随设备默认模型的智能体会把之后的消息和近期对话交给 ${Uri.parse(s.baseUrl).host}。本机任务也将使用此接口。',
        '确认保存',
      );
      if (!mounted || !proceed) return;
    }
    setState(() => saving = true);
    final error = await saveModelProviderSettings(s);
    if (!mounted) return;
    if (error == null) {
      edited = false;
      widget.draft?.clear();
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('模型设置已保存，将用于后续请求。')));
      return;
    }
    setState(() {
      saving = false;
      success = false;
      status = error;
    });
  }

  Future<void> _remove() async {
    if (!await confirm(
          context,
          '移除模型接口？',
          '将删除这台设备保存的接口配置和密钥。之后使用接口的智能体需要重新配置。',
          '移除接口',
        ) ||
        !mounted) {
      return;
    }
    setState(() => saving = true);
    final error = await removeModelProviderSettings();
    if (!mounted) return;
    if (error == null) {
      edited = false;
      widget.draft?.clear();
      Navigator.pop(context);
      return;
    }
    setState(() {
      status = error;
      saving = false;
      success = false;
    });
  }

  Future<void> _test() async {
    final s = _collect();
    if (s == null) return;
    setState(() {
      checking = true;
      status = '';
    });
    final response = await testOpenAiModelConnection(s);
    if (!mounted) return;
    setState(() {
      checking = false;
      success = response['ok'] == true;
      final code = response['status'];
      status = success
          ? '连接成功，已收到模型的流式回复。'
          : code == 401 || code == 403
          ? '接口未授权，请检查密钥和模型权限。'
          : '没有收到有效回复，请检查服务地址、模型名称和网络。';
    });
  }

  Widget _body() => Form(
    key: form,
    onChanged: () {
      if (status.isNotEmpty) setState(() => status = '');
    },
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('模型接口', style: type(24, weight: FontWeight.w700)),
        ),
        const SizedBox(height: 8),
        Text(
          '连接支持 OpenAI 对话协议的服务。密钥只保存在这台设备上。',
          style: type(14, color: subtle, height: 1.6),
        ),
        SettingsBlock('连接信息', [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ListenableBuilder(
                    listenable: Listenable.merge([url, model]),
                    builder: (context, _) => Wrap(
                      runSpacing: 4,
                      spacing: 8,
                      children: [
                        for (final preset in _presets)
                          ChoiceChip(
                            selected:
                                url.text.trim() == preset.baseUrl &&
                                model.text.trim() == preset.model,
                            showCheckmark: false,
                            label: Text(preset.name),
                            onSelected: busy
                                ? null
                                : (_) {
                                    if (url.text.trim() != preset.baseUrl) {
                                      key.clear();
                                    }
                                    url.text = preset.baseUrl;
                                    model.text = preset.model;
                                    setState(() {
                                      hidden = true;
                                      status = '';
                                      edited = true;
                                    });
                                  },
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: url,
                  onChanged: (_) {
                    edited = true;
                    key.clear();
                    if (!hidden) setState(() => hidden = true);
                  },
                  validator: _urlProblem,
                  enabled: !busy,
                  autocorrect: false,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: '服务地址',
                    hintText: 'https://api.openai.com/v1',
                    errorMaxLines: 8,
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: key,
                  enabled: !busy,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: hidden,
                  validator: _secretProblem,
                  decoration: InputDecoration(
                    labelText: '接口密钥',
                    hintText: 'API Key',
                    errorMaxLines: 8,
                    suffixIcon: IconButton(
                      tooltip: hidden ? '显示密钥' : '隐藏密钥',
                      icon: Icon(
                        hidden ? LucideIcons.eye : LucideIcons.eyeOff,
                        size: 17,
                      ),
                      onPressed: () => setState(() => hidden = !hidden),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: model,
                  onChanged: _markEdited,
                  enabled: !busy,
                  autocorrect: false,
                  validator: (s) =>
                      s == null || s.trim().isEmpty ? '请填写服务商提供的模型名称。' : null,
                  decoration: const InputDecoration(
                    labelText: '模型名称',
                    hintText: '模型 ID',
                    errorMaxLines: 5,
                  ),
                ),
              ],
            ),
          ),
          SettingsRow(
            '设为设备默认模型',
            '关闭后，跟随设备默认的智能体使用本地模型。',
            control: Switch(
              value: useApi,
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      edited = true;
                      useApi = v;
                    }),
            ),
          ),
        ]),
        SettingsBlock('', [
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 12),
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text('高级设置', style: type(16, weight: FontWeight.w600)),
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  '随机性  ${temperature.toStringAsFixed(1)}',
                  style: type(14),
                ),
              ),
              Slider(
                value: temperature,
                max: 2,
                divisions: 20,
                semanticFormatterCallback: (v) => '随机性 ${v.toStringAsFixed(1)}',
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        edited = true;
                        temperature = v;
                      }),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, bounds) {
                  final stack =
                      bounds.maxWidth <
                      MediaQuery.textScalerOf(context).scale(14) * 30;
                  final width = stack
                      ? bounds.maxWidth
                      : (bounds.maxWidth - 16) / 2;
                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      for (final (controller, label, unit) in [
                        (tokens, '最大输出', 'tokens'),
                        (timeout, '超时', '秒'),
                      ])
                        SizedBox(
                          width: width,
                          child: TextField(
                            controller: controller,
                            onChanged: _markEdited,
                            enabled: !busy,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: label,
                              suffixText: unit,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ]),
        const SizedBox(height: 24),
        Text(
          '测试连接只会发送一条简短的测试消息，服务商可能计费。',
          style: type(13, color: subtle, height: 1.5),
        ),
        if (status.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                status,
                style: type(14, color: success ? teal : danger),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: busy ? null : _test,
                child: Text(checking ? '正在测试…' : '测试连接'),
              ),
              FilledButton(
                onPressed: busy ? null : _save,
                child: Text(saving ? '正在保存…' : '保存'),
              ),
            ],
          ),
        ),
        if (original?.apiKey.isNotEmpty == true) ...[
          const SizedBox(height: 24),
          const Divider(),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: danger),
            onPressed: busy ? null : _remove,
            icon: const Icon(LucideIcons.trash2, size: 16),
            label: const Text('移除接口'),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: surface,
    appBar: AppBar(
      backgroundColor: Theme.of(context).colorScheme.surface,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      title: Text('模型与推理', style: type(15, weight: FontWeight.w600)),
    ),
    body: SafeArea(
      child: original == null && status.isNotEmpty
          ? Center(
              child: TextButton(onPressed: _load, child: Text('$status  重试')),
            )
          : original == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, bounds) => Align(
                alignment: Alignment.topCenter,
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    bounds.maxWidth < 495 ? 16 : 24,
                    24,
                    bounds.maxWidth < 495 ? 16 : 24,
                    32,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: _body(),
                  ),
                ),
              ),
            ),
    ),
  );
}
