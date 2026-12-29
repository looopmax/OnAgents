import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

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
    this.onReturn,
    required this.onRetry,
  });

  final LocalSession session;
  final LoginPhase phase;
  final AuthProblem? problem;
  final VoidCallback onLogin, onCancel, onRetry;
  final bool Function(String)? onReturn;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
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
                child: _content(),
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

  Widget _content() {
    final waiting = phase == LoginPhase.authorizing;
    final ready = phase == LoginPhase.ready;
    final retryLogout = phase == LoginPhase.signOutFailed;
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
          LoginPhase.authorizing => '请在浏览器中完成 GitHub 授权，然后返回这里。',
          _ => '连接你的设备，与智能体一起工作。',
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
              LoginPhase.ready => onLogin,
              LoginPhase.signOutFailed => onRetry,
              _ => null,
            },
            icon: ready || retryLogout
                ? Icon(
                    retryLogout ? LucideIcons.logOut : LucideIcons.github,
                    size: 21,
                  )
                : const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
            label: Text(
              switch (phase) {
                LoginPhase.ready => '使用 GitHub 登录',
                LoginPhase.authorizing => '正在等待 GitHub 授权',
                LoginPhase.signingOut => '正在退出登录',
                LoginPhase.signOutFailed => '重试退出登录',
                _ => '正在恢复登录',
              },
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        ),
        if (waiting && onReturn != null) _ManualReturn(onReturn: onReturn!),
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
        const SizedBox(height: 35),
        const Divider(),
        const SizedBox(height: 18),
        StreamBuilder<void>(
          stream: session.changes,
          builder: (context, _) {
            final label = session.online
                ? '已就绪'
                : session.connecting
                ? '正在启动'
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

// Only offer this inside an outstanding browser attempt. A normal OAuth
// return, cancellation or timeout removes the whole form and its controller.
class _ManualReturn extends StatefulWidget {
  const _ManualReturn({required this.onReturn});

  final bool Function(String) onReturn;

  @override
  State<_ManualReturn> createState() => _ManualReturnState();
}

class _ManualReturnState extends State<_ManualReturn> {
  final input = TextEditingController();
  bool expanded = false;
  bool invalid = false;
  bool submitted = false;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void _submit() {
    if (submitted) return;
    final accepted = widget.onReturn(input.text);
    input.clear();
    setState(() {
      invalid = !accepted;
      submitted = accepted;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (submitted) {
      return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Text('正在验证 GitHub 身份…', style: type(14, color: muted)),
      );
    }
    if (!expanded) {
      return Center(
        child: TextButton(
          onPressed: () => setState(() => expanded = true),
          child: const Text('浏览器无法返回？手动完成登录'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('手动完成登录', style: type(16, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            '复制浏览器被拦截页面的完整地址，只粘贴到下方。地址含有一次性授权码，请勿分享。',
            style: type(14, color: muted),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('github-return'),
            controller: input,
            autofocus: true,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (invalid) setState(() => invalid = false);
            },
            decoration: InputDecoration(
              hintText: '粘贴返回地址',
              border: const OutlineInputBorder(),
              isDense: true,
              errorMaxLines: 3,
              errorText: invalid ? '地址无效。请复制本次授权后被拦截页面的完整地址。' : null,
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _submit, child: const Text('继续登录')),
        ],
      ),
    );
  }
}
