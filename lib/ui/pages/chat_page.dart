import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../widgets/chat_step_card.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.controller,
    required this.onOpenFileInWorkspace,
  });

  final AgyController controller;
  final ValueChanged<String> onOpenFileInWorkspace;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  bool _showDiffDrawer = false;
  String? _selectedDiffUri;
  String _filter = '';

  @override
  void dispose() {
    _inputCtrl.dispose();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    await widget.controller.sendMessage(text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 1080;

    final filtered = ctrl.conversations.where((c) {
      if (_filter.isEmpty) return true;
      return c.title.toLowerCase().contains(_filter.toLowerCase());
    }).toList();

    return Row(
      children: [
        // Conversation list pane
        Container(
          width: 268,
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLow,
            border: Border(right: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: ctrl.serverStatus.isRunning
                            ? () => ctrl.createNewConversation()
                            : null,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('New chat'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Refresh conversations',
                      onPressed: ctrl.serverStatus.isRunning
                          ? () => ctrl.refreshConversations()
                          : null,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _filter = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Filter conversations',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            ctrl.serverStatus.isRunning
                                ? 'No conversations yet'
                                : 'Start language_server to load chats',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 2),
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final selected = item.cascadeId == ctrl.activeCascadeId;
                          return _ConversationTile(
                            item: item,
                            selected: selected,
                            onTap: () => ctrl.selectConversation(item.cascadeId),
                            onDelete: () => ctrl.deleteConversation(item.cascadeId),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),

        // Main chat timeline + composer
        Expanded(
          child: Column(
            children: [
              _buildChatHeader(context, ctrl),
              Expanded(child: _buildTimeline(context, ctrl)),
              _buildComposer(context, ctrl),
            ],
          ),
        ),

        // Right diff/changes panel
        if (_showDiffDrawer && wide)
          SizedBox(
            width: 380,
            child: Material(
              color: scheme.surfaceContainerLow,
              shape: Border(left: BorderSide(color: scheme.outlineVariant)),
              child: _buildDiffPanel(context, ctrl),
            ),
          ),
      ],
    );
  }

  Widget _buildChatHeader(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final active = ctrl.conversations
        .where((c) => c.cascadeId == ctrl.activeCascadeId)
        .firstOrNull;
    final title = active?.title ?? 'Antigravity Chat';

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                if (ctrl.settings.activeWorkspaceUri != null)
                  Text(
                    fileUriToPath(ctrl.settings.activeWorkspaceUri!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontFamily: 'Consolas',
                        ),
                  ),
              ],
            ),
          ),
          if (ctrl.activeIsRunning) ...[
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.primary,
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (ctrl.activeCascadeId != null) ...[
            IconButton(
              tooltip: 'Fork conversation',
              onPressed: () => ctrl.forkActiveConversation(),
              icon: const Icon(Icons.call_split_rounded, size: 18),
            ),
            IconButton(
              tooltip: 'Copy conversation as Markdown',
              onPressed: () async {
                final md = await ctrl.exportActiveMarkdown();
                if (md != null && md.isNotEmpty && context.mounted) {
                  await Clipboard.setData(ClipboardData(text: md));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Conversation Markdown copied')),
                    );
                  }
                }
              },
              icon: const Icon(Icons.download_outlined, size: 18),
            ),
          ],
          Badge(
            isLabelVisible: ctrl.activeDiffs.isNotEmpty,
            label: Text('${ctrl.activeDiffs.length}'),
            child: IconButton(
              tooltip: 'Toggle Diffs panel',
              isSelected: _showDiffDrawer,
              onPressed: () {
                setState(() => _showDiffDrawer = !_showDiffDrawer);
                if (_showDiffDrawer) {
                  ctrl.refreshActiveDiffs();
                }
              },
              icon: const Icon(Icons.difference_outlined, size: 18),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimeline(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final steps = ctrl.activeSteps.where((s) {
      if (!ctrl.settings.showToolSteps &&
          s.kind != ChatStepKind.userInput &&
          s.kind != ChatStepKind.plannerResponse &&
          s.kind != ChatStepKind.notifyUser &&
          s.kind != ChatStepKind.error) {
        return false;
      }
      return true;
    }).toList();

    if (steps.isEmpty) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 36,
                  color: scheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  ctrl.serverStatus.isRunning
                      ? 'Ready to work'
                      : 'Language server offline',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  ctrl.serverStatus.isRunning
                      ? 'Ask a question, describe a change, or select a conversation from the sidebar.'
                      : 'Start language_server to connect to your Antigravity account, tools, and workspaces.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                if (!ctrl.serverStatus.isRunning && !ctrl.serverStatus.isStarting) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => ctrl.startServer(),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Start language_server'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return ListView.separated(
      controller: _scrollCtrl,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      itemCount: steps.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final step = steps[index];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ChatStepCard(
              step: step,
              showThinking: ctrl.settings.showThinking,
              codeFontSize: ctrl.settings.codeFontSize,
              onOpenFile: (uri) {
                ctrl.openFile(uri);
                widget.onOpenFileInWorkspace(uri);
              },
              onApproveInteraction: () => _handleInteraction(ctrl, step, allow: true),
              onRejectInteraction: () => _handleInteraction(ctrl, step, allow: false),
            ),
          ),
        );
      },
    );
  }

  void _handleInteraction(AgyController ctrl, ChatStep step, {required bool allow}) {
    final payload = switch (step.kind) {
      ChatStepKind.runCommand => {
          'runCommand': {'confirm': allow},
        },
      ChatStepKind.mcpTool => {
          'mcp': {'confirm': allow},
        },
      _ => {
          'permission': {'allow': allow},
        },
    };
    ctrl.respondToInteraction(stepIndex: step.index, interactionPayload: payload);
  }

  Widget _buildComposer(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final selectedModel = ctrl.selectedModelOption;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
                  },
                  child: TextField(
                    controller: _inputCtrl,
                    minLines: 1,
                    maxLines: 6,
                    enabled: ctrl.serverStatus.isRunning,
                    decoration: const InputDecoration(
                      hintText: 'Message Antigravity… (Ctrl+Enter to send)',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    // Model selector
                    PopupMenuButton<ModelOption>(
                      tooltip: 'Select model',
                      enabled: ctrl.models.isNotEmpty,
                      onSelected: ctrl.selectModel,
                      itemBuilder: (_) => [
                        for (final m in ctrl.models)
                          PopupMenuItem<ModelOption>(
                            value: m,
                            enabled: !m.disabled,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(m.label),
                                      if (m.tagTitle.isNotEmpty)
                                        Text(
                                          m.tagTitle,
                                          style: Theme.of(context)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(color: scheme.onSurfaceVariant),
                                        ),
                                    ],
                                  ),
                                ),
                                if (m.quotaRemainingFraction != null)
                                  Text(
                                    '${(m.quotaRemainingFraction! * 100).round()}%',
                                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                          color: scheme.primary,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.memory_rounded, size: 15, color: scheme.primary),
                            const SizedBox(width: 6),
                            Text(
                              selectedModel?.label ?? 'Default model',
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.arrow_drop_down_rounded, size: 18),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (ctrl.activeIsRunning)
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.cancelActiveCascade(),
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: const Text('Stop'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: ctrl.serverStatus.isRunning ? _submit : null,
                        icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                        label: const Text('Send'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDiffPanel(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final diffs = ctrl.activeDiffs;
    final selected = diffs.where((d) => d.uri == _selectedDiffUri).firstOrNull ??
        (diffs.isNotEmpty ? diffs.first : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
          ),
          child: Row(
            children: [
              Text(
                'Modified files (${diffs.length})',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Refresh diffs',
                onPressed: () => ctrl.refreshActiveDiffs(),
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            ],
          ),
        ),
        if (diffs.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                'No file diffs in this conversation',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ),
          )
        else ...[
          SizedBox(
            height: 150,
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: diffs.length,
              itemBuilder: (context, i) {
                final d = diffs[i];
                final isSel = d.uri == selected?.uri;
                return ListTile(
                  dense: true,
                  selected: isSel,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  leading: Icon(
                    d.isArtifactFile
                        ? Icons.article_outlined
                        : Icons.insert_drive_file_outlined,
                    size: 16,
                  ),
                  title: Text(
                    d.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => setState(() => _selectedDiffUri = d.uri),
                );
              },
            ),
          ),
          const Divider(height: 1),
          if (selected != null)
            Expanded(
              child: _SimpleUnifiedDiffView(
                original: selected.originalContent,
                modified: selected.modifiedContent,
                fontSize: ctrl.settings.codeFontSize - 1,
              ),
            ),
        ],
      ],
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.item,
    required this.selected,
    required this.onTap,
    required this.onDelete,
  });

  final ConversationSummary item;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: selected ? scheme.secondaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: item.isRunning
                      ? scheme.primary
                      : (item.isWaitingForUser
                          ? scheme.tertiary
                          : scheme.outlineVariant),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                            color: selected
                                ? scheme.onSecondaryContainer
                                : scheme.onSurface,
                          ),
                    ),
                    Text(
                      '${item.stepCount} steps',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                tooltip: 'Delete conversation',
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SimpleUnifiedDiffView extends StatelessWidget {
  const _SimpleUnifiedDiffView({
    required this.original,
    required this.modified,
    required this.fontSize,
  });

  final String original;
  final String modified;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final oldLines = original.split('\n');
    final newLines = modified.split('\n');
    final oldSet = oldLines.toSet();
    final newSet = newLines.toSet();

    final rows = <(String prefix, String line, Color? bg)>[];
    for (final l in oldLines) {
      if (!newSet.contains(l)) {
        rows.add(('-', l, scheme.errorContainer.withValues(alpha: 0.35)));
      }
    }
    for (final l in newLines) {
      if (!oldSet.contains(l)) {
        rows.add(('+', l, scheme.tertiaryContainer.withValues(alpha: 0.38)));
      } else {
        rows.add((' ', l, null));
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final r = rows[i];
        return Container(
          color: r.$3,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          child: Text(
            '${r.$1} ${r.$2}',
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: fontSize,
              height: 1.35,
            ),
          ),
        );
      },
    );
  }
}
