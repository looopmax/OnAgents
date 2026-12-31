import 'package:flutter/material.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

/// The advertised stdio adapter starts per client. A configured default model
/// is not evidence of an active process or a successful generation.
class AcpDetails extends StatelessWidget {
  const AcpDetails({super.key, required this.service, this.controller = false});

  final AcpService? service;
  final bool controller;

  @override
  Widget build(BuildContext context) {
    if (controller) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text('这台设备仅用于控制，未提供 ACP 服务。', style: type(13, color: subtle)),
      );
    }
    final info = service;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('ACP 服务', style: type(14, weight: FontWeight.w600)),
              if (info != null)
                Text(
                  info.modelReady ? '默认模型已配置' : '默认模型未就绪',
                  style: type(13, color: info.modelReady ? teal : subtle),
                ),
            ],
          ),
          const SizedBox(height: 5),
          if (info == null)
            Text('暂未获取 ACP 服务信息。', style: type(13, color: subtle))
          else ...[
            Text(
              '${info.title} · ${info.version}',
              style: type(14, color: ink),
            ),
            const SizedBox(height: 3),
            Text(
              [
                info.name,
                'ACP v${info.protocolVersion}',
                info.transport,
                if (info.protocolVersion == 1 &&
                    info.supportedProtocolVersions.contains(1) &&
                    info.supportedProtocolVersions.contains(2))
                  'ACP v2（预览）',
                '按需启动',
                if (info.textPrompt) '文本对话',
                if (info.cancellation) '可取消',
                if (info.protocolVersion == 1) '资源引用仅传递名称和地址，不读取内容',
              ].join(' · '),
              style: type(13, color: subtle, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }
}
