import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';

/// Borderless Material 3 Expressive (`kequi`) hub for MCP servers, plugins,
/// skills, rules, workflows, triggers, and sidecars.
class ExtensionsPage extends StatefulWidget {
  const ExtensionsPage({
    super.key,
    required this.controller,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    required this.onBackToChat,
    this.initialTab = 1,
  });

  final AgyController controller;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  final VoidCallback onBackToChat;
  final int initialTab;

  @override
  State<ExtensionsPage> createState() => _ExtensionsPageState();
}

class _ExtensionsPageState extends State<ExtensionsPage> {
  late int _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  @override
  void didUpdateWidget(covariant ExtensionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tab = widget.initialTab;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 18, 8),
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
                _tab == 3 ? 'Automations' : 'Plugins & Tools',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: ctrl.serverStatus.isRunning
                    ? () {
                        ctrl.reloadMcpServers();
                        ctrl.refreshPlugins();
                        ctrl.refreshCustomizations();
                        ctrl.refreshTriggersAndSidecars();
                      }
                    : null,
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: const Text('Refresh'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _pillTab(context, 0, 'MCP Servers (${ctrl.mcpServers.length})'),
                    _pillTab(context, 1, 'Plugins (${ctrl.plugins.length})'),
                    _pillTab(
                      context,
                      2,
                      'Customizations (${ctrl.skills.length + ctrl.rules.length + ctrl.workflows.length})',
                    ),
                    _pillTab(
                      context,
                      3,
                      'Automation (${ctrl.triggers.length + ctrl.sidecars.length})',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: AnimatedSwitcher(
                duration: ExpressiveMotion.durationFast,
                switchInCurve: ExpressiveMotion.emphasizedDecelerate,
                switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    0 => _buildMcpList(context, ctrl),
                    1 => _buildPluginsList(context, ctrl),
                    2 => _buildCustomizationsList(context, ctrl),
                    _ => _buildAutomationList(context, ctrl),
                  },
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pillTab(BuildContext context, int idx, String label) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _tab == idx;
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _tab = idx),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                ),
          ),
        ),
      ),
    );
  }

  Widget _buildMcpList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    if (ctrl.mcpServers.isEmpty) {
      return Center(
        child: Text(
          'No MCP servers reported by language_server.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        const ExpressiveSectionHeader('MCP Servers', icon: Icons.hub_outlined),
        ExpressiveGroup(
          children: [
            for (final srv in ctrl.mcpServers)
              ExpressiveGroupTile(
                color: scheme.surfaceContainerLow,
                child: Row(
                  children: [
                    ExpressiveIconBadge(
                      icon: Icons.hub_outlined,
                      accent: srv.error.isEmpty
                          ? ExpressiveAccent.primary
                          : ExpressiveAccent.tertiary,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            srv.name,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          Text(
                            '${srv.tools.length} tools • ${srv.status}',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                          if (srv.error.isNotEmpty)
                            Text(
                              srv.error,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.error,
                                  ),
                            ),
                        ],
                      ),
                    ),
                    Switch(
                      value: !srv.disabled,
                      onChanged: (v) => ctrl.toggleMcpServer(srv.name, v),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPluginsList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    if (ctrl.plugins.isEmpty) {
      return Center(
        child: Text(
          'No plugins installed.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        const ExpressiveSectionHeader('Installed Plugins', icon: Icons.extension_rounded),
        ExpressiveGroup(
          children: [
            for (final pl in ctrl.plugins)
              ExpressiveGroupTile(
                color: scheme.surfaceContainerLow,
                child: Row(
                  children: [
                    const ExpressiveIconBadge(
                      icon: Icons.extension_rounded,
                      accent: ExpressiveAccent.secondary,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pl.name,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          if (pl.description.isNotEmpty)
                            Text(
                              pl.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                        ],
                      ),
                    ),
                    if (pl.version.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          pl.version,
                          style: Theme.of(context).textTheme.labelSmall,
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

  Widget _buildCustomizationsList(BuildContext context, AgyController ctrl) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        _CustomizationExpressiveSection(
          title: 'Skills',
          icon: Icons.auto_fix_high_rounded,
          items: ctrl.skills,
        ),
        _CustomizationExpressiveSection(
          title: 'Rules',
          icon: Icons.rule_rounded,
          items: ctrl.rules,
        ),
        _CustomizationExpressiveSection(
          title: 'Workflows',
          icon: Icons.account_tree_outlined,
          items: ctrl.workflows,
        ),
      ],
    );
  }

  Widget _buildAutomationList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        ExpressiveSectionHeader(
          'Scheduled Triggers (${ctrl.triggers.length})',
          icon: Icons.schedule_rounded,
        ),
        if (ctrl.triggers.isEmpty)
          ExpressiveCard(
            color: scheme.surfaceContainerLow,
            child: Text(
              'No scheduled triggers configured.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          )
        else
          ExpressiveGroup(
            children: [
              for (final t in ctrl.triggers)
                ExpressiveGroupTile(
                  color: scheme.surfaceContainerLow,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t['name']?.toString() ?? t['id']?.toString() ?? 'Trigger',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      if ((t['schedule']?.toString() ?? '').isNotEmpty)
                        Text(
                          t['schedule'].toString(),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ExpressiveSectionHeader(
          'Sidecars (${ctrl.sidecars.length})',
          icon: Icons.memory_rounded,
        ),
        if (ctrl.sidecars.isEmpty)
          ExpressiveCard(
            color: scheme.surfaceContainerLow,
            child: Text(
              'No active sidecars.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          )
        else
          ExpressiveGroup(
            children: [
              for (final s in ctrl.sidecars)
                ExpressiveGroupTile(
                  color: scheme.surfaceContainerLow,
                  child: Text(
                    '${s['name'] ?? s['id'] ?? 'Sidecar'} — ${s['status'] ?? ''}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _CustomizationExpressiveSection extends StatelessWidget {
  const _CustomizationExpressiveSection({
    required this.title,
    required this.icon,
    required this.items,
  });

  final String title;
  final IconData icon;
  final List<CustomizationItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpressiveSectionHeader('$title (${items.length})', icon: icon),
        if (items.isEmpty)
          ExpressiveCard(
            color: scheme.surfaceContainerLow,
            child: Text(
              'None discovered.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
            ),
          )
        else
          ExpressiveGroup(
            children: [
              for (final item in items)
                ExpressiveGroupTile(
                  color: scheme.surfaceContainerLow,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.name,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                          if (item.isBuiltin)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Built-in',
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                        ],
                      ),
                      if (item.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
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
            ],
          ),
      ],
    );
  }
}
