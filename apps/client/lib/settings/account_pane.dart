import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'widgets.dart';

const _defaultSupabaseUrl = 'https://ayfuibribjgawvkhyxpj.supabase.co';
const _defaultSupabaseKey = 'sb_publishable_o6pC27I-1AUuyes-t5m0nw_azbgkrz-';

String _formatTime(int seconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
}

typedef AccountLogin =
    Future<SupabaseLoginResult> Function({
      required String url,
      required String anonKey,
      String? email,
      String? password,
      String? refreshToken,
    });

class AccountPane extends StatefulWidget {
  const AccountPane({super.key, this.dataDirOverride, this.login});
  final String? dataDirOverride;
  final AccountLogin? login;

  @override
  State<AccountPane> createState() => _AccountPaneState();
}

class _AccountPaneState extends State<AccountPane> {
  late final TextEditingController url;
  late final TextEditingController anonKey;
  late final TextEditingController email;
  late final TextEditingController password;
  late final TextEditingController refreshToken;

  SupabaseSession? session;
  bool loading = true;
  bool busy = false;
  bool useRefresh = false;
  bool obscureKey = true;
  bool obscurePassword = true;
  String? error;
  String? notice;

  @override
  void initState() {
    super.initState();
    url = TextEditingController();
    anonKey = TextEditingController();
    email = TextEditingController();
    password = TextEditingController();
    refreshToken = TextEditingController();
    _load();
  }

  @override
  void dispose() {
    url.dispose();
    anonKey.dispose();
    email.dispose();
    password.dispose();
    refreshToken.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final loaded = await loadSupabaseSession(
      dataDirOverride: widget.dataDirOverride,
    );
    if (!mounted) return;
    setState(() {
      session = loaded;
      loading = false;
      if (loaded != null) {
        url.text = loaded.supabaseUrl;
        anonKey.text = loaded.anonKey;
      } else {
        if (url.text.isEmpty) url.text = _defaultSupabaseUrl;
        if (anonKey.text.isEmpty) anonKey.text = _defaultSupabaseKey;
      }
    });
  }

  Future<void> _login() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    final request = (
      url: url.text,
      anonKey: anonKey.text,
      email: useRefresh ? null : email.text,
      password: useRefresh ? null : password.text,
      refreshToken: useRefresh ? refreshToken.text : null,
    );
    final result = widget.login != null
        ? await widget.login!(
            url: request.url,
            anonKey: request.anonKey,
            email: request.email,
            password: request.password,
            refreshToken: request.refreshToken,
          )
        : await loginSupabase(
            url: request.url,
            anonKey: request.anonKey,
            email: request.email,
            password: request.password,
            refreshToken: request.refreshToken,
          );
    if (!mounted) return;
    if (!result.ok) {
      setState(() {
        busy = false;
        error = result.error ?? '登录失败';
      });
      return;
    }
    final saved = result.session!;
    final err = await saveSupabaseSession(
      saved,
      dataDirOverride: widget.dataDirOverride,
    );
    if (!mounted) return;
    if (err != null) {
      setState(() {
        busy = false;
        error = '会话写入失败：$err';
      });
      return;
    }
    setState(() {
      busy = false;
      session = saved;
      url.text = saved.supabaseUrl;
      anonKey.text = saved.anonKey;
      password.clear();
      refreshToken.clear();
      notice = '登录成功。本机 Host 约 1 秒内自动加载账号同步，无需重启。';
    });
  }

  Future<void> _logout() async {
    if (busy) return;
    final yes = await confirm(
      context,
      '退出账号？',
      '将删除本机 Host 数据目录中的 supabase-account.json。本机 Host 约 1 秒内停止账号同步；本地任务与已有数据保留。',
      '退出登录',
    );
    if (!yes || !mounted) return;
    setState(() {
      busy = true;
      error = null;
      notice = null;
    });
    final err = await clearSupabaseSession(
      dataDirOverride: widget.dataDirOverride,
    );
    if (!mounted) return;
    setState(() {
      busy = false;
      if (err != null) {
        error = '退出失败：$err';
      } else {
        session = null;
        password.clear();
        refreshToken.clear();
        notice = '已退出登录。本机 Host 约 1 秒内停止账号同步。';
      }
    });
  }

  Future<void> _reloadSession() async {
    final loaded = await loadSupabaseSession(
      dataDirOverride: widget.dataDirOverride,
    );
    if (!mounted) return;
    setState(() {
      session = loaded;
      if (loaded != null) {
        url.text = loaded.supabaseUrl;
        anonKey.text = loaded.anonKey;
      }
    });
  }

  Widget _statusCard() {
    if (loading) {
      return const SettingsCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 18),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    final s = session;
    if (s == null) {
      return SettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: surface,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(LucideIcons.logIn, color: subtle, size: 20),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('未登录', style: type(16, weight: FontWeight.w700)),
                          const SizedBox(width: 8),
                          const Label('离线', fg: subtle, bg: surface),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '登录后本机 Host 会自动上线，与其他设备配对并认领协调器任务。',
                        style: type(12.5, color: subtle, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 14),
            for (final line in const [
              '自动向协调器注册本机并保持在线心跳',
              '同账号设备之间自动配对与打洞直连',
              '认领云端分派给本机群成员的任务并回传',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(LucideIcons.check, size: 15, color: accent),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line,
                        style: type(12.5, color: body, height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    final mail = s.email;
    final expired = s.expired;
    return SettingsCard(
      color: const Color(0xfff2f8f3),
      borderColor: const Color(0xffcfe2d4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  LucideIcons.user,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 13),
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
                          mail ?? 'Supabase 账号',
                          style: type(16, weight: FontWeight.w700),
                        ),
                        const Label('已登录', dot: true),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '本机 Host 已启用账号同步，凭据会在过期前自动刷新。',
                      style: type(12.5, color: subtle, height: 1.5),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '重新读取本机会话',
                onPressed: _reloadSession,
                icon: const Icon(LucideIcons.refreshCw, size: 17),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 4),
          SettingsInfoRow('用户 ID', s.userId, selectable: true),
          SettingsInfoRow('服务地址', s.supabaseUrl, selectable: true),
          SettingsInfoRow(
            '令牌有效期',
            expired
                ? '已过期（${_formatTime(s.expiresAt)}），Host 会自动续期'
                : _formatTime(s.expiresAt),
            valueColor: expired ? amber : body,
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: danger,
                side: BorderSide(color: danger.withValues(alpha: 0.35)),
              ),
              onPressed: busy ? null : _logout,
              icon: const Icon(LucideIcons.logOut, size: 16),
              label: Text(busy ? '正在退出…' : '退出登录'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loginForm() {
    final narrow = MediaQuery.sizeOf(context).width < 720;
    return LayoutBuilder(
      builder: (context, limits) {
        final stackFields = narrow || limits.maxWidth < 520;
        final emailField = TextField(
          controller: email,
          enabled: !busy,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: '邮箱',
            hintText: 'name@example.com',
            prefixIcon: Icon(LucideIcons.mail, size: 17),
            border: OutlineInputBorder(),
          ),
        );
        final passwordField = TextField(
          controller: password,
          enabled: !busy,
          obscureText: obscurePassword,
          decoration: InputDecoration(
            labelText: '密码',
            prefixIcon: const Icon(LucideIcons.keyRound, size: 17),
            suffixIcon: IconButton(
              tooltip: obscurePassword ? '显示密码' : '隐藏密码',
              icon: Icon(
                obscurePassword ? LucideIcons.eyeOff : LucideIcons.eye,
                size: 18,
              ),
              onPressed: () =>
                  setState(() => obscurePassword = !obscurePassword),
            ),
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => _login(),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.shieldCheck, size: 18, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '登录到 Supabase',
                    style: type(15, weight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '使用与协调器相同的 Supabase 项目。凭据只保存在本机 Host 数据目录，不会写入日志或显示在界面上。',
              style: type(12.5, color: subtle, height: 1.5),
            ),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('邮箱密码'),
                  icon: Icon(LucideIcons.mail, size: 16),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('刷新令牌'),
                  icon: Icon(LucideIcons.keyRound, size: 16),
                ),
              ],
              selected: {useRefresh},
              onSelectionChanged: (value) => setState(() {
                useRefresh = value.first;
                error = null;
                notice = null;
              }),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: url,
              enabled: !busy,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Supabase URL',
                hintText: 'https://<project>.supabase.co',
                helperText:
                    '仅接受 HTTPS；本机调试可用 http://127.0.0.1:54321 或 http://localhost:54321',
                helperMaxLines: 2,
                prefixIcon: Icon(LucideIcons.globe, size: 17),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: anonKey,
              enabled: !busy,
              obscureText: obscureKey,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Publishable Key',
                hintText: 'sb_publishable_...',
                helperText:
                    '使用项目 Settings → API 中的 publishable / anon key，不要填写 service_role 密钥',
                helperMaxLines: 2,
                prefixIcon: const Icon(LucideIcons.keyRound, size: 17),
                suffixIcon: IconButton(
                  tooltip: obscureKey ? '显示密钥' : '隐藏密钥',
                  icon: Icon(
                    obscureKey ? LucideIcons.eyeOff : LucideIcons.eye,
                    size: 18,
                  ),
                  onPressed: () => setState(() => obscureKey = !obscureKey),
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            if (useRefresh) ...[
              TextField(
                controller: refreshToken,
                enabled: !busy,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Refresh Token',
                  helperText: '从已有 Supabase 会话中取得；登录后会换取新的访问令牌',
                  helperMaxLines: 2,
                  prefixIcon: Icon(LucideIcons.keyRound, size: 17),
                  border: OutlineInputBorder(),
                ),
              ),
            ] else if (stackFields) ...[
              emailField,
              const SizedBox(height: 14),
              passwordField,
            ] else
              Row(
                children: [
                  Expanded(child: emailField),
                  const SizedBox(width: 12),
                  Expanded(child: passwordField),
                ],
              ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
              ),
              onPressed: busy ? null : _login,
              icon: const Icon(LucideIcons.logIn, size: 17),
              label: Text(busy ? '正在登录…' : '登录并启用账号同步'),
            ),
            if (error != null) ...[
              const SizedBox(height: 14),
              SettingsBanner(text: error!, ok: false),
            ] else if (notice != null) ...[
              const SizedBox(height: 14),
              SettingsBanner(text: notice!),
            ],
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(LucideIcons.info, size: 14, color: subtle),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '保存位置：本机 Host 数据目录下的 supabase-account.json（0600 原子写入），Host 约每秒热加载一次。',
                    style: type(12, color: subtle, height: 1.5),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 720;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(narrow ? 16 : 28, 18, narrow ? 16 : 28, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsPaneLead(
                '登录 Supabase 账号后，本机 Host 会自动上线、与其他设备配对，并认领云端协调器分派给本机群成员的任务。',
              ),
              _statusCard(),
              const SizedBox(height: 16),
              SettingsCard(child: _loginForm()),
            ],
          ),
        ),
      ),
    );
  }
}
