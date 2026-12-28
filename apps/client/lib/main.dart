import 'package:flutter/material.dart' hide Action;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'design.dart';
import 'workspace.dart';
import 'local/page.dart';
import 'local/transport.dart';
import 'session.dart' show remoteUrl;

void main() => runApp(const ProviderScope(child: OnAgents()));

class OnAgents extends StatefulWidget {
  const OnAgents({super.key});
  @override
  State<OnAgents> createState() => _OnAgentsState();
}

class _OnAgentsState extends State<OnAgents> {
  late final _router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        redirect: (_, _) =>
            localAvailable && remoteUrl.isEmpty ? '/local' : '/room/weekly',
      ),
      if (localAvailable)
        GoRoute(path: '/local', builder: (_, _) => const LocalPage()),
      GoRoute(
        path: '/room/:room',
        pageBuilder: (ctx, state) => NoTransitionPage(
          key: const ValueKey('workspace'),
          child: WorkspacePage(state.pathParameters['room']!),
        ),
      ),
    ],
  );
  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    title: 'OnAgents',
    theme: buildTheme(),
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: _router,
  );
}
