import 'dart:convert';
import 'dart:io';

import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../widgets/dialog_lifecycle.dart';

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
  final _selectedTabKey = GlobalKey();

  void _revealTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = _selectedTabKey.currentContext;
      if (!mounted || current == null) return;
      Scrollable.ensureVisible(current, alignment: 0.5);
    });
  }
  final TextEditingController _marketSearchCtrl = TextEditingController();
  List<Map<String, dynamic>> _marketplacePlugins = const [];
  bool _loadingMarketplace = false;
  String? _marketplaceError;

  void _scheduleMarketplaceLoadIfNeeded() {
    if (_tab != 4) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _tab == 4) {
        _loadMarketplace();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _revealTab();
    _scheduleMarketplaceLoadIfNeeded();
    _marketSearchCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _marketSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMarketplace({bool force = false}) async {
    if (_loadingMarketplace || (!force && _marketplacePlugins.isNotEmpty)) return;
    setState(() {
      _loadingMarketplace = true;
      _marketplaceError = null;
    });
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client
          .getUrl(Uri.parse('https://antigravity.google/api/marketplace'))
          .timeout(const Duration(seconds: 12));
      req.headers.set(HttpHeaders.userAgentHeader, 'AgyClient');
      final resp = await req.close().timeout(const Duration(seconds: 12));
      final body =
          await resp.transform(utf8.decoder).join().timeout(const Duration(seconds: 12));
      if (resp.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${resp.statusCode}');
      }
      final decoded = jsonDecode(body);
      final raw = decoded is Map<String, dynamic>
          ? (decoded['plugins'] as List<dynamic>? ?? const [])
          : const <dynamic>[];
      if (!mounted) return;
      setState(() {
        _marketplacePlugins = raw.whereType<Map<String, dynamic>>().toList();
      });
    } catch (e) {
      if (mounted) {
        setState(() => _marketplaceError = e.toString());
      }
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() => _loadingMarketplace = false);
      }
    }
  }

  @override
  void didUpdateWidget(covariant ExtensionsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab) {
      _tab = widget.initialTab;
      _revealTab();
      _scheduleMarketplaceLoadIfNeeded();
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
              Expanded(
                child: Text(
                  _tab == 3 ? 'Automations' : 'Plugins & Tools',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                ),
              ),
              const SizedBox(width: 8),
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
                    _pillTab(
                      context,
                      4,
                      _marketplacePlugins.isEmpty
                          ? 'Marketplace'
                          : 'Marketplace (${_marketplacePlugins.length})',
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
                    3 => _buildAutomationList(context, ctrl),
                    _ => _buildMarketplaceTab(context),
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
      key: selected ? _selectedTabKey : null,
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          setState(() => _tab = idx);
          _revealTab();
          if (idx == 4) {
            _loadMarketplace();
          }
        },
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
                            '${srv.tools.length} tools â€¢ ${srv.status}',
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

  List<CustomizationItem> _loadLocalHooks() {
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    if (home.isEmpty) return const [];
    final hooksFile = File(p.join(home, '.gemini', 'hooks.json'));
    if (!hooksFile.existsSync()) return const [];
    try {
      final decoded = jsonDecode(hooksFile.readAsStringSync());
      final items = <CustomizationItem>[];
      if (decoded is Map<String, dynamic>) {
        decoded.forEach((eventName, val) {
          final count = val is List ? val.length : 1;
          items.add(CustomizationItem(
            kind: 'hook',
            name: eventName,
            description: '$count handler${count == 1 ? '' : 's'} in hooks.json',
            path: hooksFile.path,
            scope: 'global',
          ));
        });
      }
      return items;
    } catch (_) {
      return const [];
    }
  }

  List<CustomizationItem> _loadLocalCustomSubagents() {
    final home = Platform.environment['USERPROFILE'] ??
        Platform.environment['HOME'] ??
        '';
    if (home.isEmpty) return const [];
    final dir = Directory(p.join(home, '.gemini', 'agents'));
    if (!dir.existsSync()) return const [];
    final items = <CustomizationItem>[];
    try {
      for (final entity in dir.listSync()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.md')) {
          final name = p.basenameWithoutExtension(entity.path);
          items.add(CustomizationItem(
            kind: 'subagent',
            name: name,
            description: entity.path,
            path: entity.path,
            scope: 'global',
          ));
        }
      }
    } catch (_) {}
    return items;
  }

  Widget _buildCustomizationsList(BuildContext context, AgyController ctrl) {
    final hooks = _loadLocalHooks();
    final subagents = _loadLocalCustomSubagents();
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
          title: 'Hooks (hooks.json)',
          icon: Icons.webhook_rounded,
          items: hooks,
        ),
        _CustomizationExpressiveSection(
          title: 'Custom Subagents',
          icon: Icons.groups_outlined,
          items: subagents,
        ),
        _CustomizationExpressiveSection(
          title: 'Workflows',
          icon: Icons.account_tree_outlined,
          items: ctrl.workflows,
        ),
      ],
    );
  }

  Future<void> _createAutomationDialog(BuildContext context, AgyController ctrl) async {
    final cronCtrl = TextEditingController(text: '0 9 * * 1-5');
    final promptCtrl = TextEditingController();
    final created = await showManagedDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Scheduled Automation'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: cronCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cron schedule (5-field)',
                  hintText: '0 9 * * 1-5',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: promptCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Prompt / instruction',
                  hintText: 'Summarize open PRs and send a brief report.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Create via /schedule'),
          ),
        ],
      ),
    );
    final cron = cronCtrl.text.trim();
    final prompt = promptCtrl.text.trim();
    cronCtrl.dispose();
    promptCtrl.dispose();
    if (mounted && created == true && prompt.isNotEmpty) {
      widget.onBackToChat();
      await ctrl.sendMessage('/schedule $cron $prompt');
    }
  }

  Widget _buildAutomationList(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: ExpressiveSectionHeader(
                'Scheduled Triggers (${ctrl.triggers.length})',
                icon: Icons.schedule_rounded,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: ctrl.serverStatus.isRunning
                  ? () => _createAutomationDialog(context, ctrl)
                  : null,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('New'),
            ),
          ],
        ),
        if (ctrl.triggers.isEmpty)
          ExpressiveCard(
            color: scheme.surfaceContainerLow,
            child: Text(
              'No scheduled triggers configured. Click "New" to create one via /schedule.',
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
                  child: Row(
                    children: [
                      Expanded(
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
                      FilledButton.tonal(
                        onPressed: ctrl.serverStatus.isRunning
                            ? () {
                                final prompt = t['prompt']?.toString() ??
                                    t['name']?.toString() ??
                                    '';
                                if (prompt.isNotEmpty) {
                                  widget.onBackToChat();
                                  ctrl.sendMessage(prompt);
                                }
                              }
                            : null,
                        child: const Text('Run now'),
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

  Widget _buildMarketplaceTab(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final q = _marketSearchCtrl.text.trim().toLowerCase();
    final filtered = _marketplacePlugins.where((p) {
      if (q.isEmpty) return true;
      final name = p['name']?.toString().toLowerCase() ?? '';
      final desc = p['description']?.toString().toLowerCase() ?? '';
      final author = p['author']?.toString().toLowerCase() ?? '';
      final shelf = p['shelf']?.toString().toLowerCase() ?? '';
      return name.contains(q) ||
          desc.contains(q) ||
          author.contains(q) ||
          shelf.contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(999),
                  child: TextField(
                    controller: _marketSearchCtrl,
                    style: textTheme.bodySmall,
                    decoration: const InputDecoration(
                      hintText: 'Search Antigravity Marketplace pluginsâ€¦',
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: _loadingMarketplace
                    ? null
                    : () => _loadMarketplace(force: true),
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Reload'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loadingMarketplace && _marketplacePlugins.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _marketplaceError != null && _marketplacePlugins.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Failed to load Marketplace: $_marketplaceError',
                          style: textTheme.bodySmall?.copyWith(color: scheme.error),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, idx) {
                        final p = filtered[idx];
                        final name = p['name']?.toString() ?? 'Plugin';
                        final author = p['author']?.toString() ?? '';
                        final desc = p['description']?.toString() ?? '';
                        final shelf = p['shelf']?.toString() ?? '';
                        final repo = p['repository']?.toString() ??
                            p['homepage']?.toString() ??
                            '';
                        return ExpressiveCard(
                          color: scheme.surfaceContainerLow,
                          corner: ExpressiveShape.large,
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const ExpressiveIconBadge(
                                icon: Icons.extension_rounded,
                                size: 36,
                                iconSize: 18,
                                accent: ExpressiveAccent.primary,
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
                                            name,
                                            style: textTheme.titleSmall?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        if (author.isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          Text(
                                            'by $author',
                                            style: textTheme.labelSmall?.copyWith(
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                        if (shelf.isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: scheme.surfaceContainerHigh,
                                              borderRadius: BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              shelf,
                                              style: textTheme.labelSmall?.copyWith(
                                                fontSize: 10.5,
                                                color: scheme.onSurfaceVariant,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    if (desc.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        desc,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (repo.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                TextButton(
                                  onPressed: () {
                                    final uri = Uri.tryParse(repo);
                                    if (uri != null) {
                                      launchUrl(
                                        uri,
                                        mode: LaunchMode.externalApplication,
                                      );
                                    }
                                  },
                                  child: const Text('Docs'),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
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
