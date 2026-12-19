import 'dart:convert';
import 'dart:io';

import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/diag_reporter.dart';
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
  final _tabKeys = <int, GlobalKey>{};
  final TextEditingController _marketSearchCtrl = TextEditingController();
  List<Map<String, dynamic>> _marketplacePlugins = const [];
  bool _loadingMarketplace = false;
  String? _marketplaceError;

  void _revealTab({bool animate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = _tabKeys[_tab]?.currentContext;
      if (!mounted || current == null) return;
      Scrollable.ensureVisible(
        current,
        alignment: 0.5,
        duration: animate && !MediaQuery.disableAnimationsOf(current)
            ? ExpressiveMotion.durationFast
            : Duration.zero,
        curve: ExpressiveMotion.emphasizedDecelerate,
      );
    });
  }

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

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, ctrl),
            ListenableBuilder(
              listenable: ctrl.extensionsChanges,
              builder: (context, _) => _buildTabs(context),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : ExpressiveMotion.durationFast,
                switchInCurve: ExpressiveMotion.emphasizedDecelerate,
                switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
                layoutBuilder: (current, previous) {
                  Widget page(Widget child, {required bool active}) => ExcludeFocus(
                    key: child.key,
                    excluding: !active,
                    child: IgnorePointer(
                      ignoring: !active,
                      child: ExcludeSemantics(excluding: !active, child: child),
                    ),
                  );
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      for (final child in previous) page(child, active: false),
                      if (current != null) page(current, active: true),
                    ],
                  );
                },
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.025),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    0 || 1 || 2 || 3 => _buildControllerTab(ctrl, _tab),
                    _ => _MarketplaceTab(
                      searchController: _marketSearchCtrl,
                      plugins: _marketplacePlugins,
                      loading: _loadingMarketplace,
                      error: _marketplaceError,
                      onReload: () => _loadMarketplace(force: true),
                    ),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AgyController ctrl) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 240 + MediaQuery.textScalerOf(context).scale(80);
        return Row(
          children: [
            if (widget.sidebarCollapsed) ...[
              IconButton(
                tooltip: 'Expand sidebar (Ctrl+B)',
                onPressed: widget.onToggleSidebar,
                icon: const Icon(Icons.view_sidebar_outlined, size: 19),
              ),
              const SizedBox(width: 4),
            ],
            if (compact)
              IconButton.filledTonal(
                tooltip: 'Chat',
                onPressed: widget.onBackToChat,
                icon: const Icon(Icons.arrow_back_rounded),
              )
            else
              FilledButton.tonalIcon(
                onPressed: widget.onBackToChat,
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text('Chat'),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _tab == 3 ? 'Automations' : 'Plugins & Tools',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ListenableBuilder(
              listenable: ctrl.serverChanges,
              builder: (context, _) {
                final VoidCallback? refresh = ctrl.serverStatus.isRunning
                    ? () {
                        ctrl.reloadMcpServers();
                        ctrl.refreshPlugins();
                        ctrl.refreshCustomizations();
                        ctrl.refreshTriggersAndSidecars();
                      }
                    : null;
                if (compact) {
                  return IconButton.filledTonal(
                    tooltip: 'Refresh',
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh_rounded),
                  );
                }
                return FilledButton.tonalIcon(
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Refresh'),
                );
              },
            ),
          ],
        );
      },
    ),
  );

  Widget _buildTabs(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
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
    );
  }

  Widget _buildControllerTab(AgyController ctrl, int tab) => ListenableBuilder(
    listenable: tab == 3
        ? Listenable.merge([ctrl.extensionsChanges, ctrl.serverChanges])
        : ctrl.extensionsChanges,
    builder: (context, _) => switch (tab) {
      0 => _buildMcpList(context, ctrl),
      1 => _buildPluginsList(context, ctrl),
      2 => _buildCustomizationsList(context, ctrl),
      _ => _buildAutomationList(context, ctrl),
    },
  );

  Widget _pillTab(BuildContext context, int idx, String label) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _tab == idx;
    final shape = ExpressiveShape.radius(ExpressiveShape.full);
    return Semantics(
      key: _tabKeys.putIfAbsent(idx, GlobalKey.new),
      selected: selected,
      child: Material(
        color: selected ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: shape,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ExpressiveMotion.durationFast,
        child: InkWell(
          borderRadius: shape,
          onTap: () {
            if (_tab != idx) {
              setState(() => _tab = idx);
              _revealTab(animate: true);
            }
            if (idx == 4) {
              _loadMarketplace();
            }
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Center(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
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
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'No MCP servers reported by language_server.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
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
                            '${srv.tools.length} tools · ${srv.status}',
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
                      flex: 3,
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
                    if (pl.version.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: Tooltip(
                            message: pl.version,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHigh,
                                borderRadius: ExpressiveShape.radius(
                                  ExpressiveShape.full,
                                ),
                              ),
                              child: Text(
                                pl.version,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            ),
                          ),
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
    } catch (e) {
      reportCaughtError('GLOBAL_CUSTOMIZATIONS', e, null, 'DEBUG');
    }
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
        ExpressiveSectionHeader(
          'Scheduled Triggers (${ctrl.triggers.length})',
          icon: Icons.schedule_rounded,
          trailing: FilledButton.tonalIcon(
            onPressed: ctrl.serverStatus.isRunning
                ? () => _createAutomationDialog(context, ctrl)
                : null,
            icon: const Icon(Icons.add_rounded, size: 16),
            label: const Text('New'),
          ),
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
}

class _MarketplaceTab extends StatelessWidget {
  const _MarketplaceTab({
    required this.searchController,
    required this.plugins,
    required this.loading,
    required this.error,
    required this.onReload,
  });

  final TextEditingController searchController;
  final List<Map<String, dynamic>> plugins;
  final bool loading;
  final String? error;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(999),
                  child: TextField(
                    controller: searchController,
                    style: textTheme.bodySmall,
                    decoration: const InputDecoration(
                      hintText: 'Search Antigravity Marketplace plugins…',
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
                onPressed: loading ? null : onReload,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Reload'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: searchController,
            builder: (context, value, _) => _buildResults(context, value.text),
          ),
        ),
      ],
    );
  }

  Widget _buildResults(BuildContext context, String query) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final q = query.trim().toLowerCase();
    final filtered = plugins.where((p) {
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

    if (loading && plugins.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && plugins.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Failed to load Marketplace: $error',
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: scheme.error),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _MarketplacePluginCard(filtered[index]),
    );
  }
}

class _MarketplacePluginCard extends StatelessWidget {
  const _MarketplacePluginCard(this.plugin);

  final Map<String, dynamic> plugin;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final name = plugin['name']?.toString() ?? 'Plugin';
    final author = plugin['author']?.toString() ?? '';
    final desc = plugin['description']?.toString() ?? '';
    final shelf = plugin['shelf']?.toString() ?? '';
    final repo =
        plugin['repository']?.toString() ??
        plugin['homepage']?.toString() ??
        '';
    return ExpressiveCard(
      color: scheme.surfaceContainerLow,
      corner: ExpressiveShape.large,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ExpressiveIconBadge(
            icon: Icons.extension_rounded,
            size: 40,
            iconSize: 20,
            accent: ExpressiveAccent.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (author.isNotEmpty || shelf.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (author.isNotEmpty)
                        Text(
                          'by $author',
                          style: textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (shelf.isNotEmpty)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: ExpressiveShape.radius(
                              ExpressiveShape.full,
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            child: Text(
                              shelf,
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    desc,
                    style: textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (repo.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => launchSafeMarketplaceDocsUrl(repo),
                    child: const Text('Docs'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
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

@visibleForTesting
Future<bool> launchSafeMarketplaceDocsUrl(
  String rawUrl, {
  Future<bool> Function(Uri uri)? launcher,
}) async {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  return launchSafeExternalUri(uri, launcher: launcher);
}
