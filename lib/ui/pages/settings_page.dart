import 'package:file_picker/file_picker.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../theme.dart';
import '../widgets/permission_picker_popover.dart';

/// Borderless Material 3 Expressive (`kequi`) settings screen built with
/// `ExpressiveSectionHeader`, `ExpressiveGroup`, `ExpressiveGroupTile`, and `ExpressiveCard`.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    required this.onBackToChat,
  });

  final AgyController controller;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  final VoidCallback onBackToChat;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TextEditingController _authCodeCtrl = TextEditingController();

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final status = ctrl.serverStatus;
    final settings = ctrl.settings;
    final auth = ctrl.authStatus;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              if (widget.sidebarCollapsed) ...[
                IconButton(
                  tooltip: 'Expand sidebar (Ctrl+B)',
                  onPressed: widget.onToggleSidebar,
                  icon: const Icon(Icons.view_sidebar_outlined, size: 19),
                ),
                const SizedBox(width: 4),
              ],
              FilledButton.tonalIcon(
                onPressed: widget.onBackToChat,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Chat'),
              ),
              const SizedBox(width: 12),
              Text(
                'Settings & Diagnostics',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 28),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [

                const ExpressiveSectionHeader(
                  'Account & Authentication',
                  icon: Icons.account_circle_outlined,
                ),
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
                          if (auth.hasValidAuth) ...[
                            FilledButton.tonal(
                              onPressed: ctrl.serverStatus.isRunning && !ctrl.loginInProgress
                                  ? () => ctrl.startLogin()
                                  : null,
                              child: Text(ctrl.loginInProgress ? 'Signing in…' : 'Switch'),
                            ),
                            const SizedBox(width: 6),
                            TextButton(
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
                            const SizedBox(height: 6),
                            SelectableText(
                              ctrl.loginUrl!,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    fontFamily: 'Consolas',
                                    color: scheme.primary,
                                  ),
                            ),
                            const SizedBox(height: 10),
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

                const ExpressiveSectionHeader(
                  'Local Permissions',
                  icon: Icons.shield_outlined,
                ),
                ExpressiveGroup(
                  children: [
                    _permissionSettingTile(
                      context,
                      ctrl: ctrl,
                      preset: kPresetRequestReview,
                      icon: Icons.lock_outline_rounded,
                      title: 'Request Review',
                      description:
                          'Run commands in sandbox; ask before sensitive operations.',
                    ),
                    _permissionSettingTile(
                      context,
                      ctrl: ctrl,
                      preset: kPresetAuto,
                      icon: Icons.shield_outlined,
                      title: 'Auto',
                      description: 'Automatically decide if commands run.',
                    ),
                    _permissionSettingTile(
                      context,
                      ctrl: ctrl,
                      preset: kPresetTurbo,
                      icon: Icons.gpp_maybe_outlined,
                      title: 'Turbo',
                      description: 'Run all commands without restrictions.',
                    ),
                  ],
                ),

                const ExpressiveSectionHeader(
                  'Language Server',
                  icon: Icons.dns_outlined,
                ),
                ExpressiveGroup(
                  children: [
                    ExpressiveGroupTile(
                      color: scheme.surfaceContainerLow,
                      child: Row(
                        children: [
                          ExpressiveIconBadge(
                            icon: status.isRunning
                                ? Icons.check_circle_outline_rounded
                                : Icons.power_settings_new_rounded,
                            accent: status.isRunning
                                ? ExpressiveAccent.tertiary
                                : ExpressiveAccent.secondary,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  status.isRunning
                                      ? 'Running on 127.0.0.1:${status.port}'
                                      : 'Status: ${status.state}',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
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
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                const SizedBox(height: 2),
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
                            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                  color: scheme.primary,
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
                            child: Text(
                              'Auto-start language_server on launch',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          Switch(
                            value: settings.autoStartServer,
                            onChanged: (v) => ctrl.updateClientSettings(
                              settings.copyWith(autoStartServer: v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const ExpressiveSectionHeader(
                  'Appearance',
                  icon: Icons.palette_outlined,
                ),
                ExpressiveGroup(
                  children: [
                    ExpressiveGroupTile(
                      color: scheme.surfaceContainerLow,
                      child: SizedBox(
                        width: double.infinity,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Theme mode',
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                            const SizedBox(height: 10),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(value: 'system', label: Text('System')),
                                ButtonSegment(value: 'light', label: Text('Light')),
                                ButtonSegment(value: 'dark', label: Text('Dark')),
                              ],
                              selected: {settings.themeMode},
                              onSelectionChanged: (s) => ctrl.updateClientSettings(
                                settings.copyWith(themeMode: s.first),
                              ),
                            ),
                          ],
                        ),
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
                                  style: Theme.of(context).textTheme.bodyMedium,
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
                                    width: 30,
                                    height: 30,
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
                    ExpressiveGroupTile(
                      color: scheme.surfaceContainerLow,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Show model thinking blocks',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          Switch(
                            value: settings.showThinking,
                            onChanged: (v) => ctrl.updateClientSettings(
                              settings.copyWith(showThinking: v),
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
                            child: Text(
                              'Show tool execution steps',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                          Switch(
                            value: settings.showToolSteps,
                            onChanged: (v) => ctrl.updateClientSettings(
                              settings.copyWith(showToolSteps: v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                ExpressiveSectionHeader(
                  'Language Server Logs (${ctrl.logs.length})',
                  icon: Icons.receipt_long_outlined,
                ),
                ExpressiveCard(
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
                ),
              ],
            ),
          ),
        ),
      ],
    ),
        ),
      ],
    );
  }

  Widget _permissionSettingTile(
    BuildContext context, {
    required AgyController ctrl,
    required String preset,
    required IconData icon,
    required String title,
    required String description,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selected = ctrl.globalPermissionPreset == preset;
    return ExpressiveGroupTile(
      color: selected
          ? scheme.secondaryContainer.withValues(alpha: 0.65)
          : scheme.surfaceContainerLow,
      onTap: ctrl.serverStatus.isRunning
          ? () => ctrl.setPermissionPreset(preset, saveAsGlobal: true)
          : null,
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? scheme.onSecondaryContainer
                            : scheme.onSurface,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
          if (selected)
            Icon(Icons.check_rounded, size: 18, color: scheme.primary),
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
