import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:onagents_platform/onagents_platform.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'rows.dart';
import 'update_lifecycle.dart';

const _appStoreAppUrl = String.fromEnvironment(
  'ONAGENTS_APP_STORE_URL',
  defaultValue: 'https://apps.apple.com/',
);

/// Full settings section: version, preferences, download state and actions.
class UpdatePane extends StatefulWidget {
  const UpdatePane({
    super.key,
    this.service,
    this.onInstallNow,
    this.flushDraft,
    this.stopHost,
  });

  /// Injectable for tests; defaults to the app-wide lifecycle service.
  final UpdateService? service;
  final Future<bool> Function(UpdateService service)? onInstallNow;
  final Future<void> Function()? flushDraft;
  final Future<bool> Function()? stopHost;

  @override
  State<UpdatePane> createState() => _UpdatePaneState();
}

class _UpdatePaneState extends State<UpdatePane> {
  UpdateService? get _service =>
      widget.service ?? AppUpdates.overrideInstance?.service;

  bool _busyAction = false;

  Future<void> _run(Future<void> Function() action) async {
    if (_busyAction) return;
    setState(() => _busyAction = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final service = _service;
    if (service == null) {
      return SettingsBlock('版本与更新', [
        SettingsRow('当前版本', '正在初始化更新服务，或当前构建未配置自动更新公钥', value: '本机版本'),
      ]);
    }
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (service.mandatory && service.phase == UpdatePhase.available)
            SettingsBlock('重要更新', [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '当前版本低于最低支持版本（${service.nativeInfo.build}），请升级到 ${service.availableIndex?.version} 以继续使用完整功能。',
                  style: type(13, color: danger, height: 1.5),
                ),
              ),
            ]),
          if (service.lastUpdateSummary.isNotEmpty)
            SettingsBlock('上次更新结果', [
              SettingsRow(
                service.lastUpdateSummary,
                '安装结果由系统更新助手在退出后记录',
                icon: Icon(LucideIcons.info, size: 18, color: accent),
              ),
            ]),
          SettingsBlock('版本信息', [
            SettingsRow(
              '当前版本',
              _installKindLabel(service.nativeInfo.installKind),
              value:
                  '${service.nativeInfo.version}+${service.nativeInfo.build}',
            ),
            SettingsRow(
              '更新通道',
              '签名索引与包完整性双重校验',
              value: service.channel == 'stable' ? '正式版' : '预览版',
            ),
          ]),
          SettingsBlock('自动更新', [
            SettingsRow(
              '自动检查更新',
              '启动后与每 4 小时检查一次签名更新索引',
              control: Switch(
                value: service.autoCheck,
                onChanged: (v) =>
                    _run(() => service.setPreferences(autoCheck: v)),
              ),
            ),
            if (service.nativeInfo.canBackgroundDownload)
              SettingsRow(
                '自动下载更新',
                '发现新版本后自动在后台下载并校验，下载完成由你决定何时安装',
                control: Switch(
                  value: service.autoDownload,
                  onChanged: (v) =>
                      _run(() => service.setPreferences(autoDownload: v)),
                ),
              ),
            if (service.nativeInfo.usesDesktopHelper)
              SettingsRow(
                '退出时自动安装',
                '后台下载完成后，在你正常关闭应用时自动安装；下次手动打开即是新版',
                control: Switch(
                  value: service.installOnExit,
                  onChanged: (v) =>
                      _run(() => service.setPreferences(installOnExit: v)),
                ),
              ),
            SettingsRow(
              '即时配置热更新',
              '自动接收模型预设与功能公告配置（非代码内容，签名验真后立即生效）',
              control: Switch(
                value: service.hotConfigEnabled,
                onChanged: (v) =>
                    _run(() => service.setPreferences(hotConfigEnabled: v)),
              ),
            ),
          ]),
          SettingsBlock('更新状态', _statusChildren(service)),
          SettingsBlock('说明与诊断', [
            SettingsRow(
              '立即检查热更新配置',
              '拉取最新的签名功能开关与模型预设',
              value: '刷新',
              action: _busyAction
                  ? null
                  : () => _run(() async {
                      await service.refreshHotConfig();
                      if (mounted && context.mounted) {
                        _toast(context, '已刷新即时配置');
                      }
                    }),
            ),
          ]),
        ],
      ),
    );
  }

  String _installKindLabel(UpdateInstallKind kind) => switch (kind) {
    UpdateInstallKind.macDirect => '官网直接下载版（支持无感后台预更新）',
    UpdateInstallKind.mas => 'Mac App Store 版（由 App Store 更新）',
    UpdateInstallKind.iosAppStore => 'App Store 版（由 App Store 更新）',
    UpdateInstallKind.winInno => 'Windows 安装版（支持退出后自动安装）',
    UpdateInstallKind.winPortable => 'Windows 便携版（仅提示版本）',
    UpdateInstallKind.linuxTar => 'tar.gz 自分发版（支持槽位自动更新）',
    UpdateInstallKind.linuxDeb => 'deb 安装包（下载后由系统安装器安装）',
    UpdateInstallKind.linuxRpm => 'rpm 安装包（下载后由系统安装器安装）',
    UpdateInstallKind.linuxFlatpak => 'Flatpak 包（由 Flatpak 管理）',
    UpdateInstallKind.androidApk => 'Android APK（由系统安装器覆盖更新）',
    _ => '当前安装形态不支持自动更新',
  };

  List<Widget> _statusChildren(UpdateService service) {
    final notes = service.availableIndex?.notes ?? '';
    final storeNote = service.nativeInfo.usesStore
        ? [
            SettingsRow(
              defaultTargetPlatform == TargetPlatform.iOS
                  ? '在 App Store 更新'
                  : '在 Mac App Store 更新',
              '点击后跳转官方应用商店，不中断本机工作',
              value: '打开商店',
              action: () => _run(() async {
                await service.openStore(url: _appStoreAppUrl);
              }),
            ),
          ]
        : const <Widget>[];
    switch (service.phase) {
      case UpdatePhase.idle:
        return [
          SettingsRow(
            '尚未检查更新',
            '点击下方按钮检查新版本',
            value: _busyAction ? null : '检查更新',
            action: _busyAction
                ? null
                : () => _run(() => service.check(manual: true)),
          ),
          ...storeNote,
        ];
      case UpdatePhase.checking:
        return [const SettingsRow('正在检查更新…', '正在获取并验证签名更新索引')];
      case UpdatePhase.upToDate:
        return [
          SettingsRow(
            '已是最新版本',
            '当前安装版本 ${service.nativeInfo.version}+${service.nativeInfo.build}',
            value: '重新检查',
            action: () => _run(() => service.check(manual: true)),
          ),
        ];
      case UpdatePhase.available:
        return [
          SettingsRow(
            '发现新版本 ${service.availableIndex?.version}+${service.availableIndex?.build}',
            notes.isEmpty ? '可下载更新包' : notes,
          ),
          ..._downloadActionRows(service),
          ...storeNote,
        ];
      case UpdatePhase.downloading:
        return [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '正在下载更新包 ${(service.progress * 100).toStringAsFixed(0)}%',
                  style: type(14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(value: service.progress.clamp(0, 1)),
              ],
            ),
          ),
          SettingsRow(
            '取消本次下载',
            '已下载的进度会保留，下次可断点续传',
            action: service.cancelDownload,
          ),
        ];
      case UpdatePhase.verifying:
        return const [SettingsRow('正在校验更新包', '核对文件哈希与安装包签名')];
      case UpdatePhase.readyToInstall:
        return [
          SettingsRow(
            service.requiresSchemaMigration
                ? '新版本 ${service.availableIndex?.version}+${service.availableIndex?.build} 已就绪（含工作区数据格式升级）'
                : '新版本 ${service.availableIndex?.version}+${service.availableIndex?.build} 已就绪',
            service.nativeInfo.installKind == UpdateInstallKind.androidApk
                ? '点击后调起系统安装确认；覆盖安装会保留账号和聊天记录'
                : service.nativeInfo.usesDesktopHelper
                ? '将保存草稿、停止本机服务、关闭应用并自动安装重新打开。若本机有任务执行，建议稍后再点。'
                : '点击后打开下载的安装包或所在目录',
          ),
          if (service.nativeInfo.installKind == UpdateInstallKind.mas ||
              service.nativeInfo.installKind == UpdateInstallKind.iosAppStore)
            ...storeNote
          else
            SettingsRow(
              service.nativeInfo.installKind == UpdateInstallKind.androidApk
                  ? '立即安装'
                  : '立即重启更新',
              service.statusMessage.isEmpty
                  ? '准备安装已校验的更新包'
                  : service.statusMessage,
              control: FilledButton(
                key: const ValueKey('update-install-now'),
                onPressed: _busyAction ? null : () => _install(service),
                child: Text(_busyAction ? '正在准备…' : '现在安装'),
              ),
            ),
        ];
      case UpdatePhase.installing:
        return const [SettingsRow('正在启动安装程序', '应用即将关闭，完成后将自动重新打开')];
      case UpdatePhase.failed:
        return [
          SettingsRow(
            '更新未成功',
            service.statusMessage.isEmpty ? '请稍后重试' : service.statusMessage,
          ),
          SettingsRow(
            '重试',
            '',
            action: _busyAction
                ? null
                : () => _run(() => service.check(manual: true)),
          ),
        ];
    }
  }

  List<Widget> _downloadActionRows(UpdateService service) {
    if (service.nativeInfo.usesStore) return const [];
    if (!service.nativeInfo.canBackgroundDownload &&
        service.nativeInfo.installKind != UpdateInstallKind.winPortable) {
      return const [];
    }
    return [
      SettingsRow(
        '下载更新包',
        service.availableIndex != null
            ? '目标包大小约 ${(_mb(service.selectedArtifact?.size ?? 0)).toStringAsFixed(1)} MB'
            : '',
        control: OutlinedButton(
          key: const ValueKey('update-download'),
          onPressed: _busyAction ? null : () => _run(service.download),
          child: const Text('下载'),
        ),
      ),
    ];
  }

  double _mb(int bytes) => bytes / (1024 * 1024);

  Future<void> _install(UpdateService service) async {
    setState(() => _busyAction = true);
    try {
      if (widget.onInstallNow != null) {
        final ok = await widget.onInstallNow!(service);
        if (mounted && !ok) setState(() {});
        return;
      }
      final lifecycle = AppUpdates.overrideInstance;
      final ok = lifecycle != null && identical(lifecycle.service, service)
          ? await lifecycle.installNow()
          : await service.installNow(
              flushDraft: widget.flushDraft,
              stopHost: widget.stopHost,
            );
      if (mounted && !ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              service.statusMessage.isEmpty
                  ? '暂时无法安装，请稍后重试'
                  : service.statusMessage,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  void _toast(BuildContext context, String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

/// Non-blocking banner shown above the workspace when a new version is
/// downloaded, mandatory, or a signed hot-config announcement arrives.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key, this.service});

  final UpdateService? service;

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    final service = widget.service ?? AppUpdates.overrideInstance?.service;
    if (service == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (_dismissed) return const SizedBox.shrink();
        String? message;
        var actionLabel = '查看更新';
        VoidCallback? onAction;
        if (service.phase == UpdatePhase.readyToInstall &&
            service.nativeInfo.usesDesktopHelper) {
          message = '新版本 ${service.availableIndex?.version} 已下载并校验完成。';
          actionLabel = '重启更新';
          onAction = () async {
            final lifecycle = AppUpdates.overrideInstance;
            final ok =
                lifecycle != null && identical(lifecycle.service, service)
                ? await lifecycle.installNow()
                : await service.installNow();
            if (context.mounted && !ok) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    service.statusMessage.isEmpty
                        ? '暂时无法安装，请前往设置查看'
                        : service.statusMessage,
                  ),
                ),
              );
            }
          };
        } else if (service.mandatory &&
            service.phase == UpdatePhase.available) {
          message = '当前版本需要升级才能继续使用完整功能（${service.availableIndex?.version}）。';
          actionLabel = '立即查看';
        } else if (service.announcement.isNotEmpty) {
          message = service.announcement;
        }
        if (message == null) return const SizedBox.shrink();
        return Material(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type(13, color: ink),
                  ),
                ),
                TextButton(
                  onPressed:
                      onAction ??
                      () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('请在 设置 → 版本与更新 中查看详情')),
                        );
                      },
                  child: Text(actionLabel),
                ),
                IconButton(
                  tooltip: '关闭提示',
                  icon: Icon(LucideIcons.x, size: 16, color: muted),
                  onPressed: () => setState(() => _dismissed = true),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
