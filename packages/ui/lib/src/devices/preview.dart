import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../design.dart';
import '../dialogs.dart' show panel;
import 'device_art.dart';

Future<void> previewDevices(BuildContext context) =>
    panel<void>(context, '多设备协作示例', const DevicePreview(), width: 612);

const _example = [
  (
    DeviceShape.desktop,
    '书房工作站',
    'Linux',
    '执行任务',
    '在线',
    '负责运行模型、协调小组和保存会话。关闭其他设备的客户端后，已授权的工作仍会继续。',
  ),
  (
    DeviceShape.phone,
    '随身手机',
    'Android',
    '发起与验收',
    '在线',
    '在路上查看进度、回复提问和验收成果。远程读取资料还需要资料所在设备单独授权。',
  ),
  (
    DeviceShape.laptop,
    '工作笔记本',
    'macOS',
    '提供资料',
    '离线',
    '原件保留在这台电脑。它离线时，只暂停依赖这些资料的步骤，其他工作可继续。',
  ),
  (
    DeviceShape.tablet,
    '客厅平板',
    'iPadOS',
    '查看进度',
    '在线',
    '只查看允许同步的会话与成果。没有执行任务、审批或读取原件的权限。',
  ),
];

class DevicePreview extends StatefulWidget {
  const DevicePreview({super.key});

  @override
  State<DevicePreview> createState() => _DevicePreviewState();
}

class _DevicePreviewState extends State<DevicePreview> {
  int selected = 0;
  final detailsKey = GlobalKey();
  bool get compact => MediaQuery.sizeOf(context).width < 500;
  void select(int index) {
    setState(() => selected = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final details = detailsKey.currentContext;
      if (!mounted || details == null) return;
      Scrollable.ensureVisible(
        details,
        duration: const Duration(milliseconds: 190),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Label('模拟', fg: amber, bg: Color(0xfffff1de)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              compact ? '选择设备，查看它在任务中的分工。' : '以下设备和状态仅供体验。选择一台，看看它在同一项任务中的分工。',
              style: type(14, color: body),
            ),
          ),
        ],
      ),
      SizedBox(height: compact ? 12 : 19),
      for (var i = 0; i < _example.length; i++) _row(i),
      SizedBox(height: compact ? 5 : 9),
      Container(
        key: detailsKey,
        padding: EdgeInsets.all(compact ? 12 : 17),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_example[selected].$2} · ${_example[selected].$4}',
              style: type(15, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              _example[selected].$6,
              style: type(14, color: body, height: 1.55),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _row(int index) {
    final (shape, name, system, role, status, _) = _example[index];
    final offline = status == '离线';
    final active = index == selected;
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 6 : 8),
      child: Semantics(
        button: true,
        selected: active,
        child: Material(
          color: active ? const Color(0xfff1f8f2) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: active ? const Color(0xff71a78d) : line),
          ),
          child: InkWell(
            key: ValueKey('device-example-$index'),
            borderRadius: BorderRadius.circular(14),
            onTap: () => select(index),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: compact ? 8 : 14,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 360;
                  return Row(
                    children: [
                      DeviceArt(shape, size: narrow ? 45 : 73, dim: offline),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: type(15, weight: FontWeight.w600),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$system · $role',
                              style: type(12, color: subtle),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Label(
                        status,
                        dot: true,
                        fg: offline ? subtle : forest,
                        bg: offline ? surface : tint,
                      ),
                      if (!narrow) ...[
                        const SizedBox(width: 10),
                        Icon(
                          active ? LucideIcons.check : LucideIcons.chevronRight,
                          size: 16,
                          color: active ? accent : muted,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
