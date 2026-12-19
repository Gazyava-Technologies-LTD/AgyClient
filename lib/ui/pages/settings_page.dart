import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/diag_reporter.dart';
import '../../core/models.dart';
import '../../core/update_checker.dart';
import '../theme.dart';
import '../widgets/dialog_lifecycle.dart';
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

/// Navigation stays visible while individual settings pages scroll.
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
  final _authCodeCtrl = TextEditingController();
  final _applicationDraft = _ApplicationDraft();
  final _expandedBreakdowns = <String>{};

  late _SettingsPageId _activePage;
  String? _selectedProjectId;

  void _selectPage(_SettingsPageId page, [String? projectId]) {
    setState(() {
      _activePage = page;
      _selectedProjectId = projectId;
    });
  }

  @override
  void initState() {
    super.initState();
    _activePage = widget.initialOpenAccount
        ? _SettingsPageId.account
        : _SettingsPageId.general;
  }

  @override
  void dispose() {
    _authCodeCtrl.dispose();
    _applicationDraft.deviceName.dispose();
    super.dispose();
  }

  Future<void> _openInExplorer(String fsPath) async {
    final cmd = buildExternalFileOpenCommand(fsPath);
    if (cmd == null) return;
    try {
      await Process.start(cmd.executable, cmd.arguments);
    } catch (e) {
      reportCaughtError('OPEN_EXTERNAL', e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ColoredBox(
      color: scheme.surfaceContainerLow,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 240,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _SettingsNavigation(
                controller: ctrl,
                activePage: _activePage,
                selectedProjectId: _selectedProjectId,
                onSelect: _selectPage,
              ),
            ),
          ),
          Expanded(
            child: Material(
              color: scheme.surface,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedSwitcher(
                    duration: reduceMotion ? Duration.zero : ExpressiveMotion.durationFast,
                    switchInCurve: ExpressiveMotion.emphasizedDecelerate,
                    switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [
                        for (final page in previous)
                          ExcludeFocus(
                            child: ExcludeSemantics(child: IgnorePointer(child: page)),
                          ),
                        ?current,
                      ],
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('$_activePage:$_selectedProjectId'),
                      child: _buildActivePageContent(ctrl),
                    ),
                  ),
                  PositionedDirectional(
                    top: 12,
                    end: 12,
                    child: IconButton(
                      tooltip: 'Close settings (Esc)',
                      onPressed: widget.onBackToChat,
                      icon: const Icon(Icons.close_rounded, size: 22),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActivePageContent(AgyController ctrl) {
    Widget listen(
      Listenable changes,
      Widget Function(BuildContext, AgyController) build,
    ) => ListenableBuilder(
      listenable: changes,
      builder: (context, _) => build(context, ctrl),
    );

    return switch (_activePage) {
      _SettingsPageId.general => _GeneralSettings(ctrl),
      _SettingsPageId.application => _ApplicationSettings(
        ctrl,
        _applicationDraft,
      ),
      _SettingsPageId.appearance => _AppearanceSettings(ctrl),
      _SettingsPageId.shortcuts => listen(
        ctrl.settingsChanges,
        _buildShortcutsPage,
      ),
      _SettingsPageId.notifications => listen(
        ctrl.settingsChanges,
        _buildNotificationsPage,
      ),
      _SettingsPageId.models => listen(
        Listenable.merge([ctrl.settingsChanges, ctrl.serverChanges]),
        _buildModelsPage,
      ),
      _SettingsPageId.environment => listen(
        Listenable.merge([ctrl.settingsChanges, ctrl.serverChanges]),
        _buildEnvironmentPage,
      ),
      _SettingsPageId.browser => listen(
        ctrl.settingsChanges,
        _buildBrowserPage,
      ),
      _SettingsPageId.project => listen(ctrl.sidebarChanges, _buildProjectPage),
      _SettingsPageId.conversations => _ConversationSettings(
        ctrl,
        _expandedBreakdowns,
      ),
      _SettingsPageId.account => _AccountSettings(ctrl, _authCodeCtrl),
    };
  }

  // ---------------------------------------------------------------------------
  // 4. Shortcuts
  // ---------------------------------------------------------------------------
  Widget _buildShortcutsPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final ctrlEnter = ctrl.settings.sendKeyMode == 'ctrl_enter';
    final rows = [
      ('Command palette', 'Ctrl + K'),
      ('New conversation', 'Ctrl + N'),
      ('New window', 'Ctrl + Shift + N'),
      ('Settings', 'Ctrl + ,'),
      ('Toggle sidebar', 'Ctrl + B'),
      ('Toggle inspector', r'Ctrl + \'),
      ('Terminal', 'Ctrl + J'),
      ('Overview', 'Ctrl + Shift + O'),
      ('Find in chat or editor', 'Ctrl + F'),
      ('Save in editor', 'Ctrl + S'),
      ('Send message', ctrlEnter ? 'Ctrl + Enter' : 'Enter'),
      ('Insert new line', ctrlEnter ? 'Enter' : 'Shift + Enter'),
      ('Close settings / return to chat', 'Esc'),
      ('Slash commands', '/'),
      ('Mention file or folder', '@'),
    ];
    return _pageShell(
      context,
      title: 'Shortcuts',
      subtitle: 'Keyboard shortcuts across Repultion.',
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
  Widget _buildNotificationsPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ctrl.settings;
    final gus = ctrl.geminiUserSettings;
    return _pageShell(
      context,
      title: 'Notifications',
      subtitle: 'Choose when Repultion alerts you.',
      children: [
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Agent completed task',
              subtitle: 'Alert when an active agent run finishes responding.',
              value: settings.notifyTaskComplete,
              onChanged: (v) => ctrl.updateClientSettings(
                settings.copyWith(notifyTaskComplete: v),
              ),
            ),
            _switchTile(
              context,
              title: 'Permission & question prompts',
              subtitle: 'Alert when the agent is waiting for your confirmation.',
              value: settings.notifyPermissionPrompt,
              onChanged: (v) => ctrl.updateClientSettings(
                settings.copyWith(notifyPermissionPrompt: v),
              ),
            ),
            _switchTile(
              context,
              title: 'Notification sounds',
              subtitle: 'Play a system chime for alerts (synced with config.json).',
              value: settings.notifySound,
              onChanged: (v) {
                ctrl.updateClientSettings(settings.copyWith(notifySound: v));
                ctrl.updateGeminiUserSettings(
                  gus.copyWith(enableSoundsForSpecialEvents: v),
                );
              },
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Test alerts & sound',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: ctrl.triggerTestNotification,
                    child: const Text('Test'),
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
          const _SettingsHeading('Usage & Quotas'),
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
        _SettingsHeading('Available Models (${ctrl.models.length})'),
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
      subtitle: 'Execution targets, Cloud availability, and language_server diagnostics.',
      children: [
        const _SettingsHeading('Default Execution Target'),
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
                          ctrl.cloudEnvironments.isNotEmpty
                              ? '${ctrl.cloudEnvironments.length} Capsule environment(s) + ACE Cloud ready.'
                              : 'Local machine or Cloud sandbox (ACE / Production backend).',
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
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cloud sandbox backend',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                        Text(
                          ctrl.cloudEnvironments.isNotEmpty
                              ? 'Capsule: ${ctrl.cloudEnvironments.map((e) => e.capsuleId).join(', ')}'
                              : 'Antigravity Cloud (BACKEND_TYPE_REMOTE_AICODE)',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: ctrl.serverStatus.isRunning
                        ? ctrl.refreshCloudEnvironments
                        : null,
                    child: const Text('Re-check'),
                  ),
                ],
              ),
            ),
          ],
        ),
        _settingsActionRow(
          gap: 0,
          label: _SettingsHeading('Language Server Logs (${ctrl.logs.length})'),
          action: FilledButton.tonalIcon(
            onPressed: () => _exportSupportLogs(context, ctrl),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Download Logs for Support', textAlign: TextAlign.center),
          ),
        ),
        _logsCard(context, ctrl),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 8. Browser
  // ---------------------------------------------------------------------------
  Widget _buildBrowserPage(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final gus = ctrl.geminiUserSettings;
    return _pageShell(
      context,
      title: 'Browser & Billing',
      subtitle: 'Real standalone backend flags stored in ~/.gemini/config/config.json.',
      children: [
        ExpressiveGroup(
          children: [
            _switchTile(
              context,
              title: 'Use AI Credits',
              subtitle:
                  'Allow overage usage with Google AI Credits when plan quota is exhausted.',
              value: gus.useAiCredits,
              onChanged: (v) => ctrl.updateGeminiUserSettings(
                gus.copyWith(useAiCredits: v),
              ),
            ),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Browser subagent',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Managed directly by language_server. Use /browser in chat or install the Chrome DevTools plugin under Plugins.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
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
}

class _SettingsNavigation extends StatefulWidget {
  const _SettingsNavigation({
    required this.controller,
    required this.activePage,
    required this.selectedProjectId,
    required this.onSelect,
  });

  final AgyController controller;
  final _SettingsPageId activePage;
  final String? selectedProjectId;
  final void Function(_SettingsPageId, [String?]) onSelect;

  @override
  State<_SettingsNavigation> createState() => _SettingsNavigationState();
}

class _SettingsNavigationState extends State<_SettingsNavigation> {
  static const _navEntries = <(_SettingsPageId, IconData, String, String)>[
    (
      _SettingsPageId.general, Icons.tune_rounded,
      'General',
      'permissions interface layout knowledge work software engineering input box voice '
          'terminal sandbox shell command allowlist denylist auto-execution internet access policy '
          'non-workspace file access queue queued messages send message ctrl+enter',
    ),
    (
      _SettingsPageId.application, Icons.apps_rounded,
      'Application',
      'prevent sleep auto-start language_server remote control version server logs updates '
          'notifications wsl ssh connect host backends folder binary path',
    ),
    (
      _SettingsPageId.appearance, Icons.palette_outlined,
      'Appearance',
      'theme mode dark light use system dynamic color code font size chat display '
          'thinking blocks tool execution steps context window indicator conversation width',
    ),
    (
      _SettingsPageId.shortcuts, Icons.keyboard_rounded,
      'Shortcuts',
      'keyboard hotkeys ctrl enter keys shortcuts palette sidebar toggle inspector \\ backslash',
    ),
    (
      _SettingsPageId.notifications, Icons.notifications_none_rounded,
      'Notifications',
      'alerts sound agent completed task permission question prompts',
    ),
    (_SettingsPageId.models, Icons.auto_awesome_outlined, 'Models', 'quota usage gemini claude default'),
    (
      _SettingsPageId.environment, Icons.computer_rounded,
      'Environment',
      'local cloud workspace cli default execution target language server logs diagnostics',
    ),
    (
      _SettingsPageId.browser, Icons.language_rounded,
      'Browser',
      'web subagent headless use ai credits billing',
    ),
  ];

  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _showAllProjects = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.controller.sidebarChanges,
      widget.controller.serverChanges,
    ]),
    builder: (context, _) => _buildNavigation(context),
  );

  Widget _buildNavigation(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final q = _searchQuery.toLowerCase();
    final projects = ctrl.visibleProjects;
    final shownProjects = _showAllProjects || q.isNotEmpty
        ? projects
        : projects.take(3).toList();

    final terms = q
        .split(RegExp(r'[\s_+\-]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    bool matches(String label) => terms.every(label.toLowerCase().contains);
    final filteredNav = _navEntries
        .where((e) => matches('${e.$3} ${e.$4}'))
        .toList();
    final filteredProjects = shownProjects
        .where((proj) => matches(proj.name))
        .toList();
    final showNotInProject = matches(
      'conversations customizations skills rules workflows',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: scheme.surfaceContainerHighest,
          shape: const StadiumBorder(),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
            child: Row(
              children: [
                Icon(Icons.search_rounded, size: 20, color: scheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v.trim()),
                    textAlignVertical: TextAlignVertical.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                    decoration: InputDecoration.collapsed(
                      hintText: 'Search settings',
                      hintStyle: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ),
                if (_searchCtrl.text.isNotEmpty)
                  IconButton(
                    constraints: const BoxConstraints.tightFor(width: 36, height: 36),
                    tooltip: 'Clear search',
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _searchQuery = '');
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )
                else
                  const SizedBox(width: 10),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              if (filteredNav.isEmpty && filteredProjects.isEmpty && !showNotInProject)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'No settings found',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              if (filteredNav.isNotEmpty) ...[
                _navSectionTitle(context, 'Settings'),
                for (final entry in filteredNav)
                  _leftNavItem(
                    context,
                    icon: entry.$2,
                    label: entry.$3,
                    selected: widget.activePage == entry.$1,
                    onTap: () => widget.onSelect(entry.$1),
                  ),
              ],
              if (filteredProjects.isNotEmpty) ...[
                if (filteredNav.isNotEmpty) const SizedBox(height: 12),
                _navSectionTitle(context, 'Projects'),
                for (final proj in filteredProjects)
                  _leftNavItem(
                    context,
                    icon: Icons.folder_outlined,
                    label: proj.name,
                    selected:
                        widget.activePage == _SettingsPageId.project &&
                        widget.selectedProjectId == proj.id,
                    onTap: () =>
                        widget.onSelect(_SettingsPageId.project, proj.id),
                  ),
                if (projects.length > 3 && q.isEmpty)
                  _leftNavItem(
                    context,
                    icon: _showAllProjects
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    label: _showAllProjects ? 'Show Less' : 'Show All',
                    muted: true,
                    selected: false,
                    onTap: () =>
                        setState(() => _showAllProjects = !_showAllProjects),
                  ),
              ],
              if (showNotInProject) ...[
                if (filteredNav.isNotEmpty || filteredProjects.isNotEmpty)
                  const SizedBox(height: 12),
                _navSectionTitle(context, 'Not in Project'),
                _leftNavItem(
                  context,
                  icon: Icons.forum_outlined,
                  label: 'Conversations',
                  selected: widget.activePage == _SettingsPageId.conversations,
                  onTap: () => widget.onSelect(_SettingsPageId.conversations),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Bottom Account card (opens Accounts & Pro switcher page inside Settings)
        _buildAccountLink(context),
      ],
    );
  }

  Widget _buildAccountLink(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final auth = ctrl.authStatus;
    final activeAcct = ctrl.activeAccount;
    final displayName = auth.userName.isNotEmpty
        ? auth.userName
        : (auth.userEmail.isNotEmpty
              ? auth.userEmail
              : activeAcct.displayTitle);
    final displayEmail = auth.userEmail.isNotEmpty
        ? auth.userEmail
        : activeAcct.email;
    final badge = auth.planBadge.isNotEmpty
        ? auth.planBadge
        : activeAcct.planBadge;

    return Material(
      color: widget.activePage == _SettingsPageId.account
          ? scheme.secondaryContainer
          : scheme.surfaceContainerHighest,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.largeIncreased),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => widget.onSelect(_SettingsPageId.account),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: scheme.primaryContainer,
                child: Text(
                  displayName.isNotEmpty
                      ? displayName.characters.first.toUpperCase()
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
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                        if (badge.isNotEmpty) ...[
                          const SizedBox(width: 5),
                          Container(
                            constraints: const BoxConstraints(maxWidth: 72),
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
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
    );
  }

  Widget _navSectionTitle(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 12, 8),
      child: Text(
        title,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _leftNavItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required bool selected,
    bool muted = false,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ExpressiveMotion.durationFast,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(icon, size: 20, color: foreground),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected || muted ? foreground : scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GeneralSettings extends StatelessWidget {
  const _GeneralSettings(this.ctrl);

  final AgyController ctrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ctrl.settingsChanges, ctrl.serverChanges]),
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    return _pageShell(
      context,
      title: 'General',
      subtitle:
          'Configure agent execution, queued message delivery, and permissions.',
      children: [
        ..._buildInterfaceLayout(context),
        const _SettingsHeading(
          'Permissions',
          subtitle:
              'Synced with language_server and ~/.gemini/config/config.json.',
        ),
        ExpressiveGroup(
          children: [
            ..._buildPermissionPolicies(context),
            ..._buildCommandPermissions(context),
          ],
        ),
        ..._buildInputBox(context),
      ],
    );
  }

  List<Widget> _buildInterfaceLayout(BuildContext context) {
    final settings = ctrl.settings;
    return [
      const _SettingsHeading('Interface Layout'),
      Row(
        children: [
          Expanded(
            child: _layoutOptionCard(
              context,
              icon: Icons.work_outline_rounded,
              title: 'Knowledge Work',
              description:
                  'Simplified interface for research, writing, and everyday tasks.',
              selected: settings.interfaceLayout == 'knowledge',
              onTap: () => ctrl.updateClientSettings(
                settings.copyWith(interfaceLayout: 'knowledge'),
              ),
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
              selected: settings.interfaceLayout != 'knowledge',
              onTap: () => ctrl.updateClientSettings(
                settings.copyWith(interfaceLayout: 'engineering'),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildPermissionPolicies(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gus = ctrl.geminiUserSettings;
    return [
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
      _switchTile(
        context,
        title: 'Terminal sandbox',
        subtitle: 'Isolate shell commands executed by the agent (config.json).',
        value: gus.enableTerminalSandbox,
        onChanged: (v) => ctrl.updateGeminiUserSettings(
          gus.copyWith(enableTerminalSandbox: v),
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
                    'Non-workspace file access',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    'Policy for reading/writing files outside the active project.',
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
                ('AGENT_SETTING_POLICY_ALLOW', 'Allow'),
                ('AGENT_SETTING_POLICY_ASK', 'Ask'),
                ('AGENT_SETTING_POLICY_DENY', 'Deny'),
              ],
              selected: gus.nonWorkspaceFileAccessPolicy,
              onSelected: (v) => ctrl.updateGeminiUserSettings(
                gus.copyWith(nonWorkspaceFileAccessPolicy: v),
              ),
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
                    'Internet access policy',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    'Controls whether the agent can make outbound network requests.',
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
                ('AGENT_SETTING_POLICY_ALLOW', 'Allow'),
                ('AGENT_SETTING_POLICY_ASK', 'Ask'),
                ('AGENT_SETTING_POLICY_DENY', 'Deny'),
              ],
              selected: gus.internetAccessPolicy,
              onSelected: (v) => ctrl.updateGeminiUserSettings(
                gus.copyWith(internetAccessPolicy: v),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildCommandPermissions(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gus = ctrl.geminiUserSettings;
    return [
      _buildCommandListTile(
        context,
        title: 'Command allowlist',
        subtitle: 'Commands always permitted without confirmation.',
        items: gus.commandAllowlist,
        hintText: 'e.g. git status, cargo test',
        onChanged: (next) => ctrl.updateGeminiUserSettings(
          gus.copyWith(commandAllowlist: next),
        ),
      ),
      _buildCommandListTile(
        context,
        title: 'Command denylist',
        subtitle: 'Commands always blocked from execution.',
        items: gus.commandDenylist,
        hintText: 'e.g. rm -rf, format',
        onChanged: (next) => ctrl.updateGeminiUserSettings(
          gus.copyWith(commandDenylist: next),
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
                    'Command auto-execution',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    'How aggressively the agent runs terminal commands.',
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
                ('CASCADE_COMMANDS_AUTO_EXECUTION_OFF', 'Off'),
                ('CASCADE_COMMANDS_AUTO_EXECUTION_AUTO', 'Auto'),
                ('CASCADE_COMMANDS_AUTO_EXECUTION_EAGER', 'Eager'),
              ],
              selected: gus.autoExecutionPolicy,
              onSelected: (v) => ctrl.updateGeminiUserSettings(
                gus.copyWith(autoExecutionPolicy: v),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildInputBox(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ctrl.settings;
    return [
      const _SettingsHeading('Input Box'),
      ExpressiveGroup(
        children: [
          ExpressiveGroupTile(
            color: scheme.surfaceContainerLow,
            child: _settingsActionRow(
              label: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Queued messages',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Configure when follow-up messages are delivered to the running agent.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              action: _inlinePillToggle(
                context,
                options: const [
                  ('queue', 'Queue'),
                  ('immediate', 'Send Immediately'),
                ],
                selected: settings.queuedMessageDelivery,
                onSelected: (v) => ctrl.updateClientSettings(
                  settings.copyWith(queuedMessageDelivery: v),
                ),
              ),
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
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        'Choose which key sends a message in the chat composer.',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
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
                  selected: settings.sendKeyMode,
                  onSelected: (v) => ctrl.updateClientSettings(
                    settings.copyWith(sendKeyMode: v),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ];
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
          : scheme.surfaceContainerHighest,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.largeIncreased),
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

  Widget _buildCommandListTile(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<String> items,
    required String hintText,
    required ValueChanged<List<String>> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    Future<void> promptAdd() async {
      final ctrl = TextEditingController();
      final added = await showManagedDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Add to $title'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(hintText: hintText),
            onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
              child: const Text('Add'),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (context.mounted && added != null && added.isNotEmpty && !items.contains(added)) {
        onChanged([...items, added]);
      }
    }

    return ExpressiveGroupTile(
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      subtitle,
                      style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: promptAdd,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add'),
              ),
            ],
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final item in items)
                  InputChip(
                    label: Text(
                      item,
                      style: textTheme.labelSmall?.copyWith(fontFamily: 'Consolas'),
                    ),
                    onDeleted: () =>
                        onChanged(items.where((x) => x != item).toList()),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// Keep edits and expanded sections when moving between settings pages.
class _ApplicationDraft {
  final deviceName = TextEditingController();
  bool deviceNameInitialized = false;
  bool showAdvancedLogs = false;
  String? selectedBackendVersion;
  bool showBackendChangelog = true;
}

class _ApplicationSettings extends StatefulWidget {
  const _ApplicationSettings(this.controller, this.draft);

  final AgyController controller;
  final _ApplicationDraft draft;

  @override
  State<_ApplicationSettings> createState() => _ApplicationSettingsState();
}

class _ApplicationSettingsState extends State<_ApplicationSettings> {
  AgyController get ctrl => widget.controller;
  _ApplicationDraft get draft => widget.draft;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.settingsChanges,
      ctrl.serverChanges,
      ctrl.sidebarChanges,
    ]),
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return _pageShell(
      context,
      title: 'Application',
      subtitle: 'Manage Antigravity app settings.',
      children: [
        ..._buildGeneral(context),
        ..._buildRemoteControl(context),
        ..._buildNotifications(context),
        if (Platform.isWindows) ..._buildWsl(context),
        const _SettingsHeading(
          'Connect over SSH',
          subtitle: 'Hosts discovered in ~/.ssh/config or connect directly by user@host.',
        ),
        _buildSshHostsGroup(context, ctrl, scheme),
        const _SettingsHeading('Language Server'),
        ExpressiveGroup(
          children: [
            _buildServerStatus(context),
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: _BackendUpdateSettings(ctrl, draft),
            ),
            ..._buildServerPaths(context),
          ],
        ),
        ..._buildVersionAndLogs(context),
      ],
    );
  }

  List<Widget> _buildGeneral(BuildContext context) {
    final settings = ctrl.settings;
    return [
      const _SettingsHeading('General'),
      ExpressiveGroup(
        children: [
          _switchTile(
            context,
            title: 'Prevent sleep',
            subtitle:
                'Uses OS sleep lock (SetThreadExecutionState) while AgyClient is running.',
            value: settings.preventSleep,
            onChanged: (v) => ctrl.updateClientSettings(
              settings.copyWith(preventSleep: v),
            ),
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
    ];
  }

  List<Widget> _buildRemoteControl(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gus = ctrl.geminiUserSettings;
    final rcInfo = ctrl.remoteControlInfo;
    final currentHost = gus.remoteControlHostname.isNotEmpty
        ? gus.remoteControlHostname
        : Platform.localHostname;
    if (!draft.deviceNameInitialized) {
      draft.deviceName.text = currentHost;
      draft.deviceNameInitialized = true;
    }

    return [
      const _SettingsHeading('Remote Control'),
      ExpressiveGroup(
        children: [
          _switchTile(
            context,
            title: 'Enable Remote Control',
            subtitle:
                'Work with local agents from another device (persisted in config.json).',
            value: gus.remoteControlEnabled,
            onChanged: (v) => ctrl.updateGeminiUserSettings(
              gus.copyWith(remoteControlEnabled: v),
            ),
          ),
          ExpressiveGroupTile(
            color: scheme.surfaceContainerLow,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Device name',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: draft.deviceName,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontFamily: 'Consolas',
                            ),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: scheme.surfaceContainer,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        final trimmed = draft.deviceName.text.trim();
                        if (trimmed.isNotEmpty) {
                          ctrl.updateGeminiUserSettings(
                            gus.copyWith(remoteControlHostname: trimmed),
                          );
                        }
                      },
                      child: const Text('Save'),
                    ),
                  ],
                ),
                if (rcInfo.companionLink.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          rcInfo.companionLink,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                fontFamily: 'Consolas',
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: rcInfo.companionLink),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Remote Control link copied'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                        child: const Text('Copy link'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildNotifications(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      const _SettingsHeading('Notifications'),
      ExpressiveGroup(
        children: [
          ExpressiveGroupTile(
            color: scheme.surfaceContainerLow,
            child: _settingsActionRow(
              label: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Notification settings',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Open your operating system\'s notification preferences.',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              action: FilledButton.tonal(
                onPressed: ctrl.openSystemNotificationSettings,
                child: const Text(
                  'Open System Preferences',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildWsl(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      const _SettingsHeading(
        'Windows Subsystem for Linux',
        subtitle: 'Detected local WSL distributions on this machine.',
      ),
      ExpressiveGroup(
        children: [
          if (ctrl.wslDistros.isEmpty)
            ExpressiveGroupTile(
              color: scheme.surfaceContainerLow,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'No WSL distributions detected.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                  TextButton(
                    onPressed: ctrl.refreshWslDistros,
                    child: const Text('Refresh'),
                  ),
                ],
              ),
            )
          else
            for (final distro in ctrl.wslDistros)
              ExpressiveGroupTile(
                color: scheme.surfaceContainerLow,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        distro,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => ctrl.openWslFiles(distro),
                      child: const Text('Files'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonal(
                      onPressed: () => ctrl.openWslTerminal(distro),
                      child: const Text('Open Terminal'),
                    ),
                  ],
                ),
              ),
        ],
      ),
    ];
  }

  Widget _buildServerStatus(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = ctrl.serverStatus;
    return ExpressiveGroupTile(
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
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  status.isRunning
                      ? 'PID ${status.pid ?? "-"} • ${ctrl.models.length} models • ${ctrl.conversations.length} chats'
                      : 'Official standalone Antigravity backend',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (status.isRunning) ...[
            TextButton(onPressed: ctrl.stopServer, child: const Text('Stop')),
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
    );
  }

  List<Widget> _buildServerPaths(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ctrl.settings;
    return [
      ExpressiveGroupTile(
        color: scheme.surfaceContainerLow,
        onTap: _pickBackendsDir,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Backends folder',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    ctrl.effectiveBackendsFolderPath,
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
            if ((settings.managedBackendsDir ?? '').trim().isNotEmpty) ...[
              TextButton(
                onPressed: () => ctrl.updateClientSettings(
                  settings.copyWith(clearManagedBackendsDir: true),
                ),
                child: const Text('Reset'),
              ),
              const SizedBox(width: 4),
            ],
            IconButton(
              tooltip: 'Select folder',
              onPressed: _pickBackendsDir,
              icon: Icon(
                Icons.folder_open_rounded,
                size: 20,
                color: scheme.primary,
              ),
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
            if ((settings.languageServerPath ?? '').trim().isNotEmpty) ...[
              TextButton(
                onPressed: () => ctrl.updateClientSettings(
                  settings.copyWith(clearLanguageServerPath: true),
                ),
                child: const Text('Reset'),
              ),
              const SizedBox(width: 4),
            ],
            IconButton(
              tooltip: 'Select binary',
              onPressed: _pickLsBinary,
              icon: Icon(
                Icons.folder_open_rounded,
                size: 20,
                color: scheme.primary,
              ),
            ),
          ],
        ),
      ),
      _switchTile(
        context,
        title: 'Region fix (experimental)',
        subtitle: _alphaGateSubtitle(ctrl, settings),
        value: ctrl.alphaGateState != 'read_only' && ctrl.effectiveAlphaOverride,
        onChanged: ctrl.alphaGateState == 'read_only' ? null : ctrl.setAlphaChannelOverride,
      ),
    ];
  }

  String _alphaGateSubtitle(AgyController ctrl, ClientSettings settings) {
    final actionVerb = ctrl.serverStatus.isRunning ? 'restart' : 'start';
    return switch (ctrl.alphaGateState) {
      'read_only' =>
        'Unavailable in this build. Repultion leaves the server executable unchanged.',
      'patched' when !ctrl.alphaGateCanRestore =>
        'Active on disk (1) — patched externally without backup; switch to a clean version to revert to 0.',
      'patched' when settings.alphaChannelOverride =>
        'Active on disk (1) — turn off and $actionVerb server to restore original (0).',
      'patched' =>
        'Patched on disk (1) — $actionVerb server to restore original (0).',
      'unpatched' when settings.alphaChannelOverride =>
        'Inactive on disk (0) — $actionVerb server to apply region fix (1).',
      'unpatched' =>
        'Inactive on disk (0) — applies region fix (1) to language_server.exe before launch.',
      _ =>
        'Region fix pattern not found on current language_server.exe.',
    };
  }

  List<Widget> _buildVersionAndLogs(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      const _SettingsHeading('Version'),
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
              setState(() => draft.showAdvancedLogs = !draft.showAdvancedLogs),
          icon: Icon(
            draft.showAdvancedLogs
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
        child: draft.showAdvancedLogs
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _logsCard(context, ctrl),
              )
            : const SizedBox.shrink(),
      ),
    ];
  }

  Future<void> _pickLsBinary() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Select language_server binary',
    );
    final path = files.isNotEmpty ? files.first.path : null;
    if (path != null && path.isNotEmpty) {
      ctrl.updateClientSettings(
        ctrl.settings.copyWith(languageServerPath: path),
      );
    }
  }

  Future<void> _pickBackendsDir() async {
    // ignore: deprecated_member_use
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: 'Select folder for downloaded language_server versions',
    );
    if (dir != null && dir.trim().isNotEmpty) {
      ctrl.updateClientSettings(
        ctrl.settings.copyWith(managedBackendsDir: dir.trim()),
      );
    }
  }

  List<String> _discoverSshHosts() {
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    if (home.isEmpty) return const [];
    final cfg = File('$home${Platform.pathSeparator}.ssh${Platform.pathSeparator}config');
    if (!cfg.existsSync()) return const [];
    try {
      return parseSshConfigHosts(cfg.readAsStringSync());
    } catch (_) {
      return const [];
    }
  }

  Future<void> _launchSshSession(BuildContext context, String host) async {
    final trimmed = host.trim();
    if (trimmed.isEmpty) return;
    final cmd = buildSshLaunchCommand(trimmed);
    if (cmd == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid SSH host or destination.')),
        );
      }
      return;
    }
    try {
      await Process.start(cmd.executable, cmd.arguments);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('SSH launch failed: $e')),
        );
      }
    }
  }

  Widget _buildSshHostsGroup(
    BuildContext context,
    AgyController ctrl,
    ColorScheme scheme,
  ) {
    final hosts = _discoverSshHosts();
    return ExpressiveGroup(
      children: [
        ExpressiveGroupTile(
          color: scheme.surfaceContainerLow,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  hosts.isEmpty
                      ? 'No hosts in ~/.ssh/config'
                      : '${hosts.length} SSH host${hosts.length == 1 ? '' : 's'} configured',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () async {
                  final hostCtrl = TextEditingController();
                  final target = await showManagedDialog<String>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Connect over SSH'),
                      content: TextField(
                        controller: hostCtrl,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Host or user@hostname',
                          hintText: 'dev@192.168.1.10',
                        ),
                        onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.of(ctx).pop(hostCtrl.text.trim()),
                          child: const Text('Connect'),
                        ),
                      ],
                    ),
                  );
                  hostCtrl.dispose();
                  if (target != null && target.isNotEmpty && context.mounted) {
                    await _launchSshSession(context, target);
                  }
                },
                icon: const Icon(Icons.terminal_rounded, size: 15),
                label: const Text('Connect host…'),
              ),
            ],
          ),
        ),
        for (final host in hosts.take(8))
          ExpressiveGroupTile(
            color: scheme.surfaceContainerLow,
            child: Row(
              children: [
                Icon(Icons.dns_outlined, size: 16, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    host,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontFamily: 'Consolas',
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                FilledButton.tonal(
                  onPressed: () => _launchSshSession(context, host),
                  child: const Text('SSH'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BackendUpdateSettings extends StatefulWidget {
  const _BackendUpdateSettings(this.controller, this.draft);

  final AgyController controller;
  final _ApplicationDraft draft;

  @override
  State<_BackendUpdateSettings> createState() => _BackendUpdateSettingsState();
}

class _BackendUpdateSettingsState extends State<_BackendUpdateSettings> {
  AgyController get ctrl => widget.controller;
  _ApplicationDraft get draft => widget.draft;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ctrl.serverChanges,
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final upd = ctrl.backendUpdateStatus;
    final textTheme = Theme.of(context).textTheme;

    final String title;
    if (upd.updateAvailable) {
      title = upd.currentVersion.isNotEmpty
          ? 'Backend update available: v${upd.currentVersion} → v${upd.latestVersion}'
          : 'Backend update available: v${upd.latestVersion}';
    } else if (upd.hasError) {
      title = 'Update check failed';
    } else if (upd.isUpToDate) {
      title = 'Backend up to date (v${upd.currentVersion})';
    } else if (upd.checked && upd.latestVersion.isNotEmpty) {
      title = 'Latest Antigravity release: v${upd.latestVersion}';
    } else if (upd.currentVersion.isNotEmpty) {
      title = 'language_server v${upd.currentVersion}';
    } else {
      title = 'Backend updates & versions';
    }

    final String subtitle;
    if (upd.message.isNotEmpty) {
      subtitle = upd.message;
    } else if (upd.updateAvailable) {
      subtitle = upd.releaseDate.isNotEmpty
          ? 'Released ${upd.releaseDate}. Standalone language_server extraction (no Electron app).'
          : 'Standalone language_server extraction (no Electron app).';
    } else {
      subtitle = 'Select any version to extract only language_server, or switch installed binaries.';
    }

    // Build deduplicated selectable version list (installed + top 25 releases).
    final versionSet = <String>{};
    final versions = <String>[];
    for (final b in upd.installedBackends) {
      if (b.version.isNotEmpty && versionSet.add(b.version)) {
        versions.add(b.version);
      }
    }
    var addedReleases = 0;
    for (final r in upd.releases) {
      if (r.version.isEmpty) continue;
      if (versionSet.add(r.version)) {
        versions.add(r.version);
        addedReleases++;
        if (addedReleases >= 25) break;
      }
    }
    versions.sort((a, b) => compareSemver(b, a));

    String? selected = draft.selectedBackendVersion;
    if (selected == null || !versions.contains(selected)) {
      if (upd.updateAvailable && versions.contains(upd.latestVersion)) {
        selected = upd.latestVersion;
      } else if (upd.currentVersion.isNotEmpty && versions.contains(upd.currentVersion)) {
        selected = upd.currentVersion;
      } else if (versions.isNotEmpty) {
        selected = versions.first;
      } else {
        selected = null;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: textTheme.bodySmall?.copyWith(
                      color: upd.hasError ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: ctrl.checkingBackendUpdates
                  ? null
                  : () => ctrl.checkBackendUpdates(),
              child: Text(
                ctrl.checkingBackendUpdates ? 'Checking…' : 'Check updates',
              ),
            ),
          ],
        ),
        if (versions.isNotEmpty && selected != null) ...[
          const SizedBox(height: 12),
          _buildVersionActions(context, versions, selected),
        ],
        if (ctrl.applyingBackendUpdate && ctrl.backendInstallStage.isNotEmpty) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: ctrl.backendInstallProgress,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 4),
          Text(
            ctrl.backendInstallStage,
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        if (selected != null) ..._buildChangelog(context, selected),
      ],
    );
  }

  Widget _buildVersionActions(
    BuildContext context,
    List<String> versions,
    String selected,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final upd = ctrl.backendUpdateStatus;
    final textTheme = Theme.of(context).textTheme;
    final selectedRelease = upd.releaseByVersion(selected);
    final selectedInstalled = upd.installedByVersion(selected);
    final isSelectedActive =
        upd.currentVersion.isNotEmpty &&
        compareSemver(selected, upd.currentVersion) == 0;
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selected,
                isExpanded: true,
                menuMaxHeight: 300,
                borderRadius: BorderRadius.circular(14),
                dropdownColor: scheme.surfaceContainerHigh,
                style: textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
                items: versions.map((ver) {
                  final rel = upd.releaseByVersion(ver);
                  final inst = upd.installedByVersion(ver);
                  final tags = <String>[];
                  if (upd.currentVersion.isNotEmpty &&
                      compareSemver(ver, upd.currentVersion) == 0) {
                    tags.add('Active');
                  }
                  if (upd.latestVersion.isNotEmpty &&
                      compareSemver(ver, upd.latestVersion) == 0) {
                    tags.add('Latest');
                  }
                  if (inst != null) {
                    tags.add(
                      inst.source == 'managed' ? 'Standalone' : 'Installed',
                    );
                  }
                  final dateSuffix = (rel != null && rel.date.isNotEmpty)
                      ? ' · ${rel.date}'
                      : '';
                  final tagSuffix = tags.isNotEmpty
                      ? ' (${tags.join(', ')})'
                      : '';
                  return DropdownMenuItem<String>(
                    value: ver,
                    child: Text(
                      'v$ver$tagSuffix$dateSuffix',
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: ctrl.applyingBackendUpdate
                    ? null
                    : (val) {
                        if (val != null) {
                          setState(() => draft.selectedBackendVersion = val);
                        }
                      },
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (isSelectedActive)
          FilledButton.tonal(onPressed: null, child: const Text('Active'))
        else if (selectedInstalled != null)
          FilledButton.tonal(
            onPressed: ctrl.applyingBackendUpdate
                ? null
                : () => ctrl.switchBackendBinary(selectedInstalled.binaryPath),
            child: Text('Switch to v$selected'),
          )
        else if (selectedRelease != null && selectedRelease.canDirectInstall)
          FilledButton(
            onPressed: ctrl.applyingBackendUpdate
                ? null
                : () => ctrl.installAndSwitchBackendVersion(selectedRelease),
            child: Text(
              ctrl.applyingBackendUpdate &&
                      ctrl.installingBackendVersion == selected
                  ? 'Installing…'
                  : 'Install v$selected',
            ),
          )
        else
          FilledButton.tonal(
            onPressed: ctrl.checkingBackendUpdates
                ? null
                : () => ctrl.checkBackendUpdates(),
            child: const Text('Load packages'),
          ),
      ],
    );
  }

  List<Widget> _buildChangelog(BuildContext context, String selected) {
    final scheme = Theme.of(context).colorScheme;
    final upd = ctrl.backendUpdateStatus;
    final textTheme = Theme.of(context).textTheme;
    final changelogItems = upd.releases.isEmpty
        ? const <HubReleaseInfo>[]
        : changelogBetweenVersions(upd.releases, upd.currentVersion, selected);
    if (changelogItems.isEmpty) return const [];
    final isDowngrade =
        upd.currentVersion.isNotEmpty &&
        compareSemver(selected, upd.currentVersion) < 0;
    return [
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(
                () => draft.showBackendChangelog = !draft.showBackendChangelog,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      draft.showBackendChangelog
                          ? Icons.expand_more_rounded
                          : Icons.chevron_right_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        upd.currentVersion.isNotEmpty &&
                                compareSemver(upd.currentVersion, selected) != 0
                            ? (isDowngrade
                                  ? 'Changes between v$selected and v${upd.currentVersion} (${changelogItems.length} ${changelogItems.length == 1 ? 'release' : 'releases'})'
                                  : 'Changelog: v${upd.currentVersion} → v$selected (${changelogItems.length} ${changelogItems.length == 1 ? 'release' : 'releases'})')
                            : 'Changelog: v$selected',
                        style: textTheme.labelLarge?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (upd.changelogUrl.isNotEmpty)
            TextButton(
              onPressed: ctrl.openBackendChangelog,
              child: const Text('Open on web'),
            ),
        ],
      ),
      if (draft.showBackendChangelog) ...[
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxHeight: 320),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < changelogItems.length; i++) ...[
                  _buildReleaseChangelogCard(
                    context,
                    changelogItems[i],
                    scheme,
                  ),
                  if (i + 1 < changelogItems.length)
                    Divider(
                      height: 20,
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    ];
  }

  Widget _buildReleaseChangelogCard(
    BuildContext context,
    HubReleaseInfo rel,
    ColorScheme scheme,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final changesLabel = rel.changesSummaryLabel;

    Widget bulletGroup(String heading, List<String> items) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              heading,
              style: textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 3),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 3, left: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '• ',
                      style: textTheme.bodySmall?.copyWith(color: scheme.primary),
                    ),
                    Expanded(
                      child: SelectableText(
                        item,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'v${rel.version}',
              style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (rel.date.isNotEmpty)
              Text(
                rel.date,
                style: textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            if (changesLabel.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  changesLabel,
                  style: textTheme.labelSmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        if (rel.description.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            rel.description,
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        if (rel.improvements.isNotEmpty)
          bulletGroup('Improvements', rel.improvements),
        if (rel.fixes.isNotEmpty)
          bulletGroup('Fixes', rel.fixes),
        if (rel.patches.isNotEmpty)
          bulletGroup('Patches', rel.patches),
      ],
    );
  }
}

class _AppearanceSettings extends StatelessWidget {
  const _AppearanceSettings(this.ctrl);

  final AgyController ctrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ctrl.settingsChanges,
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    return _pageShell(
      context,
      title: 'Appearance',
      subtitle: 'Customize theme mode, dynamic color, and chat presentation.',
      children: [
        ..._buildTheme(context),
        ..._buildChatDisplay(context),
      ],
    );
  }

  List<Widget> _buildTheme(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ctrl.settings;
    return [
      const _SettingsHeading('Theme'),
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
    ];
  }

  List<Widget> _buildChatDisplay(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final settings = ctrl.settings;
    return [
      const _SettingsHeading('Chat Display'),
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
          _switchTile(
            context,
            title: 'Show context window indicator',
            subtitle: 'Display remaining context window usage in the chat header.',
            value: settings.showContextWindow,
            onChanged: (v) => ctrl.updateClientSettings(
              settings.copyWith(showContextWindow: v),
            ),
          ),
          ExpressiveGroupTile(
            color: scheme.surfaceContainerLow,
            child: _settingsActionRow(
              gap: 8,
              label: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Conversation width',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    'Maximum reading column width for chat messages.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
              action: _inlinePillToggle(
                context,
                selected: settings.conversationWidth,
                options: const [
                  ('compact', 'Compact'),
                  ('standard', 'Standard'),
                  ('wide', 'Wide'),
                  ('full', 'Full'),
                ],
                onSelected: (v) => ctrl.updateClientSettings(
                  settings.copyWith(conversationWidth: v),
                ),
              ),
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
    ];
  }
}

class _ConversationSettings extends StatefulWidget {
  const _ConversationSettings(this.controller, this.expandedBreakdowns);

  final AgyController controller;
  final Set<String> expandedBreakdowns;

  @override
  State<_ConversationSettings> createState() => _ConversationSettingsState();
}

class _ConversationSettingsState extends State<_ConversationSettings> {
  AgyController get ctrl => widget.controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller.extensionsChanges,
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final skills = ctrl.skills;
    final rules = ctrl.rules;
    final workflows = ctrl.workflows;
    final mcps = ctrl.mcpServers;
    final tokenBase = ctrl.customizationTokenBase;

    int fallbackTokens(Iterable<CustomizationItem> items) {
      var chars = 0;
      for (final i in items) {
        chars += i.name.length + i.description.length + i.content.length;
      }
      return (chars / 4).round();
    }

    final hasExact = tokenBase.hasData;
    final rulesBudget = tokenBase.rulesBudget;
    final otherBudget = tokenBase.customizationBudget;
    final rulesTokens = hasExact ? tokenBase.rulesTokens : fallbackTokens(rules);
    final skillsTokens = hasExact ? tokenBase.skillsTokens : fallbackTokens(skills);
    final mcpTokens = hasExact
        ? tokenBase.mcpTokens
        : mcps.fold<int>(0, (sum, m) => sum + (m.tools.isEmpty ? 120 : m.tools.length * 140));
    final otherTokens = hasExact
        ? tokenBase.otherCustomizationsTokens
        : (skillsTokens + mcpTokens);
    final extraOtherTokens =
        (otherTokens - skillsTokens - mcpTokens).clamp(0, otherTokens);

    final rulesChildren = tokenBase.childrenForKind('rules');
    final skillsChildren = tokenBase.childrenForKind('skills');
    final mcpChildren = tokenBase.childrenForKind('mcp');

    const rulesColor = Color(0xFF4BA3F7);
    const skillsColor = Color(0xFF34A853);
    const mcpColor = Color(0xFFB366E8);

    return _pageShell(
      context,
      title: 'Conversations',
      subtitle: 'Settings for conversations outside of projects.',
      children: [
        const _SettingsHeading('Customizations'),
        ExpressiveCard(
          color: scheme.surfaceContainerLow,
          corner: ExpressiveShape.large,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'The breakdown below shows token usage from customizations like rules, skills, and MCP. '
                'If a budget is exceeded, large rules are demoted to path pointers and large customizations are excluded automatically.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.45,
                    ),
              ),
              const SizedBox(height: 16),
              _budgetBarRow(
                context,
                label: 'Rules',
                tokens: rulesTokens,
                budget: rulesBudget,
                segments: [(rulesTokens, rulesColor)],
                exact: hasExact,
              ),
              const SizedBox(height: 14),
              _budgetBarRow(
                context,
                label: 'Other Customizations',
                tokens: otherTokens,
                budget: otherBudget,
                segments: [
                  (skillsTokens, skillsColor),
                  (mcpTokens, mcpColor),
                  if (extraOtherTokens > 0) (extraOtherTokens, scheme.secondary),
                ],
                exact: hasExact,
              ),
              const SizedBox(height: 14),
              _breakdownLegendRow(
                context,
                keyId: 'rules',
                color: rulesColor,
                label: 'Rules',
                tokens: rulesTokens,
                budget: rulesBudget,
                children: rulesChildren,
              ),
              const SizedBox(height: 8),
              _breakdownLegendRow(
                context,
                keyId: 'skills',
                color: skillsColor,
                label: 'Skills',
                tokens: skillsTokens,
                budget: otherBudget,
                children: skillsChildren,
              ),
              const SizedBox(height: 8),
              _breakdownLegendRow(
                context,
                keyId: 'mcp',
                color: mcpColor,
                label: 'Mcp Tools',
                tokens: mcpTokens,
                budget: otherBudget,
                children: mcpChildren,
              ),
            ],
          ),
        ),
        if (skills.isNotEmpty) ...[
          _SettingsHeading('Skills (${skills.length})'),
          ExpressiveGroup(
            children: [
              for (final s in skills)
                _customizationRow(context, s),
            ],
          ),
        ],
        if (rules.isNotEmpty) ...[
          _SettingsHeading('Rules (${rules.length})'),
          ExpressiveGroup(
            children: [
              for (final r in rules)
                _customizationRow(context, r),
            ],
          ),
        ],
        if (workflows.isNotEmpty) ...[
          _SettingsHeading('Workflows (${workflows.length})'),
          ExpressiveGroup(
            children: [
              for (final w in workflows)
                _customizationRow(context, w),
            ],
          ),
        ],
      ],
    );
  }

  Widget _budgetBarRow(
    BuildContext context, {
    required String label,
    required int tokens,
    required int budget,
    required List<(int, Color)> segments,
    required bool exact,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final safeBudget = budget > 0 ? budget : 1;
    final frac = (tokens / safeBudget).clamp(0.0, 1.0);
    final prefix = exact ? '' : '~';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _settingsActionRow(
          gap: 0,
          label: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          action: Text(
            '$prefix${formatCommaInt(tokens)} / ${formatCommaInt(budget)} tokens (${(frac * 100).toStringAsFixed(1)}%)',
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final totalW = constraints.maxWidth;
            return ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Container(
                height: 6,
                color: scheme.surfaceContainerHighest,
                child: Row(
                  children: [
                    for (final seg in segments)
                      if (seg.$1 > 0)
                        Container(
                          width: (totalW * (seg.$1 / safeBudget)).clamp(
                            0.0,
                            totalW,
                          ),
                          height: 6,
                          color: seg.$2,
                        ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _breakdownLegendRow(
    BuildContext context, {
    required String keyId,
    required Color color,
    required String label,
    required int tokens,
    required int budget,
    required List<TokenGroupItem> children,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final safeBudget = budget > 0 ? budget : 1;
    final pct = ((tokens / safeBudget) * 100).toStringAsFixed(1);
    final expanded = widget.expandedBreakdowns.contains(keyId);
    final count = children.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$label  (${formatCommaInt(tokens)} tokens) $pct%',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
            if (count > 0)
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() {
                  if (expanded) {
                    widget.expandedBreakdowns.remove(keyId);
                  } else {
                    widget.expandedBreakdowns.add(keyId);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    expanded
                        ? 'Hide breakdown'
                        : 'Show $count ${count == 1 ? 'breakdown' : 'breakdowns'}',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: const Color(0xFF6BB5FF),
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                ),
              ),
          ],
        ),
        if (expanded && children.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            margin: const EdgeInsets.only(left: 15),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              children: [
                for (final item in children)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurface,
                                ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${formatCommaInt(item.numTokens)} tokens',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _customizationRow(BuildContext context, CustomizationItem item) {
    final scheme = Theme.of(context).colorScheme;
    return ExpressiveGroupTile(
      color: scheme.surfaceContainerLow,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    if (item.scope.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.scope,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
                ],
              ],
            ),
          ),
          if (item.path.isNotEmpty)
            IconButton(
              tooltip: 'Copy file path',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: item.path));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Path copied'),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
              icon: Icon(
                Icons.copy_rounded,
                size: 15,
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

}

class _AccountSettings extends StatelessWidget {
  const _AccountSettings(this.ctrl, this._authCodeCtrl);

  final AgyController ctrl;
  final TextEditingController _authCodeCtrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.sidebarChanges,
      ctrl.serverChanges,
    ]),
    builder: (context, _) => _buildContent(context),
  );

  Widget _buildContent(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return _pageShell(
      context,
      title: 'Account & Authentication',
      subtitle: 'Switch locally between saved Google / Pro accounts in 1 click.',
      children: [
        ExpressiveGroup(
          children: [
            _buildAuthStatus(context),
            if (ctrl.loginInProgress && ctrl.loginUrl != null)
              _buildManualLogin(context),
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

  Widget _buildAuthStatus(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final auth = ctrl.authStatus;
    return ExpressiveGroupTile(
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
          if (auth.hasValidAuth) ...[
            IconButton(
              tooltip: 'Refresh plan & quota',
              onPressed: ctrl.serverStatus.isRunning
                  ? () {
                      ctrl.refreshAuthAndProfile();
                      ctrl.refreshModels();
                    }
                  : null,
              icon: const Icon(Icons.refresh_rounded, size: 18),
            ),
            const SizedBox(width: 4),
            FilledButton.tonal(
              onPressed: ctrl.serverStatus.isRunning ? ctrl.logout : null,
              child: const Text('Sign out'),
            ),
          ] else
            FilledButton(
              onPressed: ctrl.serverStatus.isRunning && !ctrl.loginInProgress
                  ? ctrl.startLogin
                  : null,
              child: Text(ctrl.loginInProgress ? 'Signing in…' : 'Sign in'),
            ),
        ],
      ),
    );
  }

  Widget _buildManualLogin(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExpressiveGroupTile(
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
}

Widget _settingsActionRow({
  required Widget label,
  required Widget action,
  double gap = 12,
}) => LayoutBuilder(
  builder: (context, constraints) => Row(
    children: [
      Expanded(child: label),
      SizedBox(width: gap),
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.6),
        child: action,
      ),
    ],
  ),
);

Widget _pageShell(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<Widget> children,
}) {
  final theme = Theme.of(context);
  return ListView(
    // Leave the close button its own gutter, including while scrolling.
    padding: const EdgeInsetsDirectional.fromSTEB(32, 18, 60, 32),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: theme.textTheme.emphasized(theme.textTheme.headlineMedium),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (children.isNotEmpty && children.first is! _SettingsHeading)
                const SizedBox(height: 20),
              ...children,
            ],
          ),
        ),
      ),
    ],
  );
}

class _SettingsHeading extends StatelessWidget {
  const _SettingsHeading(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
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
    child: Wrap(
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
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

Widget _switchTile(
  BuildContext context, {
  required String title,
  required String subtitle,
  required bool value,
  required ValueChanged<bool>? onChanged,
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
Future<void> _exportSupportLogs(BuildContext context, AgyController ctrl) async {
  try {
    final savedTarget = await exportSupportDiagnostics(ctrl);
    if (savedTarget == null) return;
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved diagnostics to $savedTarget'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save diagnostics: $e')),
      );
    }
  }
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

final RegExp _supportLogBearerPattern = RegExp(
  r'\bBearer(?:[ \t]+|%20)(?:[A-Za-z0-9._~+/=-]|%[0-9A-Fa-f]{2})+',
  caseSensitive: false,
);
final RegExp _supportLogGoogleApiKeyPattern = RegExp(
  r'\bAIza[0-9A-Za-z\-_]{20,}',
);
final RegExp _supportLogGoogleOAuthTokenPattern = RegExp(
  r'\bya29\.(?:[A-Za-z0-9._~+/=-]|%[0-9A-Fa-f]{2})+',
);
final RegExp _supportLogGitHubTokenPattern = RegExp(
  r'\b(?:gh[pousr]_[A-Za-z0-9_]{4,}|github_pat_[A-Za-z0-9_]{4,})',
);
final RegExp _supportLogSensitiveFieldPattern = RegExp(
  r'''\b((?:csrf[_-]?token|access[_-]?token|refresh[_-]?token|id[_-]?token|auth[_-]?token|api[_-]?key|client[_-]?secret|authorization|token)(?:\\?["'])?[ \t]*[:=][ \t]*(?:\\?["'])?)(?!(?:(?:Bearer|Basic|Token|ApiKey)(?:[ \t]+|%20))?\[REDACTED)((?:(?:Bearer|Basic|Token|ApiKey)(?:[ \t]+|%20))?)[^\s"',}\]\)>&;#\\]+''',
  caseSensitive: false,
);

@visibleForTesting
String redactSupportLogLine(String input) {
  return input
      .replaceAll(_supportLogBearerPattern, 'Bearer [REDACTED]')
      .replaceAll(_supportLogGoogleApiKeyPattern, '[REDACTED_API_KEY]')
      .replaceAll(_supportLogGoogleOAuthTokenPattern, '[REDACTED]')
      .replaceAll(_supportLogGitHubTokenPattern, '[REDACTED]')
      .replaceAllMapped(
        _supportLogSensitiveFieldPattern,
        (match) => '${match.group(1) ?? ''}${match.group(2) ?? ''}[REDACTED]',
      );
}

@visibleForTesting
String formatSupportDiagnostics(AgyController ctrl, {DateTime? now}) {
  final timestamp = (now ?? DateTime.now()).toUtc().toIso8601String();
  final buf = StringBuffer()
    ..writeln('=== Repultion Support Diagnostics (Redacted) ===')
    ..writeln('Timestamp: $timestamp')
    ..writeln('OS: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
    ..writeln('Server state: ${ctrl.serverStatus.state}')
    ..writeln('Backend version: ${ctrl.backendUpdateStatus.currentVersion}')
    ..writeln('Execution mode: ${ctrl.executionMode}')
    ..writeln('Models loaded: ${ctrl.models.length}')
    ..writeln('Conversations: ${ctrl.conversations.length}')
    ..writeln('MCP servers: ${ctrl.mcpServers.length}')
    ..writeln('')
    ..writeln('=== Language Server Logs (${ctrl.logs.length} lines) ===');
  for (final line in ctrl.logs) {
    buf.writeln(redactSupportLogLine(line));
  }
  return buf.toString();
}

@visibleForTesting
Future<String?> exportSupportDiagnostics(
  AgyController ctrl, {
  Future<Uri?> Function({
    required String dialogTitle,
    required String fileName,
    required Uint8List bytes,
  })? saveFilePicker,
  DateTime? now,
}) async {
  final diagnostics = formatSupportDiagnostics(ctrl, now: now);
  final bytes = Uint8List.fromList(utf8.encode(diagnostics));
  final pickSaveUri = saveFilePicker ??
      ({
        required String dialogTitle,
        required String fileName,
        required Uint8List bytes,
      }) =>
          FilePicker.saveFile(
            dialogTitle: dialogTitle,
            fileName: fileName,
            bytes: bytes,
          );
  final saveUri = await pickSaveUri(
    dialogTitle: 'Save Redacted Support Diagnostics',
    fileName: 'agy_client_diagnostics.txt',
    bytes: bytes,
  );
  if (saveUri == null) return null;
  final outPath = saveUri.isScheme('file')
      ? fileUriToPath(saveUri.toString())
      : (saveUri.scheme.isEmpty && saveUri.path.isNotEmpty
          ? saveUri.toFilePath(windows: Platform.isWindows)
          : '');
  if (outPath.isNotEmpty) {
    // Unconditionally overwrite the user-selected file: FilePicker.saveFile may
    // ignore bytes or leave stale bytes intact when overwriting an existing file.
    await File(outPath).writeAsBytes(bytes, flush: true);
    return outPath;
  }
  return saveUri.toString();
}

final RegExp _kSshControlCharRe = RegExp(r'[\x00-\x1f\x7f]');
final RegExp _kSshHostLineRe = RegExp(
  r'^host(?:[ \t]+|=)(.+)$',
  caseSensitive: false,
);
final RegExp _kSshDestinationRe = RegExp(
  r'^(?:[A-Za-z0-9._-]+@)?(?:[A-Za-z0-9.-]+|\[[0-9A-Fa-f:.]+\])(?::([0-9]{1,5}))?$',
);

@visibleForTesting
bool isValidSshDestination(String raw) {
  if (_kSshControlCharRe.hasMatch(raw)) return false;
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.startsWith('-')) return false;
  final atIdx = trimmed.indexOf('@');
  final hostPart = atIdx >= 0 ? trimmed.substring(atIdx + 1) : trimmed;
  if (hostPart.isEmpty || hostPart.startsWith('-')) return false;
  final match = _kSshDestinationRe.firstMatch(trimmed);
  if (match == null) return false;
  final portStr = match.group(1);
  if (portStr != null) {
    final port = int.tryParse(portStr);
    if (port == null || port < 1 || port > 65535) return false;
  }
  return true;
}

@visibleForTesting
List<String> parseSshConfigHosts(String configContents) {
  final hosts = <String>[];
  for (final raw in LineSplitter.split(configContents)) {
    final hashIdx = raw.indexOf('#');
    final line = (hashIdx >= 0 ? raw.substring(0, hashIdx) : raw).trim();
    if (line.isEmpty) continue;
    final match = _kSshHostLineRe.firstMatch(line);
    if (match == null) continue;
    final rest = match.group(1) ?? '';
    for (final part in rest.trim().split(RegExp(r'\s+'))) {
      if (part.isEmpty ||
          part.startsWith('!') ||
          part.startsWith('-') ||
          part.contains('*') ||
          part.contains('?') ||
          part.contains('%')) {
        continue;
      }
      if (isValidSshDestination(part) && !hosts.contains(part)) {
        hosts.add(part);
      }
    }
  }
  return hosts;
}

@visibleForTesting
String escapeAppleScriptString(String value) {
  return value
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n');
}

@visibleForTesting
({String executable, List<String> arguments})? buildSshLaunchCommand(
  String host, {
  bool? isWindows,
  bool? isMacOS,
}) {
  if (_kSshControlCharRe.hasMatch(host)) return null;
  final trimmed = host.trim();
  if (!isValidSshDestination(trimmed)) return null;
  final port = _kSshDestinationRe.firstMatch(trimmed)!.group(1);
  final destination = (port == null
      ? trimmed
      : trimmed.substring(0, trimmed.length - port.length - 1))
      .replaceAll('[', '').replaceAll(']', '');
  final ssh = ['ssh', if (port != null) ...['-p', port], '--', destination];
  final win = isWindows ?? Platform.isWindows;
  final mac = isMacOS ?? Platform.isMacOS;
  if (win) {
    return (
      executable: 'cmd.exe',
      arguments: ['/c', 'start', '', 'cmd.exe', '/k', ...ssh],
    );
  }
  if (mac) {
    final script =
        'tell application "Terminal" to do script "${escapeAppleScriptString(ssh.join(' '))}"';
    return (executable: 'osascript', arguments: ['-e', script]);
  }
  return (
    executable: 'x-terminal-emulator',
    arguments: ['-e', ...ssh],
  );
}
