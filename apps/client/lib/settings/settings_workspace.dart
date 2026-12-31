import 'package:flutter/material.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:onagents_client_sdk/onagents_client_sdk.dart';
import 'package:onagents_ui/onagents_ui.dart';

import 'about_pane.dart';
import 'account_pane.dart';
import 'local_pane.dart';
import 'model_provider_pane.dart';

class _SettingsSection {
  const _SettingsSection(this.id, this.title, this.icon);
  final String id, title;
  final IconData icon;
}

const _sections = [
  _SettingsSection('account', '账户登录', LucideIcons.logIn),
  _SettingsSection('model', '模型接口', LucideIcons.brainCircuit),
  _SettingsSection('local', '本机服务', LucideIcons.server),
  _SettingsSection('about', '关于', LucideIcons.info),
];

class SettingsWorkspace extends StatefulWidget {
  const SettingsWorkspace({
    super.key,
    this.session,
    this.dataDirOverride,
    this.initialSection,
    this.login,
  });

  final LocalSession? session;
  final String? dataDirOverride;
  final String? initialSection;
  final AccountLogin? login;

  @override
  State<SettingsWorkspace> createState() => _SettingsWorkspaceState();
}

class _SettingsWorkspaceState extends State<SettingsWorkspace> {
  late int index;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialSection;
    final found = initial == null
        ? 0
        : _sections.indexWhere((s) => s.id == initial);
    index = found < 0 ? 0 : found;
  }

  Widget _tab(int i, {required bool expand}) {
    final section = _sections[i];
    final selected = i == index;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: expand
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Icon(section.icon, size: 16, color: selected ? accent : subtle),
        const SizedBox(width: 7),
        Text(
          section.title,
          style: type(
            13,
            color: selected ? accent : body,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ],
    );
    final button = Material(
      key: ValueKey('settings-nav-${section.id}'),
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        hoverColor: const Color(0x0d17614c),
        onTap: () => setState(() => index = i),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? line : Colors.transparent),
            boxShadow: selected
                ? const [
                    BoxShadow(
                      color: Color(0x0a163a33),
                      blurRadius: 8,
                      offset: Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: content,
        ),
      ),
    );
    return expand ? Expanded(child: button) : button;
  }

  Widget _tabs({required bool expand}) {
    final items = [
      for (var i = 0; i < _sections.length; i++)
        expand
            ? _tab(i, expand: true)
            : Padding(
                padding: EdgeInsets.only(
                  right: i == _sections.length - 1 ? 0 : 4,
                ),
                child: _tab(i, expand: false),
              ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(expand ? 28 : 16, 18, expand ? 28 : 16, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: line),
            ),
            child: expand
                ? Row(children: items)
                : SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: items),
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final panes = [
      AccountPane(dataDirOverride: widget.dataDirOverride, login: widget.login),
      ModelProviderPane(dataDirOverride: widget.dataDirOverride),
      LocalServicePane(
        session: widget.session,
        dataDirOverride: widget.dataDirOverride,
      ),
      AboutPane(dataDirOverride: widget.dataDirOverride),
    ];
    return ColoredBox(
      color: paper,
      child: LayoutBuilder(
        builder: (context, limits) {
          final expand = limits.maxWidth >= 700;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _tabs(expand: expand),
              Expanded(
                child: IndexedStack(index: index, children: panes),
              ),
            ],
          );
        },
      ),
    );
  }
}
