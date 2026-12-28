import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'local/page.dart';

void main() =>
    runApp(OnAgents(transport: localAvailable ? localTransport() : null));

class OnAgents extends StatelessWidget {
  const OnAgents({super.key, required this.transport});

  final LocalTransport? transport;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'OnAgents',
    theme: buildTheme(),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: transport == null
        ? const _Unavailable()
        : LocalPage(transport: transport),
  );
}

class _Unavailable extends StatelessWidget {
  const _Unavailable();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: paper,
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 370),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Brand(size: 52),
                const SizedBox(height: 22),
                Text('本机服务不可用', style: type(22, weight: FontWeight.w600)),
                const SizedBox(height: 10),
                Text(
                  '当前版本需要本机服务才能运行智能体。请在 Linux 设备上打开 OnAgents 完整安装包中的客户端。',
                  textAlign: TextAlign.center,
                  style: type(14, color: subtle, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
