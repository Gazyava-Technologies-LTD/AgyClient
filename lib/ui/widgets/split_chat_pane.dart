import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import 'chat_step_card.dart';
import 'model_picker_popover.dart';
import 'work_steps_group.dart';

/// Compact secondary chat pane for Antigravity 2.0 Split View and `/btw`
/// Side Question tabs, complete with multiline composer and Model Picker.
class SplitChatPane extends StatefulWidget {
  const SplitChatPane({
    super.key,
    required this.controller,
    required this.onOpenFile,
  });

  final AgyController controller;
  final ValueChanged<String> onOpenFile;

  @override
  State<SplitChatPane> createState() => _SplitChatPaneState();
}

class _SplitChatPaneState extends State<SplitChatPane> {
  final TextEditingController _inputCtrl = TextEditingController();
  late final FocusNode _inputFocusNode;
  bool _hasInput = false;

  @override
  void initState() {
    super.initState();
    _inputFocusNode = FocusNode(onKeyEvent: _handleKeyEvent);
    _inputCtrl.addListener(() {
      final has = _inputCtrl.text.trim().isNotEmpty;
      if (has != _hasInput) {
        setState(() => _hasInput = has);
      }
    });
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final shift = HardwareKeyboard.instance.isShiftPressed;
      if (!shift) {
        _send();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _send() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    widget.controller.sendSplitMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cid = ctrl.splitCascadeId;
    final conv = ctrl.conversations.where((c) => c.cascadeId == cid).firstOrNull;
    final sideEntry = ctrl.sideQuestions.where((e) => e.cascadeId == cid).firstOrNull;
    final title = ctrl.splitIsSideQuestion
        ? (sideEntry != null && sideEntry.title != 'Side Question'
            ? sideEntry.title
            : 'Side Question (/btw)')
        : (conv?.title ?? 'Split View');

    final visible = ctrl.splitSteps.where((s) => !s.isInternalStep).toList();
    final workBuf = <ChatStep>[];
    String? activeFocus;
    final items = <Widget>[];
    void flushWork() {
      if (workBuf.isNotEmpty) {
        items.add(
          WorkStepsGroupCard(
            steps: List<ChatStep>.unmodifiable(workBuf),
            showThinking: ctrl.settings.showThinking,
            codeFontSize: ctrl.settings.codeFontSize,
            isActiveTurn: ctrl.splitIsRunning && workBuf.any((w) => w.isRunning),
            focusTitle: activeFocus,
            onOpenFile: widget.onOpenFile,
          ),
        );
        workBuf.clear();
      }
    }

    for (final s in visible) {
      if (s.kind == ChatStepKind.updateFocus) {
        flushWork();
        activeFocus = s.text.trim().isNotEmpty ? s.text.trim() : activeFocus;
        continue;
      }
      final isReply = s.kind == ChatStepKind.plannerResponse &&
          (s.text.trim().isNotEmpty || s.mediaBase64.isNotEmpty);
      if (s.kind == ChatStepKind.userInput ||
          s.kind == ChatStepKind.updateSteps ||
          isReply ||
          s.kind == ChatStepKind.error ||
          s.kind == ChatStepKind.notifyUser) {
        flushWork();
        if (s.kind == ChatStepKind.userInput) activeFocus = null;
        items.add(
          ChatStepCard(
            step: s,
            showThinking: ctrl.settings.showThinking,
            codeFontSize: ctrl.settings.codeFontSize,
            showActionBar: isReply,
            onOpenFile: widget.onOpenFile,
          ),
        );
      } else {
        workBuf.add(s);
      }
    }
    flushWork();

    return Material(
      color: scheme.surface,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.hardEdge,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
            child: Row(
              children: [
                Icon(
                  ctrl.splitIsSideQuestion
                      ? Icons.add_comment_outlined
                      : Icons.vertical_split_rounded,
                  size: 16,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: 'Close Split View',
                  visualDensity: VisualDensity.compact,
                  onPressed: ctrl.closeSplitConversation,
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: 0.3)),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      ctrl.splitIsSideQuestion
                          ? 'Ask a side question without interrupting the main chat.'
                          : 'Waiting for response…',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => items[i],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Material(
              color: scheme.surfaceContainerLow,
              borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _inputCtrl,
                      focusNode: _inputFocusNode,
                      minLines: 1,
                      maxLines: 5,
                      enabled: ctrl.serverStatus.isRunning,
                      style: textTheme.bodyMedium?.copyWith(height: 1.4),
                      decoration: InputDecoration(
                        hintText: ctrl.splitIsSideQuestion
                            ? 'Ask a side question…'
                            : 'Reply in split view…',
                        hintStyle: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 2),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ModelPickerButton(
                          models: ctrl.models,
                          selected: ctrl.splitSelectedModel,
                          quotaGroups: ctrl.quotaGroups,
                          planName: ctrl.authStatus.planName,
                          refreshingQuota: ctrl.refreshingQuota,
                          onSelected: ctrl.selectSplitModel,
                          onRefreshQuota: () {
                            ctrl.refreshQuota(forceRefresh: true);
                            ctrl.refreshModels();
                          },
                        ),
                        const Spacer(),
                        if (ctrl.splitIsRunning && !_hasInput)
                          FilledButton.tonal(
                            onPressed: ctrl.cancelSplitRun,
                            style: FilledButton.styleFrom(
                              backgroundColor: scheme.errorContainer,
                              foregroundColor: scheme.onErrorContainer,
                              shape: const CircleBorder(),
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(32, 32),
                              maximumSize: const Size(32, 32),
                            ),
                            child: const Icon(Icons.stop_rounded, size: 17),
                          )
                        else
                          FilledButton(
                            onPressed: _hasInput && ctrl.serverStatus.isRunning
                                ? _send
                                : null,
                            style: FilledButton.styleFrom(
                              shape: const CircleBorder(),
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(32, 32),
                              maximumSize: const Size(32, 32),
                            ),
                            child: const Icon(Icons.arrow_forward_rounded, size: 17),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
