import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import '../diagnostics.dart';

enum LoginPhase {
  restoring,
  ready,
  authorizing,
  signingOut,
  signOutFailed,
  signedIn,
}

class LoginPage extends StatelessWidget {
  const LoginPage({
    super.key,
    required this.session,
    required this.phase,
    required this.problem,
    required this.onLogin,
    required this.onCancel,
    required this.onRetry,
  });

  final LocalSession session;
  final LoginPhase phase;
  final AuthProblem? problem;
  final VoidCallback onLogin, onCancel, onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final banner = !wide && constraints.maxHeight >= 590;
        final form = SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 36 : 26),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 348),
                child: StreamBuilder<void>(
                  stream: session.changes,
                  builder: (context, _) => _content(context),
                ),
              ),
            ),
          ),
        );
        return wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Expanded(flex: 44, child: Coast()),
                  Expanded(flex: 56, child: form),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (banner)
                    SizedBox(
                      height: constraints.maxHeight * .26,
                      child: const Coast(),
                    ),
                  Expanded(child: form),
                ],
              );
      },
    ),
  );

  Widget _content(BuildContext context) {
    final waiting = phase == LoginPhase.authorizing;
    final ready = phase == LoginPhase.ready;
    final retryLogout = phase == LoginPhase.signOutFailed;
    final upgrade = ready && session.legacy;
    Future<void> update() async {
      final agreed = await confirm(
        context,
        '升级本机服务？',
        '旧版可能上传任务。升级会停止空闲的旧服务并备份本机数据库，已有任务会保留。完成后旧版将无法打开新版数据库。',
        '确认升级',
      );
      if (!context.mounted || !agreed) return;
      await session.connect(upgrade: true);
      if (context.mounted && session.online) onRetry();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              decoration: BoxDecoration(
                color: sidebar,
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.all(5),
              child: const Brand(onDark: true, size: 27),
            ),
            const SizedBox(width: 11),
            Flexible(
              child: Text(
                'OnAgents',
                style: type(
                  26,
                  weight: FontWeight.w700,
                ).copyWith(letterSpacing: -1),
              ),
            ),
          ],
        ),
        const SizedBox(height: 38),
        Text(switch (phase) {
          LoginPhase.signOutFailed => '退出未完成',
          LoginPhase.signingOut => '退出登录',
          _ => '登录',
        }, style: type(29, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(switch (phase) {
          LoginPhase.signOutFailed => '本机仍可能保留登录状态。请检查存储权限后重试。',
          LoginPhase.signingOut => '正在清除这台设备的登录状态。',
          LoginPhase.authorizing => '在浏览器中完成授权后，应用将自动登录。',
          _ => upgrade ? '旧版 Harness 可能上传任务，请先升级再登录。' : '连接你的设备，与智能体一起工作。',
        }, style: type(15, color: subtle, height: 1.6)),
        const SizedBox(height: 26),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xff192825),
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 50),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            onPressed: switch (phase) {
              LoginPhase.ready =>
                upgrade
                    ? update
                    : session.online || session.embedded
                    ? onLogin
                    : null,
              LoginPhase.signOutFailed => onRetry,
              _ => null,
            },
            icon: ready || retryLogout
                ? Icon(
                    retryLogout
                        ? LucideIcons.logOut
                        : upgrade
                        ? LucideIcons.arrowUpCircle
                        : kGithubMarkIcon,
                    size: 21,
                  )
                : const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
            label: Text(
              switch (phase) {
                LoginPhase.ready => upgrade ? '升级本机服务' : '使用 GitHub 登录',
                LoginPhase.authorizing => '正在等待 GitHub 授权',
                LoginPhase.signingOut => '正在退出登录',
                LoginPhase.signOutFailed => '重试退出登录',
                _ => '正在恢复登录',
              },
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (upgrade && session.error.contains('仍在工作'))
          Text(session.error, style: type(13, color: subtle)),
        if (waiting)
          Center(
            child: TextButton(onPressed: onCancel, child: const Text('取消登录')),
          ),
        if (problem != null && problem != AuthProblem.cancelled && ready) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(_message(problem!), style: type(14, color: danger)),
          ),
          if (problem == AuthProblem.network)
            TextButton(onPressed: onRetry, child: const Text('重新检查登录状态')),
        ],
        if (ready &&
            ((problem != null && problem != AuthProblem.cancelled) ||
                (!session.online &&
                    !session.connecting &&
                    session.error.isNotEmpty)))
          TextButton(
            onPressed: () => showDiagnostics(
              context,
              DiagnosticReport.capture(
                session,
                login: problem == AuthProblem.cancelled ? null : problem,
              ),
            ),
            child: const Text('查看诊断报告'),
          ),
        const SizedBox(height: 35),
        Divider(),
        const SizedBox(height: 18),
        Builder(
          builder: (context) {
            final label = session.online
                ? '已就绪'
                : session.connecting
                ? '正在启动'
                : session.legacy
                ? '需要升级'
                : session.stopped
                ? '已停止'
                : '未连接';
            final color = session.online
                ? teal
                : session.connecting
                ? amber
                : muted;
            return Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Dot(color, size: 8),
                  const SizedBox(width: 9),
                  Flexible(
                    child: Text(
                      '本机 Harness · $label',
                      style: type(13, color: subtle),
                    ),
                  ),
                  if (ready &&
                      !session.online &&
                      !session.connecting &&
                      !session.stopped &&
                      !session.legacy &&
                      session.error.isNotEmpty)
                    TextButton(
                      onPressed: () async {
                        await session.connect();
                        if (context.mounted && session.online) onRetry();
                      },
                      child: const Text('重试连接'),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  String _message(AuthProblem problem) => switch (problem) {
    AuthProblem.unavailable => '暂时无法连接登录服务，请检查应用版本后重试。',
    AuthProblem.browser => '无法打开授权页面，请检查默认浏览器并重试。',
    AuthProblem.denied => '尚未获得 GitHub 授权，请重新登录。',
    AuthProblem.timeout => '授权等待超时，请重新登录。',
    AuthProblem.network => '无法验证登录状态，请检查网络连接。',
    AuthProblem.expired => '登录已过期，请再次使用 GitHub 登录。',
    AuthProblem.storage => '无法更新本机登录状态，请检查设备存储和权限。',
    AuthProblem.cleanup => '请重试退出登录，以清除本机登录状态。',
    AuthProblem.invalid => '无法确认本次授权，请重新登录。',
    AuthProblem.cancelled => '',
  };
}
