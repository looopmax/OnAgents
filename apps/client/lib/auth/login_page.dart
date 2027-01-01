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

typedef EmailLoginCallback =
    Future<bool> Function(
      String email,
      String password, {
      required bool register,
    });

class LoginPage extends StatelessWidget {
  const LoginPage({
    super.key,
    required this.session,
    required this.phase,
    required this.problem,
    required this.onLogin,
    this.onEmail,
    this.onApple,
    this.appleLogin = false,
    required this.onCancel,
    required this.onRetry,
  });

  final LocalSession session;
  final LoginPhase phase;
  final AuthProblem? problem;
  final EmailLoginCallback? onEmail;
  final VoidCallback? onApple;
  final bool appleLogin;
  final VoidCallback onLogin, onCancel, onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final scaled = MediaQuery.textScalerOf(context).scale(16);
        final banner = !wide && constraints.maxHeight >= 590 && scaled <= 20;
        final gutter = wide
            ? 32.0
            : constraints.maxWidth < 380
            ? 16.0
            : 24.0;
        final form = SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(gutter),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 384),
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
                      height: (constraints.maxHeight * .26).clamp(144.0, 240.0),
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
              padding: const EdgeInsets.all(6),
              child: const Brand(onDark: true, size: 28),
            ),
            const SizedBox(width: 12),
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
        const SizedBox(height: 32),
        Text(switch (phase) {
          LoginPhase.signOutFailed => '退出未完成',
          LoginPhase.signingOut => '退出登录',
          _ => '登录',
        }, style: type(29, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(switch (phase) {
          LoginPhase.signOutFailed => '本机仍可能保留登录状态。请检查存储权限后重试。',
          LoginPhase.signingOut => '正在清除这台设备的登录状态。',
          LoginPhase.authorizing =>
            appleLogin ? '请在系统窗口中确认 Apple 账户。' : '在浏览器中完成授权后，应用将自动登录。',
          _ => upgrade ? '旧版 Harness 可能上传任务，请先升级再登录。' : '连接你的设备，与智能体一起工作。',
        }, style: type(15, color: subtle, height: 1.6)),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.onSurface,
              foregroundColor: Theme.of(context).colorScheme.surface,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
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
                LoginPhase.authorizing =>
                  appleLogin ? '正在等待 Apple 授权' : '正在等待 GitHub 授权',
                LoginPhase.signingOut => '正在退出登录',
                LoginPhase.signOutFailed => '重试退出登录',
                _ => '正在恢复登录',
              },
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (ready && !upgrade && onApple != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('sign-in-apple'),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: session.online || session.embedded ? onApple : null,
              icon: const Icon(Icons.apple, size: 23),
              label: const Text(
                '通过 Apple 登录',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
        if (ready && !upgrade && onEmail != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: session.online || session.embedded
                  ? () => showDialog<void>(
                      context: context,
                      barrierDismissible: false,
                      builder: (_) => _EmailDialog(onEmail!),
                    )
                  : null,
              icon: const Icon(LucideIcons.mail, size: 20),
              label: const Text('使用邮箱登录或注册', textAlign: TextAlign.center),
            ),
          ),
        ],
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
            child: Text(
              appleLogin && problem == AuthProblem.denied
                  ? 'Apple 登录未完成，请重试。'
                  : _message(problem!),
              style: type(14, color: danger),
            ),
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
        const SizedBox(height: 24),
        Divider(),
        const SizedBox(height: 16),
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
                  const SizedBox(width: 8),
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

  static String _message(AuthProblem problem) => switch (problem) {
    AuthProblem.unavailable => '暂时无法连接登录服务，请检查应用版本后重试。',
    AuthProblem.browser => '无法打开授权页面，请检查默认浏览器并重试。',
    AuthProblem.denied => '尚未获得 GitHub 授权，请重新登录。',
    AuthProblem.timeout => '授权等待超时，请重新登录。',
    AuthProblem.network => '无法验证登录状态，请检查网络连接。',
    AuthProblem.expired => '登录已过期，请重新登录。',
    AuthProblem.invalidCredentials => '邮箱或密码错误，请重试。',
    AuthProblem.emailUnconfirmed => '请先在邮箱中完成验证，然后登录。',
    AuthProblem.registrationFailed => '注册失败，请检查邮箱和密码，或尝试登录。',
    AuthProblem.rateLimited => '请求过于频繁，请稍后再试。',
    AuthProblem.storage => '无法更新本机登录状态，请检查设备存储和权限。',
    AuthProblem.cleanup => '请重试退出登录，以清除本机登录状态。',
    AuthProblem.invalid => '无法确认本次授权，请重新登录。',
    AuthProblem.cancelled => '',
  };
}

class _EmailDialog extends StatefulWidget {
  const _EmailDialog(this.submit);
  final EmailLoginCallback submit;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  final email = TextEditingController();
  final password = TextEditingController();
  bool register = false;
  bool busy = false;
  bool obscure = true;
  String? error;
  bool verify = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) return;
    final address = email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      setState(() => error = '请输入有效的邮箱地址。');
      return;
    }
    if (password.text.isEmpty || (register && password.text.length < 6)) {
      setState(() => error = register ? '密码至少需要 6 个字符。' : '请输入密码。');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      verify = false;
    });
    try {
      final signedIn = await widget.submit(
        address,
        password.text,
        register: register,
      );
      if (!mounted) return;
      if (signedIn) {
        Navigator.of(context).pop();
        return;
      }
      password.clear();
      setState(() {
        register = false;
        verify = true;
        obscure = true;
      });
    } catch (problem) {
      if (!mounted) return;
      if (problem == AuthProblem.cleanup) {
        Navigator.of(context).pop();
        return;
      }
      setState(
        () => error = LoginPage._message(
          problem is AuthProblem ? problem : AuthProblem.unavailable,
        ),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(register ? '邮箱注册' : '邮箱登录'),
      content: SizedBox(
        width: 340,
        child: AutofillGroup(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: email,
                enabled: !busy,
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: '邮箱'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: password,
                enabled: !busy,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: [
                  register ? AutofillHints.newPassword : AutofillHints.password,
                ],
                onSubmitted: (_) => submit(),
                decoration: InputDecoration(
                  labelText: '密码',
                  hintText: register ? '至少 6 个字符' : null,
                  suffixIcon: IconButton(
                    tooltip: obscure ? '显示密码' : '隐藏密码',
                    onPressed: busy
                        ? null
                        : () => setState(() => obscure = !obscure),
                    icon: Icon(
                      obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                      size: 18,
                    ),
                  ),
                ),
              ),
              if (error != null || verify) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error ?? '请查看邮箱，点击验证链接后返回登录。',
                    style: type(14, color: error != null ? danger : teal),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(
                  busy
                      ? '请稍候…'
                      : register
                      ? '注册账号'
                      : '登录账号',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  register = !register;
                  error = null;
                  verify = false;
                  obscure = true;
                  password.clear();
                }),
          child: Text(register ? '已有账号，去登录' : '没有账号，去注册'),
        ),
      ],
    ),
  );
}
