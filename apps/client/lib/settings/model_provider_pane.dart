import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'widgets.dart';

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

class ModelProviderPane extends StatefulWidget {
  const ModelProviderPane({super.key, this.dataDirOverride});
  final String? dataDirOverride;

  @override
  State<ModelProviderPane> createState() => _ModelProviderPaneState();
}

class _ModelProviderPaneState extends State<ModelProviderPane> {
  late final TextEditingController baseUrl;
  late final TextEditingController apiKey;
  late final TextEditingController model;
  late final TextEditingController maxTokens;
  late final TextEditingController timeoutSecs;

  String mode = 'openai';
  double temperature = 0.7;
  bool obscureKey = true;
  bool loading = true;
  bool busySave = false;
  bool busyTest = false;
  String? resultText;
  bool resultOk = true;

  @override
  void initState() {
    super.initState();
    baseUrl = TextEditingController();
    apiKey = TextEditingController();
    model = TextEditingController();
    maxTokens = TextEditingController();
    timeoutSecs = TextEditingController();
    _load();
  }

  Future<void> _load() async {
    final s = await loadModelProviderSettings(
      dataDirOverride: widget.dataDirOverride,
    );
    if (!mounted) return;
    setState(() {
      mode = s.mode;
      baseUrl.text = s.baseUrl;
      apiKey.text = s.apiKey;
      model.text = s.model;
      maxTokens.text = '${s.maxTokens}';
      timeoutSecs.text = '${s.timeoutSecs}';
      temperature = s.temperature;
      loading = false;
    });
  }

  @override
  void dispose() {
    baseUrl.dispose();
    apiKey.dispose();
    model.dispose();
    maxTokens.dispose();
    timeoutSecs.dispose();
    super.dispose();
  }

  void _applyPreset(_ProviderPreset preset) {
    setState(() {
      baseUrl.text = preset.baseUrl;
      model.text = preset.model;
      resultText = null;
    });
  }

  ModelProviderSettings? _collect({required bool requireOpenAiFields}) {
    final maxT = int.tryParse(maxTokens.text.trim()) ?? -1;
    final timeoutT = int.tryParse(timeoutSecs.text.trim()) ?? -1;
    if (maxT <= 0 || timeoutT <= 0) {
      _show('max_tokens 或超时秒数不是有效整数', ok: false);
      return null;
    }
    if (requireOpenAiFields && mode == 'openai') {
      if (baseUrl.text.trim().isEmpty ||
          model.text.trim().isEmpty ||
          apiKey.text.trim().isEmpty) {
        _show('请填写 Base URL、模型名称和 API Key（本地免鉴权接口可填占位值，如 ollama）', ok: false);
        return null;
      }
    }
    return ModelProviderSettings(
      mode: mode,
      baseUrl: baseUrl.text.trim(),
      apiKey: apiKey.text.trim(),
      model: model.text.trim(),
      temperature: temperature,
      maxTokens: maxT,
      timeoutSecs: timeoutT,
    );
  }

  void _show(String text, {required bool ok}) {
    if (!mounted) return;
    setState(() {
      resultText = text;
      resultOk = ok;
    });
  }

  Future<void> _save() async {
    final s = _collect(requireOpenAiFields: true);
    if (s == null) return;
    setState(() => busySave = true);
    final err = await saveModelProviderSettings(
      s,
      dataDirOverride: widget.dataDirOverride,
    );
    if (!mounted) return;
    setState(() {
      busySave = false;
      if (err == null) {
        _show(
          '已保存到本机 Host，约 1 秒内自动热生效（无需重启 Host）。本机 Harness 工作台任务和线上协调器派发的任务都会使用当前模型配置。',
          ok: true,
        );
      } else {
        _show('保存失败：$err', ok: false);
      }
    });
  }

  Future<void> _test() async {
    final s = _collect(requireOpenAiFields: true);
    if (s == null || mode != 'openai') {
      _show('请先切换到 OpenAI 兼容接口模式并填好参数再测试。', ok: false);
      return;
    }
    setState(() {
      busyTest = true;
      resultText = null;
    });
    final r = await testOpenAiModelConnection(s);
    if (!mounted) return;
    setState(() {
      busyTest = false;
      final ok = r['ok'] == true;
      _show(
        ok
            ? '接口连接成功！模型真实返回：\n${r['message']}\n\n流式返回正常后点击「保存并应用到本机 Host」让本机 Harness 使用该模型。'
            : '连接测试未通过（HTTP ${r['status']}）：\n${r['message']}',
        ok: ok,
      );
    });
  }

  Widget _presetChips() => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final preset in _presets)
        InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => _applyPreset(preset),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: baseUrl.text.trim() == preset.baseUrl ? tint : surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: baseUrl.text.trim() == preset.baseUrl ? accent : line,
              ),
            ),
            child: Text(
              preset.name,
              style: type(
                12,
                color: baseUrl.text.trim() == preset.baseUrl ? accent : body,
                weight: FontWeight.w500,
              ),
            ),
          ),
        ),
    ],
  );

  Widget _buttonRow() => LayoutBuilder(
    builder: (context, limits) {
      final save = FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        onPressed: busySave ? null : _save,
        icon: const Icon(LucideIcons.check, size: 17),
        label: Text(busySave ? '正在保存…' : '保存并应用到本机 Host'),
      );
      final test = OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
        onPressed: busyTest ? null : _test,
        icon: const Icon(LucideIcons.zap, size: 17),
        label: Text(busyTest ? '正在请求模型…' : '测试接口连接'),
      );
      if (limits.maxWidth < 440) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [save, const SizedBox(height: 10), test],
        );
      }
      return Row(
        children: [
          Expanded(child: save),
          const SizedBox(width: 12),
          Expanded(child: test),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 720;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 28, 18, narrow ? 16 : 28, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsPaneLead(
                '统一使用 OpenAI 兼容的 /chat/completions SSE 流式接口，生成时正文边收边更新。保存后本机 Host 约 1 秒内热加载，无需重启进程。',
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 60),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                SettingsCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.brainCircuit,
                            size: 18,
                            color: accent,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '模型提供方',
                            style: type(15, weight: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'openai',
                            label: Text('OpenAI 兼容接口'),
                            icon: Icon(LucideIcons.cloud, size: 16),
                          ),
                          ButtonSegment(
                            value: 'local_gguf',
                            label: Text('本地 GGUF 模型'),
                            icon: Icon(LucideIcons.hardDrive, size: 16),
                          ),
                        ],
                        selected: {mode},
                        onSelectionChanged: (s) => setState(() {
                          mode = s.first;
                          resultText = null;
                        }),
                      ),
                      const SizedBox(height: 18),
                      if (mode == 'openai') ...[
                        SettingsFieldLabel('快捷模板'),
                        _presetChips(),
                        const SizedBox(height: 18),
                        TextField(
                          controller: baseUrl,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Base URL',
                            hintText: 'https://api.openai.com/v1',
                            helperText:
                                '可填写到 /v1，也可带 /chat/completions 完整路径；支持 OpenAI、DeepSeek、Moonshot、Ollama、vLLM 等',
                            helperMaxLines: 2,
                            prefixIcon: Icon(LucideIcons.globe, size: 17),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: apiKey,
                          obscureText: obscureKey,
                          decoration: InputDecoration(
                            labelText: 'API Key',
                            helperText:
                                '本地免鉴权接口（如 Ollama）可填任意占位值（如 ollama）；仅保存在本机 0600 配置文件中',
                            helperMaxLines: 2,
                            prefixIcon: const Icon(
                              LucideIcons.keyRound,
                              size: 17,
                            ),
                            suffixIcon: IconButton(
                              tooltip: obscureKey ? '显示密钥' : '隐藏密钥',
                              icon: Icon(
                                obscureKey
                                    ? LucideIcons.eyeOff
                                    : LucideIcons.eye,
                                size: 18,
                              ),
                              onPressed: () =>
                                  setState(() => obscureKey = !obscureKey),
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: model,
                                decoration: const InputDecoration(
                                  labelText: '模型名称（Model ID）',
                                  hintText:
                                      'gpt-4o-mini / deepseek-chat / qwen-plus',
                                  prefixIcon: Icon(LucideIcons.cpu, size: 17),
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Temperature',
                                style: type(13, weight: FontWeight.w600),
                              ),
                            ),
                            Label(temperature.toStringAsFixed(1)),
                          ],
                        ),
                        Slider(
                          value: temperature,
                          min: 0,
                          max: 2,
                          divisions: 20,
                          activeColor: accent,
                          inactiveColor: line,
                          onChanged: (v) => setState(() => temperature = v),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: maxTokens,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: '最大输出 tokens',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: timeoutSecs,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: '请求超时（秒）',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _buttonRow(),
                      ] else ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: line),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                LucideIcons.info,
                                size: 17,
                                color: subtle,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '使用本机已安装的离线 GGUF 模型（Qwen3-1.7B-Q4_K_M.gguf，需开启推理构建并放置模型文件）。保存后切回本地模型模式。',
                                  style: type(13, color: body, height: 1.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(44),
                          ),
                          onPressed: busySave ? null : _save,
                          child: const Text('保存并使用本地 GGUF 模式'),
                        ),
                      ],
                    ],
                  ),
                ),
                if (resultText != null) ...[
                  const SizedBox(height: 16),
                  SettingsBanner(text: resultText!, ok: resultOk),
                ],
                const SizedBox(height: 16),
                Text(
                  '配置写入本机 Host 数据目录下的 model-provider.json（0600 原子写入）。',
                  style: type(12, color: subtle),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
