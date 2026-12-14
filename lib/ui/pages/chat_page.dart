import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../widgets/chat_step_card.dart';
import 'inspector_panel.dart';

/// Antigravity 2.0 Chat surface in borderless Material 3 Expressive (`kequi`):
/// centered hero composer for new conversations, airy floating pill composer
/// when a conversation is active, and quick tonal triggers for the right inspector.
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.controller,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    required this.inspectorOpen,
    required this.inspectorTab,
    required this.onOpenInspectorTab,
  });

  final AgyController controller;
  final bool sidebarCollapsed;
  final VoidCallback onToggleSidebar;
  final bool inspectorOpen;
  final InspectorTab inspectorTab;
  final ValueChanged<InspectorTab> onOpenInspectorTab;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit([String? overrideText]) async {
    final text = (overrideText ?? _inputCtrl.text).trim();
    if (text.isEmpty) return;
    if (overrideText == null) _inputCtrl.clear();
    await widget.controller.sendMessage(text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  Future<void> _pickWorkspace() async {
    final uri = await FilePicker.pickDirectory(dialogTitle: 'Select workspace folder');
    if (uri != null) {
      await widget.controller.openWorkspace(uri.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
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

    final isEmptyDraft = ctrl.activeCascadeId == null && steps.isEmpty;

    return Column(
      children: [
        _buildTopBar(context, ctrl),
        Expanded(
          child: isEmptyDraft
              ? _buildCenteredStartView(context, ctrl)
              : Column(
                  children: [
                    Expanded(child: _buildTimeline(context, ctrl, steps)),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 820),
                          child: _buildComposerCard(context, ctrl, isHero: false),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final active = ctrl.conversations
        .where((c) => c.cascadeId == ctrl.activeCascadeId)
        .firstOrNull;
    final wsUri = ctrl.settings.activeWorkspaceUri;
    final wsName = wsUri != null ? p.basename(fileUriToPath(wsUri)) : 'Select workspace';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Row(
        children: [
          if (widget.sidebarCollapsed) ...[
            IconButton(
              tooltip: 'Expand sidebar',
              onPressed: widget.onToggleSidebar,
              icon: const Icon(Icons.menu_open_rounded, size: 20),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Row(
              children: [
                if (active != null) ...[
                  Flexible(
                    child: Text(
                      active.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Material(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(999),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _pickWorkspace,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.folder_outlined, size: 15, color: scheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            wsName,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurface,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (ctrl.activeIsRunning) ...[
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          // Right tonal triggers for Antigravity 2.0 inspector tabs
          _topActionPill(
            context,
            icon: Icons.folder_copy_outlined,
            tooltip: 'Files & Editor',
            active: widget.inspectorOpen && widget.inspectorTab == InspectorTab.files,
            onTap: () => widget.onOpenInspectorTab(InspectorTab.files),
          ),
          const SizedBox(width: 6),
          Badge(
            isLabelVisible: ctrl.activeDiffs.isNotEmpty,
            label: Text('${ctrl.activeDiffs.length}'),
            child: _topActionPill(
              context,
              icon: Icons.difference_outlined,
              tooltip: 'Changes & Diffs',
              active: widget.inspectorOpen && widget.inspectorTab == InspectorTab.diffs,
              onTap: () => widget.onOpenInspectorTab(InspectorTab.diffs),
            ),
          ),
          const SizedBox(width: 6),
          _topActionPill(
            context,
            icon: Icons.terminal_rounded,
            tooltip: 'Terminal',
            active: widget.inspectorOpen && widget.inspectorTab == InspectorTab.terminal,
            onTap: () => widget.onOpenInspectorTab(InspectorTab.terminal),
          ),
          if (ctrl.activeCascadeId != null) ...[
            const SizedBox(width: 4),
            PopupMenuButton<String>(
              tooltip: 'Conversation actions',
              icon: const Icon(Icons.more_horiz_rounded, size: 20),
              onSelected: (action) async {
                if (action == 'fork') {
                  await ctrl.forkActiveConversation();
                } else if (action == 'export') {
                  final md = await ctrl.exportActiveMarkdown();
                  if (md != null && md.isNotEmpty) {
                    await Clipboard.setData(ClipboardData(text: md));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Conversation copied as Markdown'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  }
                } else if (action == 'delete') {
                  await ctrl.deleteConversation(ctrl.activeCascadeId!);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'fork', child: Text('Fork conversation')),
                PopupMenuItem(value: 'export', child: Text('Copy as Markdown')),
                PopupMenuItem(value: 'delete', child: Text('Delete conversation')),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _topActionPill(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required bool active,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? scheme.secondaryContainer : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              icon,
              size: 18,
              color: active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCenteredStartView(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final userName = ctrl.authStatus.userName;
    final greeting = userName.isNotEmpty
        ? 'What shall we build, $userName?'
        : 'What are we building?';

    final quickPrompts = [
      (Icons.architecture_rounded, 'Explain this codebase'),
      (Icons.difference_outlined, 'Review uncommitted Git changes'),
      (Icons.bug_report_outlined, 'Run tests and diagnose failures'),
      (Icons.checklist_rounded, 'Plan a new feature'),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExpressiveIconBadge(
                icon: Icons.auto_awesome_rounded,
                size: 52,
                iconSize: 26,
                accent: ExpressiveAccent.primary,
              ),
              const SizedBox(height: 18),
              Text(
                ctrl.serverStatus.isRunning
                    ? greeting
                    : (ctrl.serverStatus.isStarting
                        ? 'Connecting to Antigravity…'
                        : 'Antigravity server is offline'),
                textAlign: TextAlign.center,
                style: textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                ctrl.serverStatus.isRunning
                    ? '${ctrl.models.length} models ready • ${ctrl.conversations.length} conversations'
                    : 'Start language_server to connect your account, models, and tools.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              if (!ctrl.serverStatus.isRunning && !ctrl.serverStatus.isStarting)
                FilledButton.icon(
                  onPressed: ctrl.startServer,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Start language_server'),
                )
              else ...[
                _buildComposerCard(context, ctrl, isHero: true),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final q in quickPrompts)
                      Material(
                        color: scheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(999),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: ctrl.serverStatus.isRunning ? () => _submit(q.$2) : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 9,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(q.$1, size: 15, color: scheme.primary),
                                const SizedBox(width: 7),
                                Text(
                                  q.$2,
                                  style: textTheme.labelMedium?.copyWith(
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimeline(
    BuildContext context,
    AgyController ctrl,
    List<ChatStep> steps,
  ) {
    if (steps.isEmpty) {
      return Center(
        child: Text(
          'Send a message to start this conversation.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );
    }

    return ListView.separated(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
      itemCount: steps.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final step = steps[index];
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: ChatStepCard(
              step: step,
              showThinking: ctrl.settings.showThinking,
              codeFontSize: ctrl.settings.codeFontSize,
              onOpenFile: (uri) {
                ctrl.openFile(uri);
                widget.onOpenInspectorTab(InspectorTab.files);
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

  Widget _buildComposerCard(
    BuildContext context,
    AgyController ctrl, {
    required bool isHero,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selectedModel = ctrl.selectedModelOption;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, isHero ? 16 : 12, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.enter, control: true): _submit,
              },
              child: TextField(
                controller: _inputCtrl,
                minLines: isHero ? 2 : 1,
                maxLines: 6,
                enabled: ctrl.serverStatus.isRunning,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
                decoration: InputDecoration(
                  hintText: 'Ask anything, @mention files, or describe a task…',
                  hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                // Model selector pill (borderless tonal surface)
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
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                              ),
                          ],
                        ),
                      ),
                  ],
                  child: Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.auto_awesome_rounded, size: 15, color: scheme.primary),
                          const SizedBox(width: 6),
                          Text(
                            selectedModel?.label ?? 'Loading models…',
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          if (selectedModel?.quotaRemainingFraction != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${(selectedModel!.quotaRemainingFraction! * 100).round()}%',
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.primary,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                            ),
                          ],
                          const SizedBox(width: 2),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'Ctrl+Enter',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                      ),
                ),
                const SizedBox(width: 10),
                if (ctrl.activeIsRunning)
                  FilledButton.tonalIcon(
                    onPressed: ctrl.cancelActiveCascade,
                    icon: const Icon(Icons.stop_rounded, size: 18),
                    label: const Text('Stop'),
                  )
                else
                  FilledButton(
                    onPressed: ctrl.serverStatus.isRunning ? () => _submit() : null,
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(12),
                      minimumSize: const Size(40, 40),
                    ),
                    child: const Icon(Icons.arrow_upward_rounded, size: 20),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
