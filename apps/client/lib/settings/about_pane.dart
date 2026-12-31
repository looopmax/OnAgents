import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'widgets.dart';

class AboutPane extends StatelessWidget {
  const AboutPane({super.key, this.dataDirOverride});
  final String? dataDirOverride;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 720;
    final dataDir = resolveHostDataDir(override: dataDirOverride);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 28, 18, narrow ? 16 : 28, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsPaneLead('版本、本机数据目录与主要配置文件说明。'),
              SettingsCard(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Center(child: Brand(size: 34)),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                'OnAgents',
                                style: type(20, weight: FontWeight.w700),
                              ),
                              const Label('0.6.0'),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '用自己的电脑和手机，组建一支个人智能体团队。成员可以提问、分工、互相审阅，最后交付一份可追溯的成果。',
                            style: type(13, color: subtle, height: 1.6),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SettingsCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          LucideIcons.folderOpen,
                          size: 18,
                          color: accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '本机数据目录',
                            style: type(15, weight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: line),
                      ),
                      child: SelectableText(
                        dataDir ?? '无法确定本机用户目录',
                        style: type(12.5, color: body, height: 1.5),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    for (final item in const [
                      (
                        LucideIcons.brainCircuit,
                        'model-provider.json',
                        '模型接口配置（0600）：OpenAI 兼容接口或本地 GGUF 模式',
                      ),
                      (
                        LucideIcons.shieldCheck,
                        'supabase-account.json',
                        'Supabase 账号会话（0600）：登录后由 Host 热加载并自动续期',
                      ),
                      (
                        LucideIcons.database,
                        'workspace.sqlite3',
                        '本机成员、小组、任务原文、草稿与历史记录',
                      ),
                      (LucideIcons.server, 'hosts.sqlite3', '设备身份、信任库与跨设备投递记录'),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(item.$1, size: 17, color: subtle),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$2,
                                    style: type(13, weight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.$3,
                                    style: type(12, color: subtle, height: 1.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '配置与凭据保存在本机数据目录中，不会上传到第三方服务器。',
                style: type(12, color: subtle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
