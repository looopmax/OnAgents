import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_platform/onagents_platform.dart';

// Kept in sync with pubspec.yaml by diagnostics_test.dart. The diagnostic
// document deliberately accepts no text supplied by the user or a server.
const diagnosticBuild = '0.6.0+26';

enum DiagnosticStep { login, harness, directory, conversation, model, check }

enum DirectoryHealth { unknown, connected, reconnecting, paused }

class DiagnosticReport {
  const DiagnosticReport._(this._text);

  final String _text;
  String get preview => _text;

  static DiagnosticReport capture(
    LocalSession session, {
    AuthProblem? login,
    DirectoryHealth directory = DirectoryHealth.unknown,
    bool conversationFailed = false,
  }) {
    final model = session.view?.model;
    final (step, reason) = switch (login) {
      AuthProblem issue => (DiagnosticStep.login, issue.name),
      _ when session.legacy => (DiagnosticStep.harness, 'upgrade-required'),
      _ when session.stopped => (DiagnosticStep.harness, 'stopped'),
      _ when session.connecting => (DiagnosticStep.harness, 'starting'),
      _ when !session.online => (
        DiagnosticStep.harness,
        'connection-unavailable',
      ),
      _ when directory == DirectoryHealth.paused => (
        DiagnosticStep.directory,
        'sync-paused',
      ),
      _ when directory == DirectoryHealth.reconnecting => (
        DiagnosticStep.directory,
        'unreachable',
      ),
      _ when conversationFailed => (
        DiagnosticStep.conversation,
        'operation-unconfirmed',
      ),
      _ when model != null && model.error.isNotEmpty => (
        DiagnosticStep.model,
        'installation-failed',
      ),
      _ when session.error.isNotEmpty => (
        DiagnosticStep.harness,
        'request-unconfirmed',
      ),
      _ => (DiagnosticStep.check, 'no-current-error'),
    };
    final platform = defaultTargetPlatform.name;
    final location = session.embedded ? 'foreground' : 'desktop';
    final installation = model?.stage.name ?? 'unknown';
    return DiagnosticReport._(
      [
        '# OnAgents · 本机诊断',
        '',
        '- 应用版本  $diagnosticBuild',
        '- 采集时间  ${DateTime.now().toUtc().toIso8601String()}',
        '- 系统  $platform',
        '- 服务  $location · IPC v$protocolVersion',
        '- 阶段  ${step.name}',
        '- 原因  $reason',
        '- 本机连接  ${session.online ? "online" : "offline"}',
        '- 设备目录  ${directory.name}',
        '- 模型安装  $installation',
      ].join('\n'),
    );
  }
}

/// Take one snapshot before opening the dialog. Exports must use exactly the
/// reviewed bytes even when a connection or account changes in the meantime.
Future<void> showDiagnostics(
  BuildContext context,
  DiagnosticReport report, {
  Future<bool> Function(String, String) save = saveMarkdown,
}) async {
  var busy = false;
  String? feedback;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        Future<void> export(bool copy) async {
          if (busy) return;
          update(() {
            busy = true;
            feedback = null;
          });
          String? result;
          try {
            if (copy) {
              await Clipboard.setData(ClipboardData(text: report.preview));
              result = '已复制本页诊断内容';
            } else if (await save('OnAgents-diagnostics.md', report.preview)) {
              result = '已保存诊断文件';
            }
          } catch (_) {
            result = '导出失败，请检查权限后重试。';
          }
          if (context.mounted) {
            update(() {
              feedback = result;
              busy = false;
            });
          }
        }

        return AlertDialog(
          scrollable: true,
          title: const Text('预览诊断报告'),
          content: SizedBox(
            width: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('仅导出下方内容。未包含账号、密钥、文件路径或对话正文。'),
                const Divider(height: 28),
                SelectableText(report.preview),
                if (feedback != null)
                  Semantics(liveRegion: true, child: Text(feedback!)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
            if (const {
              TargetPlatform.macOS,
              TargetPlatform.windows,
              TargetPlatform.linux,
            }.contains(defaultTargetPlatform))
              TextButton(
                onPressed: busy ? null : () => export(false),
                child: const Text('保存文件'),
              ),
            FilledButton(
              onPressed: busy ? null : () => export(true),
              child: const Text('复制报告'),
            ),
          ],
        );
      },
    ),
  );
}
