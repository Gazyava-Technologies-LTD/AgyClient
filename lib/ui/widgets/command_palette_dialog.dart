import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import 'chat_composer_shortcuts.dart';

class _PaletteAction {
  const _PaletteAction({
    required this.category,
    required this.title,
    this.subtitle = '',
    required this.icon,
    required this.onSelect,
  });

  final String category;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onSelect;
}

/// Antigravity 2.0 Command Palette (`Ctrl+K`) in borderless Material 3
/// Expressive (`kequi`): instant search across conversations, projects,
/// workspace files, and application commands.
Future<void> showAgyCommandPalette({
  required BuildContext context,
  required AgyController controller,
  required VoidCallback onNewConversation,
  required VoidCallback onOpenSettings,
  required VoidCallback onOpenPlugins,
  required VoidCallback onOpenOverview,
  required VoidCallback onToggleSidebar,
  required ValueChanged<String> onSelectConversation,
  required ValueChanged<String> onOpenFile,
  required ValueChanged<ProjectItem> onSelectProject,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Theme.of(context).colorScheme.scrim.withValues(alpha: 0.45),
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: ExpressiveMotion.durationFast,
            curve: ExpressiveMotion.emphasizedDecelerate,
            reverseCurve: ExpressiveMotion.emphasizedAccelerate,
          ),
    builder: (ctx) => _CommandPaletteDialog(
      controller: controller,
      onNewConversation: onNewConversation,
      onOpenSettings: onOpenSettings,
      onOpenPlugins: onOpenPlugins,
      onOpenOverview: onOpenOverview,
      onToggleSidebar: onToggleSidebar,
      onSelectConversation: onSelectConversation,
      onOpenFile: onOpenFile,
      onSelectProject: onSelectProject,
    ),
  );
}

class _CommandPaletteDialog extends StatefulWidget {
  const _CommandPaletteDialog({
    required this.controller,
    required this.onNewConversation,
    required this.onOpenSettings,
    required this.onOpenPlugins,
    required this.onOpenOverview,
    required this.onToggleSidebar,
    required this.onSelectConversation,
    required this.onOpenFile,
    required this.onSelectProject,
  });

  final AgyController controller;
  final VoidCallback onNewConversation;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenPlugins;
  final VoidCallback onOpenOverview;
  final VoidCallback onToggleSidebar;
  final ValueChanged<String> onSelectConversation;
  final ValueChanged<String> onOpenFile;
  final ValueChanged<ProjectItem> onSelectProject;

  @override
  State<_CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<_CommandPaletteDialog> {
  static const _maxFilteredResults = 24;

  final TextEditingController _queryCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final List<GlobalKey> _rowKeys = List.generate(
    _maxFilteredResults,
    (_) => GlobalKey(),
  );
  int _selected = 0;
  bool _executing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _queryCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<_PaletteAction> _buildItems() {
    final ctrl = widget.controller;
    final q = _queryCtrl.text.trim().toLowerCase();
    final items = <_PaletteAction>[
      _PaletteAction(
        category: 'Command',
        title: 'New Conversation',
        subtitle: 'Start a fresh chat',
        icon: Icons.add_rounded,
        onSelect: widget.onNewConversation,
      ),
      _PaletteAction(
        category: 'Command',
        title: 'Open Overview',
        subtitle: 'Files changed, artifacts, tools & context summary',
        icon: Icons.dashboard_outlined,
        onSelect: widget.onOpenOverview,
      ),
      _PaletteAction(
        category: 'Command',
        title: 'Toggle Sidebar',
        subtitle: 'Ctrl+B',
        icon: Icons.view_sidebar_outlined,
        onSelect: widget.onToggleSidebar,
      ),
      _PaletteAction(
        category: 'Command',
        title: 'Plugins & Tools',
        subtitle: 'Manage MCP servers, skills, rules & automations',
        icon: Icons.extension_outlined,
        onSelect: widget.onOpenPlugins,
      ),
      _PaletteAction(
        category: 'Command',
        title: 'Settings',
        subtitle: 'Models, updates, appearance & accounts',
        icon: Icons.settings_outlined,
        onSelect: widget.onOpenSettings,
      ),
      _PaletteAction(
        category: 'Command',
        title: 'Check Backend Updates',
        subtitle: 'Check antigravity.google releases & changelog',
        icon: Icons.system_update_alt_rounded,
        onSelect: () => ctrl.checkBackendUpdates(),
      ),
    ];

    for (final conv in ctrl.conversations) {
      items.add(
        _PaletteAction(
          category: conv.isCloud ? 'Cloud' : 'Chat',
          title: conv.title,
          subtitle: [
            if (conv.workspaceName.isNotEmpty) conv.workspaceName,
            if (conv.shortAgeLabel.isNotEmpty) conv.shortAgeLabel,
          ].join(' · '),
          icon: conv.isCloud
              ? Icons.cloud_outlined
              : Icons.chat_bubble_outline_rounded,
          onSelect: () => widget.onSelectConversation(conv.cascadeId),
        ),
      );
    }

    for (final proj in ctrl.projects) {
      items.add(
        _PaletteAction(
          category: 'Project',
          title: proj.name,
          subtitle: '${proj.conversationIds.length} conversations',
          icon: proj.isCloud
              ? Icons.cloud_queue_rounded
              : Icons.folder_outlined,
          onSelect: () => widget.onSelectProject(proj),
        ),
      );
    }

    for (final entry in ctrl.dirEntries) {
      if (entry.isDirectory) continue;
      items.add(
        _PaletteAction(
          category: 'File',
          title: entry.name,
          subtitle: fileUriToPath(entry.uri),
          icon: Icons.description_outlined,
          onSelect: () => widget.onOpenFile(entry.uri),
        ),
      );
    }

    if (q.isEmpty) return items.take(18).toList();
    return items
        .where(
          (it) =>
              it.title.toLowerCase().contains(q) ||
              it.subtitle.toLowerCase().contains(q) ||
              it.category.toLowerCase().contains(q),
        )
        .take(_maxFilteredResults)
        .toList();
  }

  void _select(int index, {required bool forward}) {
    setState(() => _selected = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selected != index) return;
      final row = _rowKeys[index].currentContext;
      if (row == null) return;
      Scrollable.ensureVisible(
        row,
        alignmentPolicy: forward
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  void _execute(_PaletteAction item) {
    if (_executing || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    _executing = true;
    Navigator.of(context).pop();
    item.onSelect();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final items = _buildItems();
    final safeIdx = items.isEmpty ? 0 : _selected.clamp(0, items.length - 1);
    final size = MediaQuery.sizeOf(context);

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: size.width < 400 ? 12 : 24,
        vertical: size.height < 500 ? 12 : 48,
      ),
      alignment: Alignment.topCenter,
      constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
      backgroundColor: scheme.surfaceContainerHigh,
      elevation: 6,
      shadowColor: scheme.shadow,
      surfaceTintColor: Colors.transparent,
      shape: ExpressiveShape.border(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Focus(
        onKeyEvent: (_, event) {
          if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.tab) {
            return KeyEventResult.handled;
          }
          if (isImeComposing(_queryCtrl.value)) {
            return KeyEventResult.ignored;
          }
          if (items.isNotEmpty) {
            if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
              final next = (safeIdx + 1) % items.length;
              _select(next, forward: next > safeIdx);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
              final next = (safeIdx - 1 + items.length) % items.length;
              _select(next, forward: next > safeIdx);
              return KeyEventResult.handled;
            }
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
              _execute(items[safeIdx]);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
              child: Row(
                children: [
                  Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _queryCtrl,
                      focusNode: _focusNode,
                      onChanged: (_) => _select(0, forward: false),
                      style: textTheme.bodyLarge,
                      decoration: InputDecoration(
                        hintText: 'Search chats, projects, files, or commands…',
                        hintStyle: textTheme.bodyLarge?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  if (size.width >= 360) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: ExpressiveShape.radius(
                          ExpressiveShape.extraSmall,
                        ),
                      ),
                      child: Text(
                        'ESC',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(items.isEmpty ? 24 : 8),
                child: items.isEmpty
                    ? Text(
                        'No matching items.',
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : Column(
                        children: [
                          for (final (index, item) in items.indexed)
                            _buildResult(
                              context,
                              item,
                              index,
                              active: index == safeIdx,
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResult(
    BuildContext context,
    _PaletteAction item,
    int index, {
    required bool active,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final foreground = active ? scheme.onSecondaryContainer : scheme.onSurface;
    return MouseRegion(
      key: _rowKeys[index],
      onHover: (_) {
        if (_selected != index) setState(() => _selected = index);
      },
      child: Material(
        color: active ? scheme.secondaryContainer : Colors.transparent,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : ExpressiveMotion.durationFast,
        borderRadius: ExpressiveShape.radius(ExpressiveShape.medium),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          selected: active,
          child: InkWell(
            canRequestFocus: false,
            onTap: () => _execute(item),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    item.icon,
                    size: 20,
                    color: active ? foreground : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final category = Text(
                          item.category,
                          style: textTheme.labelSmall?.copyWith(
                            color: active
                                ? foreground
                                : scheme.onSurfaceVariant,
                          ),
                        );
                        final showTrailingCategory =
                            constraints.maxWidth >=
                            225 * MediaQuery.textScalerOf(context).scale(1);
                        final label = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!showTrailingCategory) category,
                            Text(
                              item.title,
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: foreground,
                              ),
                            ),
                            if (item.subtitle.isNotEmpty)
                              Text(
                                item.subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  color: active
                                      ? foreground
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        );
                        if (!showTrailingCategory) return label;
                        return Row(
                          children: [
                            Expanded(child: label),
                            const SizedBox(width: 12),
                            category,
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
