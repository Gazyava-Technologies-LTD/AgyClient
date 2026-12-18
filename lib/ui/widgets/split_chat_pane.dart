import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';
import '../../core/models.dart';
import 'chat_composer_shortcuts.dart';
import 'chat_step_card.dart';
import 'model_picker_popover.dart';
import 'work_steps_group.dart';

/// Compact secondary chat pane for Split View and /btw side questions.
class SplitChatPane extends StatelessWidget {
  const SplitChatPane({
    super.key,
    required this.controller,
    required this.onOpenFile,
  });

  final AgyController controller;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
      clipBehavior: Clip.hardEdge,
      child: Column(
        children: [
          _SplitHeader(controller),
          Divider(
            height: 1,
            color: scheme.outlineVariant.withValues(alpha: 0.3),
          ),
          Expanded(child: _SplitHistory(controller, onOpenFile)),
          _SplitQueue(controller),
          _SplitComposer(controller),
        ],
      ),
    );
  }
}

class _SplitHeader extends StatelessWidget {
  const _SplitHeader(this.ctrl);

  final AgyController ctrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ctrl.conversationChanges,
    builder: (context, _) => _buildHeader(context),
  );

  Widget _buildHeader(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final cid = ctrl.splitCascadeId;
    final conv = ctrl.conversations
        .where((c) => c.cascadeId == cid)
        .firstOrNull;
    final sideEntry = ctrl.sideQuestions
        .where((e) => e.cascadeId == cid)
        .firstOrNull;
    final title = ctrl.splitIsSideQuestion
        ? (sideEntry != null && sideEntry.title != 'Side Question'
              ? sideEntry.title
              : 'Side Question (/btw)')
        : (conv?.title ?? 'Split View');

    return Padding(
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
              style: textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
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
    );
  }
}

class _SplitHistory extends StatelessWidget {
  const _SplitHistory(this.ctrl, this.onOpenFile);

  final AgyController ctrl;
  final ValueChanged<String> onOpenFile;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ctrl.conversationChanges,
      ctrl.settingsChanges,
    ]),
    builder: (context, _) => _buildHistory(context),
  );

  Widget _buildHistory(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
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
            isActiveTurn:
                ctrl.splitIsRunning && workBuf.any((w) => w.isRunning),
            focusTitle: activeFocus,
            onOpenFile: onOpenFile,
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
      final isReply =
          s.kind == ChatStepKind.plannerResponse &&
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
            onOpenFile: onOpenFile,
          ),
        );
      } else {
        workBuf.add(s);
      }
    }
    flushWork();

    return items.isEmpty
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
          );
  }
}

class _SplitQueue extends StatelessWidget {
  const _SplitQueue(this.ctrl);

  final AgyController ctrl;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ctrl.conversationChanges,
    builder: (context, _) => ctrl.splitQueuedMessages.isEmpty
        ? const SizedBox.shrink()
        : ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 100),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final message in ctrl.splitQueuedMessages)
                  _buildQueuedMessage(context, ctrl, message),
              ],
            ),
          ),
  );

  Widget _buildQueuedMessage(
    BuildContext context,
    AgyController ctrl,
    QueuedChatMessage message,
  ) {
    final error = message.error;
    final style = Theme.of(context).textTheme.bodySmall;
    final status = error == null
        ? (message.sending ? 'Sending…' : 'Queued')
        : 'Send failed';
    return ListTile(
      key: ObjectKey(message),
      dense: true,
      title: Text(status, style: style),
      subtitle: Tooltip(
        message: error ?? status,
        child: Text(message.text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (error != null && !message.sending && !message.editing)
            IconButton(
              tooltip: 'Retry sending',
              onPressed: () => ctrl.retryQueuedMessage(message),
              icon: const Icon(Icons.refresh_rounded, size: 16),
            ),
          if (!message.sending && !message.editing)
            IconButton(
              tooltip: 'Dismiss message',
              onPressed: () => ctrl.dismissQueuedMessage(message),
              icon: const Icon(Icons.close_rounded, size: 16),
            ),
        ],
      ),
    );
  }
}

class _SplitComposer extends StatefulWidget {
  const _SplitComposer(this.controller);

  final AgyController controller;

  @override
  State<_SplitComposer> createState() => _SplitComposerState();
}

class _SplitComposerState extends State<_SplitComposer> {
  final TextEditingController _inputCtrl = TextEditingController();
  late final FocusNode _inputFocusNode;
  bool _hasInput = false;
  String? _cascadeId;
  bool _syncingDraft = false;

  @override
  void initState() {
    super.initState();
    _inputFocusNode = FocusNode(onKeyEvent: _handleKeyEvent);
    _inputCtrl.addListener(_onInputChanged);
    _listenToDraft(widget.controller);
    _syncDraft();
  }

  @override
  void didUpdateWidget(covariant _SplitComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    _stopListeningToDraft(oldWidget.controller);
    _listenToDraft(widget.controller);
    _syncDraft();
  }

  void _listenToDraft(AgyController ctrl) {
    ctrl.conversationChanges.addListener(_syncDraft);
    ctrl.draftChanges.addListener(_syncDraft);
  }

  void _stopListeningToDraft(AgyController ctrl) {
    ctrl.conversationChanges.removeListener(_syncDraft);
    ctrl.draftChanges.removeListener(_syncDraft);
  }

  void _syncDraft() {
    final ctrl = widget.controller;
    final id = ctrl.splitCascadeId;
    final changedConversation = id != _cascadeId;
    _cascadeId = id;
    final text = id == null ? '' : ctrl.getDraftText(id, split: true);
    if (text == _inputCtrl.text) return;
    final selection = _inputCtrl.selection;
    final keepSelection =
        !changedConversation &&
        text.startsWith(_inputCtrl.text) &&
        selection.isValid &&
        selection.end <= text.length;
    _syncingDraft = true;
    try {
      _inputCtrl.value = TextEditingValue(
        text: text,
        selection: keepSelection
            ? selection
            : TextSelection.collapsed(offset: text.length),
      );
    } finally {
      _syncingDraft = false;
    }
  }

  void _onInputChanged() {
    final ctrl = widget.controller;
    final id = _cascadeId;
    if (!_syncingDraft && id != null && id == ctrl.splitCascadeId) {
      ctrl.setDraftText(id, _inputCtrl.text, split: true);
    }
    final hasInput = _inputCtrl.text.trim().isNotEmpty;
    if (hasInput != _hasInput) setState(() => _hasInput = hasInput);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (!isChatSendKey(
      event,
      widget.controller.settings.sendKeyMode,
      value: _inputCtrl.value,
    )) {
      return KeyEventResult.ignored;
    }
    _send();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _stopListeningToDraft(widget.controller);
    _inputCtrl.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _send() {
    final ctrl = widget.controller;
    final id = _cascadeId;
    final text = _inputCtrl.text.trim();
    if (id == null ||
        id != ctrl.splitCascadeId ||
        text.isEmpty ||
        !ctrl.serverStatus.isRunning) {
      return;
    }
    ctrl.clearDraft(id, split: true);
    ctrl.sendSplitMessage(text);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge([
        ctrl.conversationChanges,
        ctrl.settingsChanges,
        ctrl.serverChanges,
      ]),
      builder: (context, _) => _buildComposer(context, ctrl),
    );
  }

  Widget _buildComposer(BuildContext context, AgyController ctrl) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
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
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Align(
                        alignment: Alignment.centerLeft,
                        child: ModelPickerButton(
                          compact: constraints.maxWidth < 320,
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
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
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
    );
  }
}
