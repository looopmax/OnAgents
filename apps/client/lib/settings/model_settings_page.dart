import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'rows.dart';
import 'model_picker.dart';

class _ProviderPreset {
  const _ProviderPreset(this.name, this.baseUrl);
  final String name, baseUrl;
}

const _presets = [
  _ProviderPreset('OpenAI', 'https://api.openai.com/v1'),
  _ProviderPreset('DeepSeek', 'https://api.deepseek.com/v1'),
  _ProviderPreset('Moonshot', 'https://api.moonshot.cn/v1'),
  _ProviderPreset('Ollama 本机', 'http://127.0.0.1:11434/v1'),
];

/// Owned by one settings window. Never retain the key or unvalidated URLs.
class ModelEditorDraft {
  ({
    String url,
    String name,
    int position,
    String source,
    bool makeCurrent,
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
  const ModelSettingsPage({
    super.key,
    this.makeDefault = false,
    this.draft,
    this.load = loadModelProviderSettings,
    this.fetch = fetchProviderModels,
  });
  final Future<ModelProviderSettings> Function() load;
  final Future<List<String>> Function(ModelProviderSettings) fetch;

  final bool makeDefault;
  final ModelEditorDraft? draft;

  @override
  State<ModelSettingsPage> createState() => _ModelSettingsPageState();
}

class _ModelSettingsPageState extends State<ModelSettingsPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  int position = 0;
  bool makeCurrent = true;
  bool fetching = false;
  String catalogError = '';
  List<ModelProviderSettings> get entries => [
    original!,
    ...original!.providers,
  ];
  bool get configured => original!.apiKey.isNotEmpty;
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
  bool get busy => saving || checking || fetching;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _requestAccess() async {
    if (!await confirm(
          context,
          '请求访问模型密钥？',
          'macOS 将核对本机服务对已保存的模型接口和密钥的访问权限。取消会保留原配置。',
          '请求系统授权',
        ) ||
        !mounted) {
      return;
    }
    setState(() => checking = true);
    final ok = await requestProviderAccess();
    if (!mounted) return;
    setState(() => checking = false);
    if (ok) await _load();
  }

  Future<void> _load() async {
    late final ModelProviderSettings s;
    try {
      s = await widget.load();
    } catch (_) {
      if (mounted) setState(() => status = '无法读取系统钥匙串，请解锁设备后重试。');
      return;
    }
    if (!mounted) return;
    setState(() {
      original = s;
      final draft = widget.draft?._values;
      if (draft != null &&
          draft.position < entries.length &&
          (draft.position < 0 ||
              entries[draft.position].baseUrl == draft.source)) {
        _fill(draft.position);
        name.text = draft.name;
        url.text = draft.url;
        key.clear();
        model.text = draft.model;
        tokens.text = draft.tokens;
        timeout.text = draft.timeout;
        temperature = draft.temperature;
        makeCurrent = widget.makeDefault || draft.makeCurrent;
        useApi = widget.makeDefault || draft.useApi;
        edited = true;
      } else {
        _fill(0);
      }
    });
  }

  void _fill(int index) {
    position = index;
    final s = index < 0 ? ModelProviderSettings() : entries[index];
    name.text = s.providerName;
    url.text = s.baseUrl;
    key.text = s.apiKey;
    model.text = index < 0 || !configured ? '' : s.model;
    tokens.text = '${s.maxTokens}';
    timeout.text = '${s.timeoutSecs}';
    temperature = s.temperature.clamp(0, 2).toDouble();
    useApi = widget.makeDefault || original!.mode == 'openai';
    makeCurrent = index == 0 || widget.makeDefault;
    status = catalogError = '';
    hidden = true;
    edited = false;
  }

  Future<void> _select(int? index) async {
    if (index == null || busy || index == position) return;
    if (edited &&
        !await confirm(context, '放弃未保存的修改？', '切换服务商会清除当前表单中未保存的修改。', '继续切换')) {
      return;
    }
    if (!mounted || busy) return;
    widget.draft?.clear();
    form.currentState?.reset();
    setState(() => _fill(index));
  }

  Future<void> _fetch() async {
    final error =
        _urlProblem(url.text) ??
        (key.text.trim().isEmpty ? null : _secretProblem(key.text));
    if (error != null) {
      setState(() => catalogError = error);
      return;
    }
    setState(() {
      fetching = true;
      status = catalogError = '';
    });
    try {
      final ids = await widget.fetch(
        ModelProviderSettings(
          providerName: name.text.trim(),
          baseUrl: url.text.trim(),
          apiKey: key.text.trim(),
          timeoutSecs: int.tryParse(timeout.text) ?? 30,
        ),
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final choice = await showDialog<String>(
        context: context,
        builder: (_) => ModelPicker(models: ids, selected: model.text.trim()),
      );
      if (choice != null && mounted) {
        model.text = choice;
        edited = true;
      }
    } on ModelCatalogException catch (e) {
      if (mounted) setState(() => catalogError = e.message);
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  @override
  void dispose() {
    if (edited && widget.draft != null) {
      widget.draft!._values = (
        name: name.text,
        position: position,
        makeCurrent: makeCurrent,
        source: position < 0 ? '' : entries[position].baseUrl,
        url: _urlProblem(url.text) == null ? url.text : '',
        model: model.text,
        tokens: tokens.text,
        timeout: timeout.text,
        temperature: temperature,
        useApi: useApi,
      );
    }
    for (final field in [name, url, key, model, tokens, timeout]) {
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
    if (_urlProblem(url.text) == null) {
      final next = Uri.parse(url.text.trim());
      for (final entry in entries) {
        if (value.trim() != entry.apiKey) continue;
        final old = Uri.tryParse(entry.baseUrl);
        if (old?.scheme != next.scheme || old?.authority != next.authority) {
          return '服务地址已更换。请使用新服务的密钥。';
        }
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
      providerName: name.text.trim(),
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
    if (makeCurrent &&
        (useApi || configured) &&
        ((useApi && original!.mode != 'openai') ||
            original!.baseUrl != s.baseUrl ||
            original!.apiKey.isEmpty)) {
      final proceed = await confirm(
        context,
        useApi ? '将接口设为默认模型？' : '切换当前接口？',
        !useApi
            ? '使用接口的智能体会把之后的消息和近期对话交给 ${Uri.parse(s.baseUrl).host}。设备默认模型将使用本地模型。'
            : '跟随设备默认模型的智能体会把之后的消息和近期对话交给 ${Uri.parse(s.baseUrl).host}。本机任务也将使用此接口。',
        '确认保存',
      );
      if (!mounted || !proceed) return;
    }
    setState(() => saving = true);
    final error = await saveModelProviderSettings(
      original!.editProvider(position, s, activate: makeCurrent),
    );
    if (!mounted) return;
    if (error == null) {
      edited = false;
      widget.draft?.clear();
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(makeCurrent ? '模型设置已保存，将用于后续请求。' : '服务商已保存，当前接口保持不变。'),
        ),
      );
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
          '将删除「${entries[position].displayName}」的配置和密钥。',
          '移除接口',
        ) ||
        !mounted) {
      return;
    }
    setState(() => saving = true);
    final error = position == 0
        ? await removeModelProviderSettings()
        : await saveModelProviderSettings(
            original!.withProviders(
              [...original!.providers]..removeAt(position - 1),
            ),
          );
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
      status = catalogError = '';
    });
    final response = await testOpenAiModelConnection(s);
    if (!mounted) return;
    setState(() {
      checking = false;
      success = response['ok'] == true;
      final code = response['status'];
      status = success
          ? '连接成功，已收到模型的流式回复。'
          : code == 429
          ? response['message'] as String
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
        SettingsBlock('服务商', [
          if (configured) ...[
            if (position >= 0)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: busy ? null : () => _select(-1),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('添加服务商'),
                ),
              ),
            DropdownButton<int>(
              isExpanded: true,
              value: position,
              items: [
                for (final (i, p) in entries.indexed)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${i == 0 ? "当前 · " : ""}${p.displayName} · ${p.model}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (position < 0)
                  const DropdownMenuItem(value: -1, child: Text('＋ 添加服务商')),
              ],
              onChanged: busy ? null : _select,
            ),
            if (position != 0)
              SettingsRow(
                '切换到此服务商',
                makeCurrent ? '保存后，使用接口的智能体将切换到此服务。' : '只保存配置，保留当前接口。',
                control: Switch(
                  value: makeCurrent,
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          edited = true;
                          makeCurrent = v;
                        }),
                ),
              ),
          ],
          const SizedBox(height: 12),
          TextFormField(
            controller: name,
            enabled: !busy,
            onChanged: _markEdited,
            maxLength: 64,
            decoration: const InputDecoration(
              labelText: '服务商名称（选填）',
              hintText: '默认使用服务地址的主机名',
              counterText: '',
            ),
          ),
        ]),
        SettingsBlock('连接信息', [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            child: Column(
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ListenableBuilder(
                    listenable: url,
                    builder: (context, _) => Wrap(
                      runSpacing: 4,
                      spacing: 8,
                      children: [
                        for (final preset in _presets)
                          ChoiceChip(
                            selected: url.text.trim() == preset.baseUrl,
                            showCheckmark: false,
                            label: Text(preset.name),
                            onSelected: busy
                                ? null
                                : (_) {
                                    if (url.text.trim() != preset.baseUrl) {
                                      key.clear();
                                      model.clear();
                                    }
                                    url.text = preset.baseUrl;
                                    if (preset.name == 'Ollama 本机' &&
                                        key.text.isEmpty) {
                                      key.text = 'ollama';
                                    }
                                    catalogError = '';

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
                    model.clear();
                    setState(() {
                      hidden = true;
                      catalogError = '';
                    });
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
                  onChanged: (v) {
                    _markEdited(v);
                    if (catalogError.isNotEmpty) {
                      setState(() => catalogError = '');
                    }
                  },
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
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    icon: const Icon(Icons.refresh, size: 17),
                    label: Text(fetching ? '正在获取…' : '获取模型列表'),
                    onPressed: busy ? null : _fetch,
                  ),
                ),
                if (catalogError.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(catalogError, style: type(13, color: danger)),
                  ),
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
          if (makeCurrent)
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
        if (configured && position == 0 && entries.length > 1)
          const Text('如需移除当前服务商，请先切换到其他服务商。'),
        if (configured &&
            position >= 0 &&
            (position != 0 || entries.length == 1)) ...[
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
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: busy ? null : _load,
                      child: Text('$status  重试'),
                    ),
                    FilledButton(
                      onPressed: busy ? null : _requestAccess,
                      child: Text(checking ? '正在请求…' : '检查模型密钥访问权限'),
                    ),
                  ],
                ),
              ),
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
