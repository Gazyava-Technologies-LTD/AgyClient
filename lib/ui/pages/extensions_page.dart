import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';

class ExtensionsPage extends StatefulWidget {
  const ExtensionsPage({super.key, required this.controller});

  final AgyController controller;

  @override
  State<ExtensionsPage> createState() => _ExtensionsPageState();
}

class _ExtensionsPageState extends State<ExtensionsPage> {
  int _tab = 0; // 0=MCP, 1=Plugins, 2=Skills/Rules/Workflows, 3=Triggers/Sidecars

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<int>(
                    segments: [
                      ButtonSegment(value: 0, label: Text('MCP (${ctrl.mcpServers.length})')),
                      ButtonSegment(value: 1, label: Text('Plugins (${ctrl.plugins.length})')),
                      ButtonSegment(
                        value: 2,
                        label: Text(
                          'Customizations (${ctrl.skills.length + ctrl.rules.length + ctrl.workflows.length})',
                        ),
                      ),
                      ButtonSegment(
                        value: 3,
                        label: Text('Automation (${ctrl.triggers.length + ctrl.sidecars.length})'),
                      ),
                    ],
                    selected: {_tab},
                    onSelectionChanged: (s) => setState(() => _tab = s.first),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Refresh',
                onPressed: ctrl.serverStatus.isRunning
                    ? () {
                        ctrl.refreshMcpServers();
                        ctrl.refreshPlugins();
                        ctrl.refreshCustomizations();
                        ctrl.refreshTriggersAndSidecars();
                      }
                    : null,
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (_tab) {
            0 => _buildMcpList(context, ctrl),
            1 => _buildPluginsList(context, ctrl),
            2 => _buildCustomizationsList(context, ctrl),
            _ => _buildAutomationList(context, ctrl),
          },
        ),
      ],
    );
  }

  Widget _buildMcpList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Text(
              'MCP Servers',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: ctrl.serverStatus.isRunning ? () => ctrl.reloadMcpServers() : null,
              icon: const Icon(Icons.sync_rounded, size: 16),
              label: const Text('Reload MCP'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (ctrl.mcpServers.isEmpty)
          Text(
            'No MCP servers reported by language_server.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
        for (final srv in ctrl.mcpServers)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.hub_outlined, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        srv.name,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${srv.tools.length} tools'),
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      value: !srv.disabled,
                      onChanged: (v) => ctrl.toggleMcpServer(srv.name, v),
                    ),
                  ],
                ),
                Text(
                  srv.status,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                if (srv.error.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    srv.error,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.error,
                        ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPluginsList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    if (ctrl.plugins.isEmpty) {
      return Center(
        child: Text(
          'No plugins installed',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: ctrl.plugins.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final pl = ctrl.plugins[i];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            children: [
              Icon(Icons.extension_rounded, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pl.name,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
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
                Chip(visualDensity: VisualDensity.compact, label: Text(pl.version)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCustomizationsList(BuildContext context, AgyController ctrl) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _CustomizationGroup(title: 'Skills', items: ctrl.skills),
        const SizedBox(height: 16),
        _CustomizationGroup(title: 'Rules', items: ctrl.rules),
        const SizedBox(height: 16),
        _CustomizationGroup(title: 'Workflows', items: ctrl.workflows),
      ],
    );
  }

  Widget _buildAutomationList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Scheduled Triggers (${ctrl.triggers.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (ctrl.triggers.isEmpty)
          Text(
            'No scheduled triggers configured.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        for (final t in ctrl.triggers)
          ListTile(
            title: Text(t['name']?.toString() ?? t['id']?.toString() ?? 'Trigger'),
            subtitle: Text(t['schedule']?.toString() ?? ''),
          ),
        const SizedBox(height: 16),
        Text(
          'Sidecars (${ctrl.sidecars.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (ctrl.sidecars.isEmpty)
          Text(
            'No active sidecars.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        for (final s in ctrl.sidecars)
          ListTile(
            title: Text(s['name']?.toString() ?? s['id']?.toString() ?? 'Sidecar'),
            subtitle: Text(s['status']?.toString() ?? ''),
          ),
      ],
    );
  }
}

class _CustomizationGroup extends StatelessWidget {
  const _CustomizationGroup({required this.title, required this.items});

  final String title;
  final List<CustomizationItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${items.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Text(
            'None discovered.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          )
        else
          for (final item in items)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.name,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      if (item.isBuiltin)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('Built-in'),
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
                  if (item.path.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      item.path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontFamily: 'Consolas',
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ],
              ),
            ),
      ],
    );
  }
}
