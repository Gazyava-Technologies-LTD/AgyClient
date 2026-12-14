import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../theme.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});

  final AgyController controller;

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

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Settings & Diagnostics',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 16),

                // Account card
                _SectionCard(
                  title: 'Account & Authentication',
                  icon: Icons.account_circle_outlined,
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
                                  auth.hasValidAuth
                                      ? (auth.userEmail.isNotEmpty
                                          ? auth.userEmail
                                          : 'Signed in')
                                      : 'Not signed in',
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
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
                            OutlinedButton(
                              onPressed: ctrl.serverStatus.isRunning ? () => ctrl.logout() : null,
                              child: const Text('Sign out'),
                            )
                          else
                            FilledButton(
                              onPressed: ctrl.serverStatus.isRunning && !ctrl.loginInProgress
                                  ? () => ctrl.startLogin()
                                  : null,
                              child: Text(ctrl.loginInProgress ? 'Signing in…' : 'Sign in'),
                            ),
                        ],
                      ),
                      if (ctrl.loginUrl != null && !auth.hasValidAuth) ...[
                        const SizedBox(height: 12),
                        SelectableText(
                          ctrl.loginUrl!,
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                fontFamily: 'Consolas',
                                color: scheme.primary,
                              ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _authCodeCtrl,
                                decoration: InputDecoration(
                                  hintText: 'Paste OAuth code (if browser callback was manual)',
                                  isDense: true,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: () => ctrl.submitAuthCode(_authCodeCtrl.text),
                              child: const Text('Submit code'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Language server card
                _SectionCard(
                  title: 'Language Server',
                  icon: Icons.dns_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: status.isRunning
                                  ? scheme.tertiary
                                  : (status.isError ? scheme.error : scheme.outline),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              status.isRunning
                                  ? 'Running on 127.0.0.1:${status.port} (PID ${status.pid ?? "-"})'
                                  : 'Status: ${status.state}',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          if (status.isRunning) ...[
                            OutlinedButton(
                              onPressed: ctrl.stopServer,
                              child: const Text('Stop'),
                            ),
                            const SizedBox(width: 8),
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
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              settings.languageServerPath ??
                                  ctrl.discoveredBinaryPath ??
                                  'Binary not detected',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontFamily: 'Consolas',
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                          TextButton(
                            onPressed: _pickLsBinary,
                            child: const Text('Browse…'),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Auto-start language_server on launch'),
                        value: settings.autoStartServer,
                        onChanged: (v) => ctrl.updateClientSettings(
                          settings.copyWith(autoStartServer: v),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Appearance MD3 + kequi card
                _SectionCard(
                  title: 'Appearance (Material 3 / kequi)',
                  icon: Icons.palette_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Use system dynamic color'),
                        value: settings.useDynamicColor,
                        onChanged: (v) => ctrl.updateClientSettings(
                          settings.copyWith(useDynamicColor: v),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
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
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: Color(argb),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: settings.seedColorArgb == argb
                                        ? scheme.onSurface
                                        : Colors.transparent,
                                    width: 2.5,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show model thinking blocks'),
                        value: settings.showThinking,
                        onChanged: (v) => ctrl.updateClientSettings(
                          settings.copyWith(showThinking: v),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show tool execution steps'),
                        value: settings.showToolSteps,
                        onChanged: (v) => ctrl.updateClientSettings(
                          settings.copyWith(showToolSteps: v),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Live logs
                _SectionCard(
                  title: 'Language Server Logs (${ctrl.logs.length})',
                  icon: Icons.receipt_long_outlined,
                  child: Container(
                    height: 220,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: SingleChildScrollView(
                      reverse: true,
                      child: SelectableText(
                        ctrl.logs.isEmpty ? 'No logs yet.' : ctrl.logs.join('\n'),
                        style: TextStyle(
                          fontFamily: 'Consolas',
                          fontSize: 11.5,
                          height: 1.35,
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
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}
