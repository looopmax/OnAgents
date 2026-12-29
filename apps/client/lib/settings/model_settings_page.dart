import 'package:flutter/material.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

class ModelSettingsPage extends StatefulWidget {
  const ModelSettingsPage({super.key});

  @override
  State<ModelSettingsPage> createState() => _ModelSettingsPageState();
}

class _ModelSettingsPageState extends State<ModelSettingsPage> {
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
    final s = await loadModelProviderSettings();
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

  ModelProviderSettings? _collect({required bool requireOpenAiFields}) {
    final maxT = int.tryParse(maxTokens.text.trim()) ?? -1;
    final timeoutT = int.tryParse(timeoutSecs.text.trim()) ?? -1;
    if (maxT <= 0 || timeoutT <= 0) {
      _show('max_tokens 或超时秒数不是有效整数', ok: false);
      return null;
    }
    if (requireOpenAiFields && mode == 'openai') {
      if (baseUrl.text.trim().isEmpty || model.text.trim().isEmpty || apiKey.text.trim().isEmpty) {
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
    final err = await saveModelProviderSettings(s);
    if (!mounted) return;
    setState(() {
      busySave = false;
      if (err == null) {
        _show('已保存到本机 Host 并约 1 秒内自动热生效（无需重启 Host）。本机 Harness 工作台任务和线上协调器派发的任务都会使用当前模型配置。', ok: true);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: paper,
      appBar: AppBar(
        backgroundColor: sidebar,
        foregroundColor: navText,
        title: const Text('模型接口设置'),
      ),
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: line),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Harness 模型提供方', style: type(20, weight: FontWeight.w600)),
                          const SizedBox(height: 6),
                          Text(
                            '模型调用统一使用 OpenAI /chat/completions SSE 流式协议（OpenAI、DeepSeek、Moonshot、Ollama、vLLM 等均可接入），生成时正文边收边更新。保存后本机 Host 约 1 秒内热加载，无需重启进程。',
                            style: type(12, color: subtle, height: 1.5),
                          ),
                          const SizedBox(height: 18),
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'openai', label: Text('OpenAI 兼容接口'), icon: Icon(Icons.cloud_outlined, size: 18)),
                              ButtonSegment(value: 'local_gguf', label: Text('本地 GGUF 模型'), icon: Icon(Icons.memory, size: 18)),
                            ],
                            selected: {mode},
                            onSelectionChanged: (s) => setState(() {
                              mode = s.first;
                              resultText = null;
                            }),
                          ),
                          const SizedBox(height: 18),
                          if (mode == 'openai') ...[
                            TextField(
                              controller: baseUrl,
                              decoration: const InputDecoration(
                                labelText: 'Base URL',
                                hintText: 'https://api.openai.com/v1',
                                helperText: '示例：https://api.deepseek.com/v1、https://api.moonshot.cn/v1、http://127.0.0.1:11434/v1（可带 /chat/completions 完整路径）',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: apiKey,
                              obscureText: obscureKey,
                              decoration: InputDecoration(
                                labelText: 'API Key',
                                helperText: '本地免鉴权接口（如 Ollama）可填任意占位值（如 ollama）；仅保存在本机 0600 配置文件中',
                                border: const OutlineInputBorder(),
                                suffixIcon: IconButton(
                                  tooltip: obscureKey ? '显示密钥' : '隐藏密钥',
                                  icon: Icon(obscureKey ? Icons.visibility_off : Icons.visibility, size: 18),
                                  onPressed: () => setState(() => obscureKey = !obscureKey),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: model,
                              decoration: const InputDecoration(
                                labelText: '模型名称（Model ID）',
                                hintText: 'gpt-4o-mini / deepseek-chat / qwen-plus',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text('Temperature：${temperature.toStringAsFixed(1)}', style: type(13, weight: FontWeight.w500)),
                            Slider(
                              value: temperature,
                              min: 0,
                              max: 2,
                              divisions: 20,
                              onChanged: (v) => setState(() => temperature = v),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: maxTokens,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(labelText: '最大输出 tokens', border: OutlineInputBorder()),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: timeoutSecs,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(labelText: '请求超时（秒）', border: OutlineInputBorder()),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            Row(
                              children: [
                                Expanded(
                                  child: FilledButton.icon(
                                    style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size.fromHeight(44)),
                                    onPressed: busySave ? null : _save,
                                    icon: const Icon(Icons.save_outlined, size: 18),
                                    label: Text(busySave ? '正在保存…' : '保存并应用到本机 Host'),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                                    onPressed: busyTest ? null : _test,
                                    icon: const Icon(Icons.bolt, size: 18),
                                    label: Text(busyTest ? '正在请求模型…' : '测试接口连接'),
                                  ),
                                ),
                              ],
                            ),
                          ] else
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
                              child: Text(
                                '使用本机已安装的离线 GGUF 模型（Qwen3-1.7B-Q4_K_M.gguf，需开启推理构建并放置模型文件）。点下方按钮可切回本地模型模式。',
                                style: type(13, color: body, height: 1.5),
                              ),
                            ),
                          if (mode == 'local_gguf')
                            Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: accent, minimumSize: const Size.fromHeight(44)),
                                onPressed: busySave ? null : _save,
                                child: const Text('保存并使用本地 GGUF 模式'),
                              ),
                            ),
                          if (resultText != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: resultOk ? tint : danger.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: resultOk ? accent : danger),
                              ),
                              child: SelectableText(resultText!, style: type(12, color: resultOk ? accent : danger, height: 1.5)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
