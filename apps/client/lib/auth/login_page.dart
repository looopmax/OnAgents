import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    this.recovery,
    this.onApple,
    this.appleLogin = false,
    this.requestAccess,
    required this.onCancel,
    required this.onRetry,
  });

  final LocalSession session;
  final LoginPhase phase;
  final AuthProblem? problem;
  final EmailLoginCallback? onEmail;
  final EmailRecoveryAuth? recovery;
  final VoidCallback? onApple;
  final bool appleLogin;
  final Future<bool> Function()? requestAccess;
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
                '使用 Apple ID 登录',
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
                      builder: (_) =>
                          _EmailDialog(onEmail!, recovery: recovery),
                    )
                  : null,
              icon: const Icon(LucideIcons.mail, size: 20),
              label: Text(
                recovery?.resetEmail == null ? '使用邮箱登录或注册' : '继续重置邮箱密码',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
        if (ready && !upgrade && onApple != null && onEmail != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '使用相同的已验证邮箱可登录同一账户。Apple 的“隐藏邮件地址”会使用不同的邮箱。',
              style: type(13, color: subtle),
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
        if (session.checkingAccess || session.accessBlocked)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                session.checkingAccess
                    ? '正在检查钥匙串。若 macOS 提示，请核对 onagents-host 的访问请求。后台服务需要持续读取已有登录、设备身份和消息密钥。'
                    : session.error,
                style: type(14, color: session.accessBlocked ? danger : subtle),
              ),
            ),
          ),
        if (ready &&
            !upgrade &&
            !session.accessBlocked &&
            requestAccess != null &&
            !session.connecting &&
            (problem == AuthProblem.storage ||
                (!session.online &&
                    !session.stopped &&
                    session.error.isNotEmpty)))
          TextButton.icon(
            icon: const Icon(LucideIcons.keyRound, size: 16),
            label: const Text('检查钥匙串访问权限'),
            onPressed: () async {
              final agreed = await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  scrollable: true,
                  title: const Text('允许新版服务请求访问？'),
                  content: const Text(
                    'macOS 将核对已有的登录、设备身份和消息密钥。请在系统窗口中确认。后台服务需要持续读取这些项目，单次允许可能无法完成重启。取消会保留原凭据。',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('请求系统授权'),
                    ),
                  ],
                ),
              );
              if (agreed != true || !context.mounted) return;
              final approved = await showDialog<bool>(
                context: context,
                barrierDismissible: false,
                builder: (_) => _KeychainCheck(requestAccess!),
              );
              if (!context.mounted) return;
              if (approved == true) {
                if (!session.online) await session.connect();
                if (context.mounted && session.online) onRetry();
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('未能确认钥匙串访问权限。原凭据已保留。')),
                );
              }
            },
          ),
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
                : session.checkingAccess
                ? '检查钥匙串'
                : session.accessBlocked
                ? '等待授权'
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
                      child: Text(session.accessBlocked ? '重新授权' : '重试连接'),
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
    AuthProblem.appleSigning =>
      '当前 Mac 版本缺少 Apple 登录签名权限。请使用支持 Apple 登录的签名版本，或选择其他登录方式。',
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

Future<void> setEmailLoginPassword(
  BuildContext context,
  EmailPasswordAuth auth,
  String email,
) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        _EmailDialog((address, password, {required register}) async {
          if (address != auth.passwordEmail) throw AuthProblem.expired;
          await auth.setEmailPassword(password);
          return true;
        }, verifiedEmail: email),
  );
  if (context.mounted && saved == true) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已设置密码。下次可用此邮箱和密码登录同一账户。')));
  }
}

class _EmailDialog extends StatefulWidget {
  const _EmailDialog(this.submit, {this.verifiedEmail, this.recovery});
  final EmailRecoveryAuth? recovery;
  final EmailLoginCallback submit;
  final String? verifiedEmail;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  late final email = TextEditingController(
    text: widget.verifiedEmail ?? widget.recovery?.resetEmail,
  );
  late bool recovering = widget.recovery?.resetEmail != null;
  bool get requesting => recovering && widget.recovery?.resetEmail == null;
  bool waiting = false;
  bool resetDone = false;
  final confirmation = TextEditingController();
  bool get settingPassword =>
      widget.verifiedEmail != null || recovering && !requesting;
  bool get newPassword => register || settingPassword;
  final password = TextEditingController();
  bool register = false;
  bool busy = false;
  bool obscure = true;
  String? error;
  bool verify = false;

  @override
  void dispose() {
    if (recovering) unawaited(widget.recovery?.cancelPasswordReset());
    email.dispose();
    confirmation.dispose();
    password.dispose();
    super.dispose();
  }

  void changeMode({bool forgot = false, bool completed = false}) {
    setState(() {
      error = null;
      verify = false;
      resetDone = completed;
      register = false;
      recovering = forgot;
      obscure = true;
      password.clear();
      confirmation.clear();
    });
  }

  Future<void> submit() async {
    if (busy) return;
    final address = email.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      setState(() => error = '请输入有效的邮箱地址。');
      return;
    }
    if (!requesting &&
        (password.text.isEmpty || (newPassword && password.text.length < 6))) {
      setState(() => error = newPassword ? '密码至少需要 6 个字符。' : '请输入密码。');
      return;
    }
    if (settingPassword && password.text != confirmation.text) {
      setState(() => error = '两次输入的密码不一致。');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      verify = false;
    });
    try {
      if (requesting) {
        await widget.recovery!.requestPasswordReset(address, () {
          if (mounted) setState(() => waiting = true);
        });
        return;
      }
      if (recovering) {
        await widget.recovery!.resetPassword(password.text);
        if (mounted) {
          TextInput.finishAutofillContext();
          changeMode(completed: true);
        }
        return;
      }
      final signedIn = await widget.submit(
        address,
        password.text,
        register: register,
      );
      if (!mounted) return;
      if (signedIn) {
        TextInput.finishAutofillContext();
        if (settingPassword) {
          Navigator.of(context).pop(true);
        } else {
          Navigator.of(context).pop();
        }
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
      if (recovering && problem == AuthProblem.expired) {
        await widget.recovery!.cancelPasswordReset();
        if (!mounted) return;
        changeMode(forgot: true);
      }
      if (problem == AuthProblem.cleanup) {
        Navigator.of(context).pop();
        return;
      }
      setState(() {
        obscure = true;
        error = switch (problem) {
          AuthProblem.expired when recovering => '重置链接已失效或已使用，请重新发送。',
          AuthProblem.cancelled when recovering => null,
          AuthProblem.registrationFailed when settingPassword =>
            '无法设置密码，请换用更强且与原密码不同的密码。',
          AuthProblem.denied when settingPassword => '请重新登录后再设置密码。',
          AuthProblem.cancelled => '操作已取消，请重试。',
          _ => LoginPage._message(
            problem is AuthProblem ? problem : AuthProblem.unavailable,
          ),
        };
      });
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          waiting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(16),
      title: Text(
        recovering
            ? '重置邮箱密码'
            : settingPassword
            ? '设置邮箱登录密码'
            : register
            ? '邮箱注册'
            : '邮箱登录',
      ),
      content: SizedBox(
        width: 340,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (recovering) ...[
                Text(
                  waiting
                      ? '如果该邮箱可以重置密码，请在这台设备上打开最新邮件中的链接。请保持此窗口打开。'
                      : requesting
                      ? '输入账户邮箱，获取密码重置链接。'
                      : '验证成功，请为下方邮箱设置新密码。',
                  style: type(14, color: subtle),
                ),
                const SizedBox(height: 12),
              ] else if (settingPassword || register) ...[
                Text(
                  settingPassword
                      ? '设置后，你也可以用下方已验证的邮箱和密码登录当前账户。'
                      : '已用 Apple 或 GitHub 登录过？请用原方式登录，在“设置 → 登录与安全”中设置邮箱登录密码。',
                  style: type(14, color: subtle),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: email,
                readOnly: settingPassword,
                enabled: !busy,
                onChanged: (_) {
                  if (verify || resetDone || error != null) {
                    setState(() {
                      verify = false;
                      resetDone = false;
                      error = null;
                    });
                  }
                },
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                textInputAction: requesting
                    ? TextInputAction.done
                    : TextInputAction.next,
                onSubmitted: requesting ? (_) => submit() : null,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: '邮箱'),
              ),
              if (!requesting) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: password,
                  enabled: !busy,
                  obscureText: obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: [
                    newPassword
                        ? AutofillHints.newPassword
                        : AutofillHints.password,
                  ],
                  textInputAction: settingPassword
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onSubmitted: settingPassword ? null : (_) => submit(),
                  decoration: InputDecoration(
                    labelText: settingPassword ? '新密码' : '密码',
                    hintText: newPassword ? '至少 6 个字符' : null,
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
                if (settingPassword) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmation,
                    enabled: !busy,
                    obscureText: obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.newPassword],
                    onSubmitted: (_) => submit(),
                    decoration: const InputDecoration(labelText: '确认新密码'),
                  ),
                ],
              ],
              if (error != null || verify || resetDone) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error ??
                        (resetDone
                            ? '密码已重置，请使用新密码登录。'
                            : '如收到验证邮件，请点击验证链接后返回登录。已有账户可使用原方式登录。'),
                    style: type(14, color: error != null ? danger : teal),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: waiting
                    ? widget.recovery!.cancelPasswordReset
                    : busy
                    ? null
                    : submit,
                child: Text(
                  waiting
                      ? '停止等待'
                      : busy
                      ? '请稍候…'
                      : requesting
                      ? '发送重置邮件'
                      : settingPassword
                      ? '保存密码'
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
        if (!recovering &&
            !settingPassword &&
            !register &&
            widget.recovery != null)
          TextButton(
            onPressed: busy ? null : () => changeMode(forgot: true),
            child: const Text('忘记密码？'),
          ),
        if (requesting)
          TextButton(
            onPressed: busy ? null : () => changeMode(),
            child: const Text('返回登录'),
          ),
        if (!recovering && !settingPassword)
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    register = !register;
                    resetDone = false;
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

class _KeychainCheck extends StatefulWidget {
  const _KeychainCheck(this.request);
  final Future<bool> Function() request;

  @override
  State<_KeychainCheck> createState() => _KeychainCheckState();
}

class _KeychainCheckState extends State<_KeychainCheck> {
  @override
  void initState() {
    super.initState();
    widget.request().then((ok) {
      if (mounted) Navigator.pop(context, ok);
    });
  }

  @override
  Widget build(BuildContext context) => const PopScope(
    canPop: false,
    child: AlertDialog(content: Text('请在 macOS 钥匙串窗口确认访问请求。')),
  );
}
