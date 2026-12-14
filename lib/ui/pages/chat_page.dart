import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import '../widgets/chat_step_card.dart';
import '../widgets/model_picker_popover.dart';
import 'inspector_panel.dart';

/// Antigravity 2.0 Chat surface in borderless Material 3 Expressive (`kequi`):
/// - Centered hero composer for new drafts, floating pill composer in active chats
/// - Attachments (`+` images/files), Planning/Fast mode toggle, grouped Model picker,
///   `/` slash-command suggestions, context window usage badge, and live status indicator.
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
  final List<PendingAttachment> _attachments = [];
  String _slashQuery = '';

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    final text = _inputCtrl.text;
    final next = text.startsWith('/') && !text.contains(' ') && !text.contains('\n')
        ? text.toLowerCase()
        : '';
    if (next != _slashQuery) {
      setState(() => _slashQuery = next);
    }
  }

  @override
  void dispose() {
    _inputCtrl.removeListener(_onInputChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit([String? overrideText]) async {
    final text = (overrideText ?? _inputCtrl.text).trim();
    final staged = List<PendingAttachment>.from(_attachments);
    if (text.isEmpty && staged.isEmpty) return;
    if (overrideText == null) _inputCtrl.clear();
    if (staged.isNotEmpty) {
      setState(() => _attachments.clear());
    }
    await widget.controller.sendMessage(text, attachments: staged);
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

  Future<void> _pickAttachment() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Attach image or file',
    );
    if (files.isEmpty) return;
    final added = <PendingAttachment>[];
    for (final f in files) {
      final path = f.path;
      if (path == null || path.isEmpty) continue;
      try {
        final bytes = await File(path).readAsBytes();
        if (bytes.length > 15 * 1024 * 1024) continue;
        added.add(PendingAttachment(
          name: p.basename(path),
          mimeType: _guessMime(path),
          base64Data: base64Encode(bytes),
          filePath: path,
        ));
      } catch (_) {}
    }
    if (added.isNotEmpty && mounted) {
      setState(() => _attachments.addAll(added));
    }
  }

  String _guessMime(String path) {
    final ext = p.extension(path).toLowerCase();
    return switch (ext) {
      '.png' => 'image/png',
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.pdf' => 'application/pdf',
      '.json' => 'application/json',
      '.md' => 'text/markdown',
      _ => 'text/plain',
    };
  }

  Future<void> _pickWorkspace() async {
    final uri = await FilePicker.pickDirectory(dialogTitle: 'Select workspace folder');
    if (uri != null) {
      await widget.controller.openWorkspace(uri.toString());
    }
  }

  List<SlashCommandItem> _matchingSlashCommands(AgyController ctrl) {
    if (_slashQuery.isEmpty) return const [];
    final combined = <String, SlashCommandItem>{
      for (final c in ctrl.slashCommands) c.name.toLowerCase(): c,
      for (final w in ctrl.workflows)
        '/${w.name.toLowerCase()}': SlashCommandItem(
          name: '/${w.name}',
          title: w.name,
          description: w.description,
        ),
    };
    return combined.values
        .where((c) => c.name.toLowerCase().startsWith(_slashQuery))
        .take(6)
        .toList();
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
                          child: _buildComposerArea(context, ctrl, isHero: false),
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
    final ctxUsage = ctrl.activeContextUsage;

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
                if (ctxUsage != null && ctxUsage.maxContextTokens > 0) ...[
                  const SizedBox(width: 8),
                  Tooltip(
                    message:
                        'Context window: ${(ctxUsage.estimatedTokensUsed / 1000).toStringAsFixed(1)}k / ${(ctxUsage.maxContextTokens / 1000).toStringAsFixed(0)}k tokens',
                    child: Material(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                value: ctxUsage.fraction,
                                strokeWidth: 2.2,
                                backgroundColor: scheme.surfaceContainerHighest,
                                color: ctxUsage.fraction > 0.85
                                    ? scheme.error
                                    : scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${(ctxUsage.fraction * 100).round()}%',
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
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
              const ExpressiveIconBadge(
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
                    ? '${ModelFamilyGroup.fromModels(ctrl.models).length} model families ready • ${ctrl.conversations.length} conversations'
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
                _buildComposerArea(context, ctrl, isHero: true),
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
              onSubmitAskQuestion: (responses, {bool cancelled = false}) =>
                  ctrl.submitAskQuestion(step.index, responses, cancelled: cancelled),
              onRevertHere: step.kind == ChatStepKind.userInput ||
                      step.kind == ChatStepKind.plannerResponse
                  ? () => _confirmRevert(context, ctrl, step.index)
                  : null,
              onFeedback: step.messageId.isNotEmpty
                  ? (pos) => ctrl.sendFeedback(step.messageId, positive: pos)
                  : null,
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmRevert(
    BuildContext context,
    AgyController ctrl,
    int stepIndex,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revert conversation?'),
        content: const Text(
          'This reverts the conversation back to this message.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Revert'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ctrl.revertToStep(stepIndex);
    }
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

  Widget _buildComposerArea(
    BuildContext context,
    AgyController ctrl, {
    required bool isHero,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final slashMatches = _matchingSlashCommands(ctrl);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isHero && ctrl.activeIsRunning)
          Padding(
            padding: const EdgeInsets.only(left: 14, bottom: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  ctrl.activeExecutionStatus.isNotEmpty
                      ? ctrl.activeExecutionStatus
                      : 'Working…',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        if (slashMatches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: scheme.surfaceContainerHigh,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final cmd in slashMatches)
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.bolt_rounded, size: 17, color: scheme.primary),
                      title: Text(
                        cmd.name,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              fontFamily: 'Consolas',
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      subtitle: cmd.description.isNotEmpty
                          ? Text(
                              cmd.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            )
                          : null,
                      onTap: () {
                        _inputCtrl.text = '${cmd.name} ';
                        _inputCtrl.selection = TextSelection.collapsed(
                          offset: _inputCtrl.text.length,
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        _buildComposerCard(context, ctrl, isHero: isHero),
      ],
    );
  }

  Widget _buildComposerCard(
    BuildContext context,
    AgyController ctrl, {
    required bool isHero,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selectedModel = ctrl.selectedModelOption;
    final isPlanning = ctrl.plannerMode != 'fast';

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, isHero ? 16 : 12, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_attachments.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _attachments.length; i++)
                    _attachmentChip(context, _attachments[i], () {
                      setState(() => _attachments.removeAt(i));
                    }),
                ],
              ),
              const SizedBox(height: 10),
            ],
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
                  hintText: 'Ask anything, type / for commands, or attach files…',
                  hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                // Attach file / image button (`+` like Antigravity 2.0)
                Tooltip(
                  message: 'Attach image or file',
                  child: Material(
                    color: scheme.surfaceContainerHigh,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: ctrl.serverStatus.isRunning ? _pickAttachment : null,
                      child: const Padding(
                        padding: EdgeInsets.all(7),
                        child: Icon(Icons.add_rounded, size: 17),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Planning / Fast mode pill (Antigravity 2.0)
                Tooltip(
                  message: isPlanning
                      ? 'Planning mode (agentic). Tap to switch to Fast.'
                      : 'Fast mode. Tap to switch to Planning.',
                  child: Material(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(999),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => ctrl.setPlannerMode(isPlanning ? 'fast' : 'planning'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isPlanning ? Icons.layers_outlined : Icons.bolt_rounded,
                              size: 15,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isPlanning ? 'Planning' : 'Fast',
                              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ModelPickerButton(
                  models: ctrl.models,
                  selected: selectedModel,
                  quotaGroups: ctrl.quotaGroups,
                  planName: ctrl.authStatus.planName,
                  onSelected: ctrl.selectModel,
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

  Widget _attachmentChip(
    BuildContext context,
    PendingAttachment att,
    VoidCallback onRemove,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 5, 8, 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (att.isImage)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  base64Decode(att.base64Data),
                  width: 24,
                  height: 24,
                  fit: BoxFit.cover,
                ),
              )
            else
              Icon(Icons.attach_file_rounded, size: 16, color: scheme.primary),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 140),
              child: Text(
                att.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onRemove,
              child: Icon(Icons.close_rounded, size: 14, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
