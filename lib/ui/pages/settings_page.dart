import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../theme.dart';
import '../widgets/permission_picker_popover.dart';

enum _SettingsPageId {
  general,
  application,
  appearance,
  shortcuts,
  notifications,
  models,
  environment,
  browser,
  project,
  conversations,
  account,
}

/// Full 1:1 Antigravity 2.0 two-column Settings view styled in borderless
/// Material 3 Expressive (`kequi`): left settings navigation + search + Projects
/// + Account card, right animated content pane with close (`×`) button.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    required this.onBackToChat,
    this.initialOpenAccount = false,
  });

  final AgyController controller;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  final VoidCallback onBackToChat;
  final bool initialOpenAccount;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _authCodeCtrl = TextEditingController();

  late _SettingsPageId _activePage;
  String? _selectedProjectId;
  String _searchQuery = '';
  bool _showAllProjects = false;
  bool _showAdvancedLogs = false;

  // UI-level preferences matching Antigravity 2.0 General / Application / Browser / Notifications
  String _interfaceLayout = 'engineering'; // knowledge | engineering
  String _remotePermissionPreset = kPresetTurbo;
  String _queuedDelivery = 'queue'; // queue | immediate
  String _sendKeyMode = 'enter'; // enter | ctrl_enter
  double _voiceVolume = 1.0;
  bool _preventSleep = false;
  bool _keepInMenuBar = false;
  bool _remoteControlEnabled = true;
  bool _notifyTaskComplete = true;
  bool _notifyPermissionPrompt = true;
  bool _notifySound = false;
  bool _browserToolsEnabled = true;
  bool _browserHeadless = false;

  @override
  void initState() {
    super.initState();
    _activePage = widget.initialOpenAccount
        ? _SettingsPageId.account
        : _SettingsPageId.general;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _authCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLsBinary() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Select language_server binary',
    );
    final path = files.isNotEmpty ? files.first.path : null;
    if (path != null && path.isNotEmpty) {
      widget.controller.updateClientSettings(
        widget.controller.settings.copyWith(languageServerPath: path),
      );
    }
  }

  Future<void> _openInExplorer(String fsPath) async {
    if (fsPath.isEmpty) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [fsPath]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [fsPath]);
      } else {
        await Process.start('xdg-open', [fsPath]);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Left Settings Navigation Rail (236px, matching Antigravity 2.0)
        Container(
          width: 236,
          color: scheme.surfaceContainerLowest,
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 12),
          child: _buildLeftNav(context, ctrl),
        ),
        // Right Settings Content Surface
        Expanded(
          child: Material(
            color: scheme.surface,
            borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                AnimatedSwitcher(
                  duration: ExpressiveMotion.durationFast,
                  switchInCurve: ExpressiveMotion.emphasizedDecelerate,
                  switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: child,
                  ),
                  child: KeyedSubtree(
                    key: ValueKey('$_activePage:$_selectedProjectId'),
                    child: _buildActivePageContent(context, ctrl),
                  ),
                ),
                // Top-right Close (`×`) button matching Antigravity 2.0
                Positioned(
                  top: 12,
                  right: 14,
                  child: Tooltip(
                    message: 'Close settings (Esc)',
                    child: IconButton(
                      onPressed: widget.onBackToChat,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 19,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLeftNav(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final q = _searchQuery.toLowerCase();
    final projects = ctrl.visibleProjects;
    final shownProjects =
        _showAllProjects || q.isNotEmpty ? projects : projects.take(3).toList();

    final navEntries = <(_SettingsPageId, String, String)>[
      (_SettingsPageId.general, 'General', 'permissions layout input voice'),
      (_SettingsPageId.application, 'Application', 'sleep remote version server logs'),
      (_SettingsPageId.appearance, 'Appearance', 'theme dark light dynamic color font'),
      (_SettingsPageId.shortcuts, 'Shortcuts', 'keyboard hotkeys ctrl enter'),
      (_SettingsPageId.notifications, 'Notifications', 'alerts sound'),
      (_SettingsPageId.models, 'Models', 'quota usage gemini claude default'),
      (_SettingsPageId.environment, 'Environment', 'local cloud workspace cli'),
      (_SettingsPageId.browser, 'Browser', 'web subagent headless'),
    ];

    final filteredNav = navEntries
        .where((e) =>
            q.isEmpty ||
            e.$2.toLowerCase().contains(q) ||
            e.$3.contains(q))
        .toList();

    final auth = ctrl.authStatus;
    final activeAcct = ctrl.activeAccount;
    final displayName = auth.userName.isNotEmpty
        ? auth.userName
        : (auth.userEmail.isNotEmpty ? auth.userEmail : activeAcct.displayTitle);
    final displayEmail =
        auth.userEmail.isNotEmpty ? auth.userEmail : activeAcct.email;
    final badge = auth.planBadge.isNotEmpty ? auth.planBadge : activeAcct.planBadge;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search settings pill
        Material(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _searchQuery = v.trim()),
            style: Theme.of(context).textTheme.bodySmall,
            decoration: InputDecoration(
              hintText: 'Search settings',
              hintStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              border: InputBorder.none,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              _navSectionTitle(context, 'Settings'),
              for (final entry in filteredNav)
                _leftNavItem(
                  context,
                  label: entry.$2,
                  selected: _activePage == entry.$1,
                  onTap: () => setState(() {
                    _activePage = entry.$1;
                    _selectedProjectId = null;
                  }),
                ),
              if (projects.isNotEmpty) ...[
                const SizedBox(height: 12),
                _navSectionTitle(context, 'Projects'),
                for (final proj in shownProjects)
                  if (q.isEmpty || proj.name.toLowerCase().contains(q))
                    _leftNavItem(
                      context,
                      label: proj.name,
                      selected: _activePage == _SettingsPageId.project &&
                          _selectedProjectId == proj.id,
                      onTap: () => setState(() {
                        _activePage = _SettingsPageId.project;
                        _selectedProjectId = proj.id;
                      }),
                    ),
                if (projects.length > 3 && q.isEmpty)
                  _leftNavItem(
                    context,
                    label: _showAllProjects ? 'Show Less' : 'Show All',
                    muted: true,
                    selected: false,
                    onTap: () =>
                        setState(() => _showAllProjects = !_showAllProjects),
                  ),
              ],
              const SizedBox(height: 12),
              _navSectionTitle(context, 'Not in Project'),
              _leftNavItem(
                context,
                label: 'Conversations',
                selected: _activePage == _SettingsPageId.conversations,
                onTap: () => setState(() {
                  _activePage = _SettingsPageId.conversations;
                  _selectedProjectId = null;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Bottom Account card (opens Accounts & Pro switcher page inside Settings)
        Material(
          color: _activePage == _SettingsPageId.account
              ? scheme.secondaryContainer
              : scheme.surfaceContainerLow,
          borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() {
              _activePage = _SettingsPageId.account;
              _selectedProjectId = null;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      displayName.isNotEmpty
                          ? displayName.substring(0, 1).toUpperCase()
                          : 'A',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                            if (badge.isNotEmpty) ...[
                              const SizedBox(width: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  badge,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onPrimaryContainer,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (displayEmail.isNotEmpty && displayEmail != displayName)
                          Text(
                            displayEmail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  fontSize: 10.5,
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _navSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }

  Widget _leftNavItem(
    BuildContext context, {
    required String label,
    required bool selected,
    bool muted = false,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : (muted ? scheme.onSurfaceVariant : scheme.onSurface),
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActivePageContent(BuildContext context, AgyController ctrl) {
    return switch (_activePage) {
      _SettingsPageId.general => _buildGeneralPage(context, ctrl),
      _SettingsPageId.application => _buildApplicationPage(context, ctrl),
      _SettingsPageId.appearance => _buildAppearancePage(context, ctrl),
      _SettingsPageId.shortcuts => _buildShortcutsPage(context),
      _SettingsPageId.notifications => _buildNotificationsPage(context),
      _SettingsPageId.models => _buildModelsPage(context, ctrl),
      _SettingsPageId.environment => _buildEnvironmentPage(context, ctrl),
      _SettingsPageId.browser => _buildBrowserPage(context),
      _SettingsPageId.project => _buildProjectPage(context, ctrl),
      _SettingsPageId.conversations => _buildConversationsPage(context, ctrl),
      _SettingsPageId.account => _buildAccountPage(context, ctrl),
    };
  }

  Widget _pageShell(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(36, 26, 48, 36),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 20),
                ...children,
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _groupTitle(BuildContext context, String title, {String? subtitle}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 1. General (1:1 with Antigravity 2.0 General settings screenshot)
  // ---------------------------------------------------------------------------
  Widget _buildGeneralPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return _pageShell(
      context,
      title: 'General',
      subtitle:
          'Configure agent execution, queued message delivery, and permissions.',
      children: [
        _groupTitle(context, 'Interface Layout'),
        Row(
          children: [
            Expanded(
              child: _layoutOptionCard(
                context,
                icon: Icons.work_outline_rounded,
                title: 'Knowledge Work',
                description:
                    'Simplified interface for research, writing, and everyday tasks.',
                selected: _interfaceLayout == 'knowledge',
                onTap: () => setState(() => _interfaceLayout = 'knowledge'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _layoutOptionCard(
                context,
                icon: Icons.construction_outlined,
                title: 'Software Engineering',
                description:
                    'Full interface for coding, developer tools, and managing agents.',
                selected: _interfaceLayout == 'engineering',
                onTap: () => setState(() => _interfaceLayout = 'engineering'),
              ),
            ),
          ],
        ),
        _groupTitle(
          context,
          'Permissions',
          subtitle:
              'Configure what the agent can do in local and remote conversations.',
        ),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'This computer',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Controls the actions the agent can take.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _permissionDropdown(
                    context,
                    value: ctrl.globalPermissionPreset,
                    enabled: ctrl.serverStatus.isRunning,
                    onChanged: (p) =>
                        ctrl.setPermissionPreset(p, saveAsGlobal: true),
                  ),
                ],
              ),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Remote',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Controls permissions for remote conversations.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _permissionDropdown(
                    context,
                    value: _remotePermissionPreset,
                    enabled: true,
                    onChanged: (p) =>
                        setState(() => _remotePermissionPreset = p),
                  ),
                ],
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Input Box'),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Queued messages',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Configure when follow-up messages are sent.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _inlinePillToggle(
                    context,
                    options: const [
                      ('queue', 'Queue'),
                      ('immediate', 'Send Immediately'),
                    ],
                    selected: _queuedDelivery,
                    onSelected: (v) => setState(() => _queuedDelivery = v),
                  ),
                ],
              ),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Send message',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Choose which key sends a message in the chat composer.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _inlinePillToggle(
                    context,
                    options: const [
                      ('enter', 'Enter'),
                      ('ctrl_enter', 'Ctrl+Enter'),
                    ],
                    selected: _sendKeyMode,
                    onSelected: (v) => setState(() => _sendKeyMode = v),
                  ),
                ],
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Voice mode'),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Volume',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'How loud Antigravity\'s voice is.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: Slider(
                      value: _voiceVolume,
                      onChanged: (v) => setState(() => _voiceVolume = v),
                    ),
                  ),
                  Text(
                    '${(_voiceVolume * 100).round()}%',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _layoutOptionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? scheme.secondaryContainer.withValues(alpha: 0.65)
          : scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.35,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _permissionDropdown(
    BuildContext context, {
    required String value,
    required bool enabled,
    required ValueChanged<String> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    String labelFor(String preset) => switch (preset) {
          kPresetRequestReview => 'Request Review',
          kPresetTurbo => 'Turbo',
          _ => 'Auto',
        };
    return PopupMenuButton<String>(
      enabled: enabled,
      onSelected: onChanged,
      itemBuilder: (_) => const [
        PopupMenuItem(
          value: kPresetRequestReview,
          child: Text('Request Review'),
        ),
        PopupMenuItem(value: kPresetAuto, child: Text('Auto')),
        PopupMenuItem(value: kPresetTurbo, child: Text('Turbo')),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              labelFor(value),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  Widget _inlinePillToggle(
    BuildContext context, {
    required List<(String, String)> options,
    required String selected,
    required ValueChanged<String> onSelected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in options)
            Material(
              color: selected == opt.$1
                  ? scheme.surfaceContainerHighest
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onSelected(opt.$1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Text(
                    opt.$2,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: selected == opt.$1
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected == opt.$1
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 2. Application (1:1 with Antigravity 2.0 Application settings screenshot)
  // ---------------------------------------------------------------------------
  Widget _buildApplicationPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final status = ctrl.serverStatus;
    final settings = ctrl.settings;

    return _pageShell(
      context,
      title: 'Application',
      subtitle: 'Manage Antigravity app settings.',
      children: [
        _groupTitle(context, 'General'),
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Prevent sleep',
              subtitle: 'Prevent the computer from sleeping while the app is running.',
              value: _preventSleep,
              onChanged: (v) => setState(() => _preventSleep = v),
            ),
            _switchTile(
              context,
              title: 'Keep in menu bar',
              subtitle:
                  'Keep the app accessible from the tray when all windows are closed.',
              value: _keepInMenuBar,
              onChanged: (v) => setState(() => _keepInMenuBar = v),
            ),
            _switchTile(
              context,
              title: 'Auto-start language_server',
              subtitle: 'Start the local Antigravity backend automatically on launch.',
              value: settings.autoStartServer,
              onChanged: (v) => ctrl.updateClientSettings(
                settings.copyWith(autoStartServer: v),
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Remote Control'),
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Enable Remote Control',
              subtitle: 'Work with local agents from another device.',
              value: _remoteControlEnabled,
              onChanged: (v) => setState(() => _remoteControlEnabled = v),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Device name',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          Platform.localHostname,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                fontFamily: 'Consolas',
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Language Server'),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          status.isRunning
                              ? 'Running on 127.0.0.1:${status.port}'
                              : 'Status: ${status.state}',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          status.isRunning
                              ? 'PID ${status.pid ?? "-"} • ${ctrl.models.length} models • ${ctrl.conversations.length} chats'
                              : 'Official standalone Antigravity backend',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (status.isRunning) ...[
                    TextButton(
                      onPressed: ctrl.stopServer,
                      child: const Text('Stop'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonal(
                      onPressed: ctrl.startServer,
                      child: const Text('Restart'),
                    ),
                  ] else
                    FilledButton(
                      onPressed: status.isStarting ? null : ctrl.startServer,
                      child: Text(status.isStarting ? 'Starting…' : 'Start'),
                    ),
                ],
              ),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              onTap: _pickLsBinary,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Binary path',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          settings.languageServerPath ??
                              ctrl.discoveredBinaryPath ??
                              'Not detected',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                fontFamily: 'Consolas',
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Browse',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Version'),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'App version',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ),
                  Text(
                    '2.39.0',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFamily: 'Consolas',
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () =>
                setState(() => _showAdvancedLogs = !_showAdvancedLogs),
            icon: Icon(
              _showAdvancedLogs
                  ? Icons.keyboard_arrow_down_rounded
                  : Icons.chevron_right_rounded,
              size: 18,
            ),
            label: Text('Advanced Settings (${ctrl.logs.length} logs)'),
          ),
        ),
        AnimatedSize(
          duration: ExpressiveMotion.durationFast,
          curve: ExpressiveMotion.emphasizedDecelerate,
          child: _showAdvancedLogs
              ? Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _logsCard(context, ctrl),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 3. Appearance
  // ---------------------------------------------------------------------------
  Widget _buildAppearancePage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ctrl.settings;

    return _pageShell(
      context,
      title: 'Appearance',
      subtitle: 'Customize theme mode, dynamic color, and chat presentation.',
      children: [
        _groupTitle(context, 'Theme'),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Theme mode',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Match your operating system or force Light / Dark.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _inlinePillToggle(
                    context,
                    options: const [
                      ('system', 'System'),
                      ('light', 'Light'),
                      ('dark', 'Dark'),
                    ],
                    selected: settings.themeMode,
                    onSelected: (v) => ctrl.updateClientSettings(
                      settings.copyWith(themeMode: v),
                    ),
                  ),
                ],
              ),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Use system dynamic color',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      Switch(
                        value: settings.useDynamicColor,
                        onChanged: (v) => ctrl.updateClientSettings(
                          settings.copyWith(useDynamicColor: v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    children: [
                      for (final argb in kAgySeedPalette)
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => ctrl.updateClientSettings(
                            settings.copyWith(
                              seedColorArgb: argb,
                              useDynamicColor: false,
                            ),
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Color(argb),
                              shape: BoxShape.circle,
                            ),
                            child: settings.seedColorArgb == argb &&
                                    !settings.useDynamicColor
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Chat Display'),
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Show model thinking blocks',
              subtitle: 'Display collapsible Thought process timers in replies.',
              value: settings.showThinking,
              onChanged: (v) => ctrl.updateClientSettings(
                settings.copyWith(showThinking: v),
              ),
            ),
            _switchTile(
              context,
              title: 'Show tool execution steps',
              subtitle: 'Show command runs, file reads, and MCP calls inline.',
              value: settings.showToolSteps,
              onChanged: (v) => ctrl.updateClientSettings(
                settings.copyWith(showToolSteps: v),
              ),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Code font size',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Applies to code blocks, diffs, and terminal.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: Slider(
                      min: 11,
                      max: 17,
                      divisions: 6,
                      value: settings.codeFontSize.clamp(11.0, 17.0),
                      onChanged: (v) => ctrl.updateClientSettings(
                        settings.copyWith(codeFontSize: v),
                      ),
                    ),
                  ),
                  Text(
                    '${settings.codeFontSize.round()}px',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 4. Shortcuts
  // ---------------------------------------------------------------------------
  Widget _buildShortcutsPage(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const rows = [
      ('Toggle sidebar', 'Ctrl + B'),
      ('Send message', 'Enter'),
      ('Insert new line', 'Shift + Enter'),
      ('Close settings / return to chat', 'Esc'),
      ('Slash commands', '/'),
      ('Mention file or folder', '@'),
    ];
    return _pageShell(
      context,
      title: 'Shortcuts',
      subtitle: 'Keyboard shortcuts across Antigravity.',
      children: [
        ExpressiveGroup(
          children: [
            for (final r in rows)
              ExpressiveGroupTile(
                color: scheme.surfaceContainerLow,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.$1,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        r.$2,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 5. Notifications
  // ---------------------------------------------------------------------------
  Widget _buildNotificationsPage(BuildContext context) {
    return _pageShell(
      context,
      title: 'Notifications',
      subtitle: 'Choose when Antigravity alerts you.',
      children: [
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Agent completed task',
              subtitle: 'Show a desktop notification when a run finishes.',
              value: _notifyTaskComplete,
              onChanged: (v) => setState(() => _notifyTaskComplete = v),
            ),
            _switchTile(
              context,
              title: 'Permission & question prompts',
              subtitle: 'Notify when the agent is waiting for your input.',
              value: _notifyPermissionPrompt,
              onChanged: (v) => setState(() => _notifyPermissionPrompt = v),
            ),
            _switchTile(
              context,
              title: 'Notification sounds',
              subtitle: 'Play a subtle chime for alerts.',
              value: _notifySound,
              onChanged: (v) => setState(() => _notifySound = v),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 6. Models
  // ---------------------------------------------------------------------------
  Widget _buildModelsPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final groups = ModelFamilyGroup.fromModels(ctrl.models);
    final selected = ctrl.selectedModelOption;

    return _pageShell(
      context,
      title: 'Models',
      subtitle: 'Inspect live quota usage and choose your default model.',
      children: [
        if (ctrl.quotaGroups.isNotEmpty) ...[
          _groupTitle(context, 'Usage & Quotas'),
          ExpressiveGroup(
            children: [
              for (final qg in ctrl.quotaGroups)
                ExpressiveGroupTile(
                  color: scheme.surfaceContainerLow,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        qg.displayName,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const SizedBox(height: 8),
                      for (final b in qg.buckets) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                b.shortWindowLabel,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            Text(
                              '${(b.remainingFraction * 100).round()}% left',
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: b.remainingFraction.clamp(0.0, 1.0),
                            minHeight: 5,
                            backgroundColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
        _groupTitle(context, 'Available Models (${ctrl.models.length})'),
        if (groups.isEmpty)
          ExpressiveCard(
            color: scheme.surfaceContainerLow,
            corner: ExpressiveShape.large,
            padding: const EdgeInsets.all(16),
            child: Text(
              'No models loaded from language_server yet.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          )
        else
          ExpressiveGroup(
            children: [
              for (final g in groups)
                ExpressiveGroupTile(
                  color: selected?.familyName == g.familyName
                      ? scheme.secondaryContainer.withValues(alpha: 0.55)
                      : scheme.surfaceContainerLow,
                  onTap: () => ctrl.selectModel(g.defaultVariant),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              g.familyName,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            if (g.variants.length > 1)
                              Text(
                                g.variants
                                    .map((v) => v.variantLabel)
                                    .where((s) => s.isNotEmpty)
                                    .join(' • '),
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                          ],
                        ),
                      ),
                      if (selected?.familyName == g.familyName)
                        Icon(Icons.check_rounded, size: 17, color: scheme.primary),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 7. Environment
  // ---------------------------------------------------------------------------
  Widget _buildEnvironmentPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return _pageShell(
      context,
      title: 'Environment',
      subtitle: 'Default execution target and language_server diagnostics.',
      children: [
        _groupTitle(context, 'Default Execution Target'),
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New conversations run on',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Switch between local machine and remote Cloud sandbox.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  _inlinePillToggle(
                    context,
                    options: const [
                      ('local', 'This Computer'),
                      ('cloud', 'Cloud'),
                    ],
                    selected: ctrl.executionMode,
                    onSelected: ctrl.setExecutionMode,
                  ),
                ],
              ),
            ),
          ],
        ),
        _groupTitle(context, 'Language Server Logs (${ctrl.logs.length})'),
        _logsCard(context, ctrl),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 8. Browser
  // ---------------------------------------------------------------------------
  Widget _buildBrowserPage(BuildContext context) {
    return _pageShell(
      context,
      title: 'Browser',
      subtitle: 'Configure built-in browser subagent settings.',
      children: [
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Enable browser tools',
              subtitle: 'Allow agents to open pages and inspect live web UIs.',
              value: _browserToolsEnabled,
              onChanged: (v) => setState(() => _browserToolsEnabled = v),
            ),
            _switchTile(
              context,
              title: 'Headless browser mode',
              subtitle: 'Run browser automation without showing a visible window.',
              value: _browserHeadless,
              onChanged: (v) => setState(() => _browserHeadless = v),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 9. Project detail page
  // ---------------------------------------------------------------------------
  Widget _buildProjectPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final proj = ctrl.visibleProjects
        .where((p) => p.id == _selectedProjectId)
        .firstOrNull;
    if (proj == null) {
      return _pageShell(
        context,
        title: 'Project',
        subtitle: 'Select a project from the left menu.',
        children: const [],
      );
    }
    final fsPath = proj.workspaceUris.isNotEmpty
        ? fileUriToPath(proj.workspaceUris.first)
        : '';

    return _pageShell(
      context,
      title: proj.name,
      subtitle: fsPath.isNotEmpty ? fsPath : 'Project configuration',
      children: [
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Conversations',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          '${proj.conversationIds.length} conversations in this project',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () {
                      ctrl.startNewConversationInProject(proj);
                      widget.onBackToChat();
                    },
                    child: const Text('New Conversation'),
                  ),
                ],
              ),
            ),
            if (fsPath.isNotEmpty)
              ExpressiveGroupTile(
                color: scheme.surfaceContainerLow,
                onTap: () => _openInExplorer(fsPath),
                child: Row(
                  children: [
                    const Icon(Icons.folder_open_rounded, size: 18),
                    const SizedBox(width: 12),
                    const Expanded(child: Text('Open Folder in Explorer')),
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              onTap: () async {
                await ctrl.deleteProject(proj.id);
                if (mounted) {
                  setState(() {
                    _activePage = _SettingsPageId.general;
                    _selectedProjectId = null;
                  });
                }
              },
              child: Row(
                children: [
                  Icon(Icons.delete_outline_rounded, size: 18, color: scheme.error),
                  const SizedBox(width: 12),
                  Text(
                    'Delete Project',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 10. Not in Project -> Conversations
  // ---------------------------------------------------------------------------
  Widget _buildConversationsPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final assigned = <String>{
      for (final p in ctrl.visibleProjects) ...p.conversationIds,
    };
    final unassigned = ctrl.conversations
        .where((c) => !c.archived && !assigned.contains(c.cascadeId))
        .length;

    return _pageShell(
      context,
      title: 'Conversations',
      subtitle: 'Standalone conversations not attached to a project.',
      children: [
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$unassigned standalone conversations',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          'Start a new conversation without attaching a workspace folder.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () {
                      ctrl.startNewDraft();
                      widget.onBackToChat();
                    },
                    child: const Text('New Conversation'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 11. Account & Pro Switcher
  // ---------------------------------------------------------------------------
  Widget _buildAccountPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final auth = ctrl.authStatus;

    return _pageShell(
      context,
      title: 'Account & Authentication',
      subtitle: 'Switch locally between saved Google / Pro accounts in 1 click.',
      children: [
        ExpressiveGroup(
          children: [
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  const ExpressiveIconBadge(
                    icon: Icons.person_rounded,
                    accent: ExpressiveAccent.primary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                auth.hasValidAuth
                                    ? (auth.userEmail.isNotEmpty
                                        ? auth.userEmail
                                        : 'Signed in')
                                    : 'Not signed in',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (auth.planBadge.isNotEmpty) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  auth.planBadge,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: scheme.onPrimaryContainer,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (auth.planName.isNotEmpty || auth.projectId.isNotEmpty)
                          Text(
                            [auth.planName, auth.projectId]
                                .where((s) => s.isNotEmpty)
                                .join(' • '),
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        if (auth.failureSummary != null)
                          Text(
                            auth.failureSummary!,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.error,
                                ),
                          ),
                      ],
                    ),
                  ),
                  if (auth.hasValidAuth)
                    FilledButton.tonal(
                      onPressed: ctrl.serverStatus.isRunning ? ctrl.logout : null,
                      child: const Text('Sign out'),
                    )
                  else
                    FilledButton(
                      onPressed: ctrl.serverStatus.isRunning && !ctrl.loginInProgress
                          ? ctrl.startLogin
                          : null,
                      child: Text(ctrl.loginInProgress ? 'Signing in…' : 'Sign in'),
                    ),
                ],
              ),
            ),
            if (ctrl.loginInProgress && ctrl.loginUrl != null)
              ExpressiveGroupTile(
                color: scheme.surfaceContainerLow,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Waiting for Google OAuth sign-in…',
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        TextButton(
                          onPressed: ctrl.reopenLoginUrl,
                          child: const Text('Open browser'),
                        ),
                        TextButton(
                          onPressed: ctrl.cancelLogin,
                          child: const Text('Cancel'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Material(
                            color: scheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(14),
                            child: TextField(
                              controller: _authCodeCtrl,
                              decoration: const InputDecoration(
                                hintText: 'Paste OAuth code…',
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          onPressed: () => ctrl.submitAuthCode(_authCodeCtrl.text),
                          child: const Text('Submit'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            for (final acct in ctrl.sortedAccounts)
              _savedAccountTile(context, ctrl, acct),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              onTap: () => ctrl.addAccount(),
              child: Row(
                children: [
                  Icon(
                    Icons.person_add_outlined,
                    size: 19,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Add another account (Google / Pro)',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _savedAccountTile(
    BuildContext context,
    AgyController ctrl,
    AccountProfile acct,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final active = acct.id == ctrl.activeAccount.id;
    final badge = acct.planBadge;

    return ExpressiveGroupTile(
      color: active
          ? scheme.secondaryContainer.withValues(alpha: 0.55)
          : scheme.surfaceContainerLow,
      onTap: active ? null : () => ctrl.switchAccount(acct.id),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: active
                ? scheme.primaryContainer
                : scheme.surfaceContainerHighest,
            child: Text(
              acct.displayTitle.isNotEmpty
                  ? acct.displayTitle.substring(0, 1).toUpperCase()
                  : 'A',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: active
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        acct.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                            ),
                      ),
                    ),
                    if (badge.isNotEmpty) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: acct.isPro
                              ? scheme.primaryContainer
                              : scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badge,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: acct.isPro
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  acct.planName.isNotEmpty ? acct.planName : acct.appDataDir,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          if (active)
            Text(
              'Active',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
            )
          else ...[
            TextButton(
              onPressed: () => ctrl.switchAccount(acct.id),
              child: const Text('Switch'),
            ),
            if (acct.id != 'default')
              IconButton(
                tooltip: 'Remove profile',
                visualDensity: VisualDensity.compact,
                onPressed: () => ctrl.removeAccount(acct.id),
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 17,
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _switchTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return ExpressiveGroupTile(
      color: scheme.surfaceContainerLow,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _logsCard(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return ExpressiveCard(
      color: scheme.surfaceContainerLowest,
      corner: ExpressiveShape.large,
      padding: const EdgeInsets.all(14),
      child: SizedBox(
        height: 220,
        child: SingleChildScrollView(
          reverse: true,
          child: SelectableText(
            ctrl.logs.isEmpty ? 'No logs yet.' : ctrl.logs.join('\n'),
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 11.5,
              height: 1.4,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
