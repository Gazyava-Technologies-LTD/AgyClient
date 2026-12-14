import 'package:material_ui/material_ui.dart';

import '../core/agy_controller.dart';
import 'pages/chat_page.dart';
import 'pages/extensions_page.dart';
import 'pages/settings_page.dart';
import 'pages/terminal_page.dart';
import 'pages/workspace_page.dart';

class AgyAppShell extends StatefulWidget {
  const AgyAppShell({super.key, required this.controller});

  final AgyController controller;

  @override
  State<AgyAppShell> createState() => _AgyAppShellState();
}

class _AgyAppShellState extends State<AgyAppShell> {
  int _selectedNav = 0;

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final status = ctrl.serverStatus;

    final statusColor = switch (status.state) {
      'running' => scheme.tertiary,
      'starting' => scheme.primary,
      'error' => scheme.error,
      _ => scheme.outline,
    };

    return Scaffold(
      body: Column(
        children: [
          if (ctrl.lastError != null)
            MaterialBanner(
              backgroundColor: scheme.errorContainer,
              contentTextStyle: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
              leading: Icon(Icons.error_outline_rounded, color: scheme.error),
              content: Text(ctrl.lastError!),
              actions: [
                TextButton(
                  onPressed: ctrl.clearError,
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          Expanded(
            child: Row(
              children: [
                // Compact MD3 NavigationRail
                NavigationRail(
                  selectedIndex: _selectedNav,
                  onDestinationSelected: (i) => setState(() => _selectedNav = i),
                  labelType: NavigationRailLabelType.all,
                  backgroundColor: scheme.surfaceContainerLowest,
                  leading: Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 16),
                    child: Tooltip(
                      message: status.isRunning
                          ? 'language_server running on :${status.port}'
                          : 'language_server: ${status.state}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => _selectedNav = 4),
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Icon(Icons.rocket_launch_rounded,
                                  size: 20, color: scheme.primary),
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: statusColor,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: scheme.surfaceContainerHigh,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.chat_bubble_outline_rounded),
                      selectedIcon: Icon(Icons.chat_bubble_rounded),
                      label: Text('Chat'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.folder_outlined),
                      selectedIcon: Icon(Icons.folder_rounded),
                      label: Text('Files'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.terminal_rounded),
                      selectedIcon: Icon(Icons.terminal_rounded),
                      label: Text('Terminal'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.extension_outlined),
                      selectedIcon: Icon(Icons.extension_rounded),
                      label: Text('Tools'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings_rounded),
                      label: Text('Settings'),
                    ),
                  ],
                ),
                VerticalDivider(width: 1, thickness: 1, color: scheme.outlineVariant),
                Expanded(
                  child: IndexedStack(
                    index: _selectedNav,
                    children: [
                      ChatPage(
                        controller: ctrl,
                        onOpenFileInWorkspace: (_) => setState(() => _selectedNav = 1),
                      ),
                      WorkspacePage(controller: ctrl),
                      TerminalPage(controller: ctrl),
                      ExtensionsPage(controller: ctrl),
                      SettingsPage(controller: ctrl),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
