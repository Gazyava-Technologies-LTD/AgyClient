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
import '../widgets/permission_picker_popover.dart';
import 'inspector_panel.dart';

/// Antigravity 2.0 Chat surface in borderless Material 3 Expressive (`kequi`):
/// - Clean centered emblem + greeting for empty drafts with composer always pinned to bottom
/// - Square attachment previews, `+` attach, grouped Model picker with Usage flyout,
///   Local Permissions (`Request Review / Auto / Turbo`), and Enter-to-send composer.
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
  late final FocusNode _inputFocusNode;
  final ScrollController _scrollCtrl = ScrollController();
  final List<PendingAttachment> _attachments = [];
  String _slashQuery = '';

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(_onInputChanged);
    _inputFocusNode = FocusNode(onKeyEvent: _handleInputKeyEvent);
  }

  KeyEventResult _handleInputKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final isShift = HardwareKeyboard.instance.isShiftPressed;
      if (!isShift) {
        if (widget.controller.serverStatus.isRunning) {
          _submit();
        }
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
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
    _inputFocusNode.dispose();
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
        _buildTopBar(context, ctrl, isEmptyDraft: isEmptyDraft),
        Expanded(
          child: isEmptyDraft
              ? _buildEmptyHero(context, ctrl)
              : _buildTimeline(context, ctrl, steps),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 780),
              child: _buildComposerArea(context, ctrl, isEmptyDraft: isEmptyDraft),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    AgyController ctrl, {
    required bool isEmptyDraft,
  }) {
    final scheme = Theme.of(context).colorScheme;

    // Antigravity 2.0 empty start screen has zero clutter in the top bar:
    // only show the sidebar expand button when the sidebar is collapsed.
    if (isEmptyDraft) {
      if (!widget.sidebarCollapsed) {
        return const SizedBox(height: 8);
      }
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 4),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Expand sidebar (Ctrl+B)',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onToggleSidebar,
              icon: const Icon(Icons.view_sidebar_outlined, size: 19),
            ),
          ],
        ),
      );
    }

    final active = ctrl.conversations
        .where((c) => c.cascadeId == ctrl.activeCascadeId)
        .firstOrNull;
    final projectName = active?.workspaceName.isNotEmpty == true
        ? active!.workspaceName
        : (ctrl.draftProject?.name ?? '');
    final ctxUsage = ctrl.activeContextUsage;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Row(
        children: [
          if (widget.sidebarCollapsed) ...[
            IconButton(
              tooltip: 'Expand sidebar (Ctrl+B)',
              visualDensity: VisualDensity.compact,
              onPressed: widget.onToggleSidebar,
              icon: const Icon(Icons.view_sidebar_outlined, size: 19),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Row(
              children: [
                if (projectName.isNotEmpty) ...[
                  Text(
                    projectName,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    child: Text(
                      '/',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                          ),
                    ),
                  ),
                ],
                if (active != null)
                  Flexible(
                    child: Text(
                      active.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                if (active?.isCloud == true) ...[
                  const SizedBox(width: 6),
                  Tooltip(
                    message: 'Cloud conversation',
                    child: Icon(
                      Icons.cloud_outlined,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (ctxUsage != null && ctxUsage.maxContextTokens > 0) ...[
                  const SizedBox(width: 10),
                  Tooltip(
                    message:
                        'Context window: ${(ctxUsage.estimatedTokensUsed / 1000).toStringAsFixed(1)}k / ${(ctxUsage.maxContextTokens / 1000).toStringAsFixed(0)}k tokens',
                    child: Material(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                value: ctxUsage.fraction,
                                strokeWidth: 2.0,
                                backgroundColor: scheme.surfaceContainerHighest,
                                color: ctxUsage.fraction > 0.85
                                    ? scheme.error
                                    : scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 5),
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
              icon: const Icon(Icons.more_horiz_rounded, size: 19),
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

  Widget _buildEmptyHero(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final userName = ctrl.authStatus.userName.trim();
    final firstName = userName.isNotEmpty ? userName.split(RegExp(r'\s+')).first : '';
    final greeting = firstName.isNotEmpty
        ? 'Good to see you, $firstName. What\'s next?'
        : 'Good to see you. What\'s next?';

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CustomPaint(
              size: const Size(52, 52),
              painter: _AntigravityEmblemPainter(
                topColor: scheme.onSurface.withValues(alpha: 0.24),
                bottomColor: scheme.onSurface.withValues(alpha: 0.08),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              ctrl.serverStatus.isRunning
                  ? greeting
                  : (ctrl.serverStatus.isStarting
                      ? 'Connecting to Antigravity…'
                      : 'Antigravity server is offline'),
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w500,
                letterSpacing: -0.3,
              ),
            ),
            if (!ctrl.serverStatus.isRunning && !ctrl.serverStatus.isStarting) ...[
              const SizedBox(height: 16),
              FilledButton.tonalIcon(
                onPressed: ctrl.startServer,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start language_server'),
              ),
            ],
          ],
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
    required bool isEmptyDraft,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final slashMatches = _matchingSlashCommands(ctrl);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ctrl.activeIsRunning)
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
        _buildComposerCard(context, ctrl, isEmptyDraft: isEmptyDraft),
      ],
    );
  }

  Widget _buildComposerCard(
    BuildContext context,
    AgyController ctrl, {
    required bool isEmptyDraft,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final selectedModel = ctrl.selectedModelOption;

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Antigravity 2.0 draft target bar: Local / Cloud + optional Project picker
            if (isEmptyDraft) ...[
              _buildDraftTargetBar(context, ctrl),
              const SizedBox(height: 6),
            ],
            if (_attachments.isNotEmpty) ...[
              SizedBox(
                height: 52,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _attachments.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => _attachmentThumbnail(
                    context,
                    _attachments[i],
                    () => setState(() => _attachments.removeAt(i)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _inputCtrl,
              focusNode: _inputFocusNode,
              minLines: 1,
              maxLines: 6,
              enabled: ctrl.serverStatus.isRunning,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.45),
              decoration: InputDecoration(
                hintText: 'Ask anything, type / for commands…',
                hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                // Attach file / image button (`+` like Antigravity 2.0)
                Tooltip(
                  message: 'Attach image or file',
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: ctrl.serverStatus.isRunning ? _pickAttachment : null,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.add_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                ModelPickerButton(
                  models: ctrl.models,
                  selected: selectedModel,
                  quotaGroups: ctrl.quotaGroups,
                  planName: ctrl.authStatus.planName,
                  onSelected: ctrl.selectModel,
                ),
                const Spacer(),
                PermissionPickerButton(
                  effectivePreset: ctrl.effectivePermissionPreset,
                  globalPreset: ctrl.globalPermissionPreset,
                  onSelected: (preset) => ctrl.setPermissionPreset(preset),
                ),
                const SizedBox(width: 8),
                if (ctrl.activeIsRunning)
                  Tooltip(
                    message: 'Stop generation',
                    child: FilledButton.tonal(
                      onPressed: ctrl.cancelActiveCascade,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                        maximumSize: const Size(36, 36),
                      ),
                      child: const Icon(Icons.stop_rounded, size: 18),
                    ),
                  )
                else
                  Tooltip(
                    message: 'Send (Enter)',
                    child: FilledButton(
                      onPressed: ctrl.serverStatus.isRunning ? () => _submit() : null,
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(36, 36),
                        maximumSize: const Size(36, 36),
                      ),
                      child: const Icon(Icons.arrow_forward_rounded, size: 18),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraftTargetBar(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final isCloud = ctrl.isCloudMode;
    final draftProj = ctrl.draftProject;
    final projects = ctrl.visibleProjects;

    return Row(
      children: [
        // Local vs Cloud selector
        PopupMenuButton<String>(
          tooltip: 'Execution environment',
          onSelected: ctrl.setExecutionMode,
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: 'local',
              checked: !isCloud,
              child: const Row(
                children: [
                  Icon(Icons.desktop_windows_outlined, size: 15),
                  SizedBox(width: 8),
                  Text('Local'),
                ],
              ),
            ),
            CheckedPopupMenuItem(
              value: 'cloud',
              checked: isCloud,
              child: const Row(
                children: [
                  Icon(Icons.cloud_outlined, size: 15),
                  SizedBox(width: 8),
                  Text('Cloud'),
                ],
              ),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isCloud
                  ? scheme.secondaryContainer.withValues(alpha: 0.7)
                  : scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isCloud ? Icons.cloud_outlined : Icons.desktop_windows_outlined,
                  size: 13.5,
                  color: isCloud ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  isCloud ? 'Cloud' : 'Local',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: isCloud
                            ? scheme.onSecondaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: isCloud ? scheme.onSecondaryContainer : scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        // Project / No project selector
        PopupMenuButton<String>(
          tooltip: 'Select project (optional)',
          onSelected: (val) async {
            if (val == '__none__') {
              ctrl.setDraftProject(null);
            } else if (val == '__create__') {
              await _createProjectFromPicker();
            } else {
              final target = projects.where((p) => p.id == val).firstOrNull;
              ctrl.setDraftProject(target);
            }
          },
          itemBuilder: (_) => [
            CheckedPopupMenuItem(
              value: '__none__',
              checked: draftProj == null,
              child: const Text('No project'),
            ),
            if (projects.isNotEmpty) const PopupMenuDivider(),
            for (final proj in projects)
              CheckedPopupMenuItem(
                value: proj.id,
                checked: draftProj?.id == proj.id,
                child: Row(
                  children: [
                    const Icon(Icons.folder_outlined, size: 15),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        proj.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: '__create__',
              child: Row(
                children: [
                  Icon(Icons.create_new_folder_outlined, size: 15),
                  SizedBox(width: 8),
                  Text('Create New Project…'),
                ],
              ),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: draftProj != null
                  ? scheme.surfaceContainerHigh
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  draftProj != null ? Icons.folder_outlined : Icons.chat_bubble_outline_rounded,
                  size: 13.5,
                  color: draftProj != null ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 180),
                  child: Text(
                    draftProj != null ? draftProj.name : 'No project',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: draftProj != null ? FontWeight.w600 : FontWeight.w500,
                          color: draftProj != null
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 14,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        if (draftProj != null) ...[
          const SizedBox(width: 2),
          Tooltip(
            message: 'Detach project (New Conversation without project)',
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: () => ctrl.setDraftProject(null),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _createProjectFromPicker() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Create New Project from Folder',
    );
    if (uri != null) {
      await widget.controller.createProjectFromFolder(uri.toString());
    }
  }

  Widget _attachmentThumbnail(
    BuildContext context,
    PendingAttachment att,
    VoidCallback onRemove,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final ext = p.extension(att.name).replaceFirst('.', '').toUpperCase();

    return Tooltip(
      message: att.name,
      child: SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              top: 4,
              right: 4,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: att.isImage
                    ? Image.memory(
                        base64Decode(att.base64Data),
                        fit: BoxFit.cover,
                      )
                    : Container(
                        color: scheme.surfaceContainerHigh,
                        padding: const EdgeInsets.all(4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.description_outlined,
                              size: 16,
                              color: scheme.primary,
                            ),
                            if (ext.isNotEmpty)
                              Text(
                                ext.length > 4 ? ext.substring(0, 4) : ext,
                                maxLines: 1,
                                overflow: TextOverflow.clip,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: Material(
                color: scheme.surfaceContainerHighest,
                shape: const CircleBorder(),
                elevation: 2,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(2.5),
                    child: Icon(
                      Icons.close_rounded,
                      size: 11,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Minimal Antigravity arch emblem painted smoothly for the empty chat hero.
class _AntigravityEmblemPainter extends CustomPainter {
  const _AntigravityEmblemPainter({
    required this.topColor,
    required this.bottomColor,
  });

  final Color topColor;
  final Color bottomColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.14, h * 0.88)
      ..cubicTo(w * 0.25, h * 0.56, w * 0.34, h * 0.12, w * 0.50, h * 0.12)
      ..cubicTo(w * 0.66, h * 0.12, w * 0.75, h * 0.56, w * 0.86, h * 0.88)
      ..cubicTo(w * 0.73, h * 0.78, w * 0.63, h * 0.54, w * 0.50, h * 0.54)
      ..cubicTo(w * 0.37, h * 0.54, w * 0.27, h * 0.78, w * 0.14, h * 0.88)
      ..close();

    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, bottomColor],
      ).createShader(Rect.fromLTWH(0, 0, w, h))
      ..style = PaintingStyle.fill;

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _AntigravityEmblemPainter oldDelegate) =>
      topColor != oldDelegate.topColor || bottomColor != oldDelegate.bottomColor;
}
