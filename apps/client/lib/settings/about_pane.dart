import 'package:flutter/material.dart';
import 'package:onagents_platform/onagents_platform.dart'
    show resolveHostDataDir;
import 'package:onagents_ui/onagents_ui.dart';

import '../diagnostics.dart' show diagnosticBuild;
import 'rows.dart';

/// Local paths are only shown on request, never added to exported diagnostics.
class AboutRow extends StatelessWidget {
  const AboutRow({super.key, required this.embedded});

  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final directory = embedded ? null : resolveHostDataDir();
    return SettingsRow(
      '关于 OnAgents',
      directory == null ? '应用版本' : '本机数据目录与配置文件',
      value: diagnosticBuild,
      action: directory == null
          ? null
          : () => _showDirectory(context, directory),
    );
  }

  void _showDirectory(BuildContext context, String directory) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('本机数据目录'),
        content: SizedBox(
          width: 460,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(directory, style: type(13)),
              const SizedBox(height: 12),
              const Divider(),
              for (final (name, description) in const [
                ('model-provider.json', '模型接口地址、模型名称和推理参数'),
                ('supabase-account.json', '当前设备的 GitHub 登录会话配置'),
                ('workspace.sqlite3', '工作台成员、任务和成果'),
                ('conversations.sqlite3', '会话、消息和草稿'),
                ('hosts.sqlite3', '设备身份、信任关系和投递记录'),
              ]) ...[
                const SizedBox(height: 10),
                Text(name, style: type(14, weight: FontWeight.w600)),
                Text(description, style: type(13, color: subtle, height: 1.5)),
              ],
              const SizedBox(height: 16),
              Text(
                '这些文件可能包含私密内容，请勿直接分享或复制到其他设备。',
                style: type(13, color: subtle),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
