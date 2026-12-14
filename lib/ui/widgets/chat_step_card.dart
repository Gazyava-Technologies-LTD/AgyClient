import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import 'markdown_view.dart';

class ChatStepCard extends StatefulWidget {
  const ChatStepCard({
    super.key,
    required this.step,
    required this.showThinking,
    required this.codeFontSize,
    this.onOpenFile,
    this.onApproveInteraction,
    this.onRejectInteraction,
  });

  final ChatStep step;
  final bool showThinking;
  final double codeFontSize;
  final ValueChanged<String>? onOpenFile;
  final VoidCallback? onApproveInteraction;
  final VoidCallback? onRejectInteraction;

  @override
  State<ChatStepCard> createState() => _ChatStepCardState();
}

class _ChatStepCardState extends State<ChatStepCard> {
  bool _thinkingExpanded = false;
  bool _detailsExpanded = false;

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    return switch (step.kind) {
      ChatStepKind.userInput => _buildUserBubble(context, step),
      ChatStepKind.plannerResponse => _buildAssistantBlock(context, step),
      ChatStepKind.notifyUser => _buildNotifyCard(context, step),
      ChatStepKind.taskBoundary => _buildTaskBoundary(context, step),
      ChatStepKind.error => _buildErrorCard(context, step),
      _ => _buildToolRow(context, step),
    };
  }

  Widget _buildUserBubble(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: scheme.primaryContainer.withValues(alpha: 0.65),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(6),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(18),
            ),
            border: Border.all(
              color: scheme.primary.withValues(alpha: 0.22),
            ),
          ),
          child: SelectableText(
            step.text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onPrimaryContainer,
                  height: 1.45,
                ),
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantBlock(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    final hasThinking = widget.showThinking && step.thinking.trim().isNotEmpty;
    final hasText = step.text.trim().isNotEmpty;
    if (!hasThinking && !hasText && !step.waitingForInteraction) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasThinking) ...[
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _thinkingExpanded = !_thinkingExpanded),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.psychology_alt_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        step.isRunning ? 'Thinking...' : 'Thought process',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      const Spacer(),
                      Icon(
                        _thinkingExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                  if (_thinkingExpanded) ...[
                    const SizedBox(height: 8),
                    SelectableText(
                      step.thinking,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.45,
                          ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (hasText) const SizedBox(height: 10),
        ],
        if (hasText)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AgyMarkdownView(
              data: step.text,
              codeFontSize: widget.codeFontSize,
            ),
          ),
        if (step.waitingForInteraction) _buildInteractionBar(context, step),
      ],
    );
  }

  Widget _buildNotifyCard(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.campaign_rounded, size: 16, color: scheme.primary),
              const SizedBox(width: 8),
              Text(
                step.title,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
          if (step.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            AgyMarkdownView(
              data: step.text,
              codeFontSize: widget.codeFontSize,
            ),
          ],
          if (step.fileUri != null && widget.onOpenFile != null) ...[
            const SizedBox(height: 8),
            ActionChip(
              avatar: const Icon(Icons.description_outlined, size: 16),
              label: Text(step.subtitle),
              onPressed: () => widget.onOpenFile!(step.fileUri!),
            ),
          ],
          if (step.waitingForInteraction) _buildInteractionBar(context, step),
        ],
      ),
    );
  }

  Widget _buildTaskBoundary(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: [
          Icon(Icons.checklist_rounded, size: 18, color: scheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                if (step.subtitle.isNotEmpty)
                  Text(
                    step.subtitle,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              step.text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onErrorContainer,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolRow(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    final icon = switch (step.kind) {
      ChatStepKind.runCommand => Icons.terminal_rounded,
      ChatStepKind.viewFile => Icons.visibility_outlined,
      ChatStepKind.codeAction => Icons.edit_document,
      ChatStepKind.mcpTool => Icons.extension_rounded,
      ChatStepKind.search => Icons.search_rounded,
      _ => Icons.build_circle_outlined,
    };

    final hasBody = step.codeOrOutput.trim().isNotEmpty ||
        (step.kind == ChatStepKind.runCommand && step.text.isNotEmpty);

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: step.waitingForInteraction
              ? scheme.primary
              : scheme.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: hasBody
                ? () => setState(() => _detailsExpanded = !_detailsExpanded)
                : (step.fileUri != null && widget.onOpenFile != null
                    ? () => widget.onOpenFile!(step.fileUri!)
                    : null),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  if (step.isRunning)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    )
                  else
                    Icon(icon, size: 16, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Text(
                    step.title,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  if (step.text.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        step.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontFamily: 'Consolas',
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (step.subtitle.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      step.subtitle,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                  if (step.exitCode != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: step.exitCode == 0
                            ? scheme.tertiaryContainer
                            : scheme.errorContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'exit ${step.exitCode}',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: step.exitCode == 0
                                  ? scheme.onTertiaryContainer
                                  : scheme.onErrorContainer,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                    ),
                  ],
                  if (hasBody) ...[
                    const SizedBox(width: 4),
                    Icon(
                      _detailsExpanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_detailsExpanded && hasBody)
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(11)),
                border: Border(top: BorderSide(color: scheme.outlineVariant)),
              ),
              child: SelectableText(
                step.codeOrOutput.isNotEmpty ? step.codeOrOutput : step.text,
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: widget.codeFontSize - 0.5,
                  height: 1.4,
                  color: scheme.onSurface,
                ),
              ),
            ),
          if (step.waitingForInteraction)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: _buildInteractionBar(context, step),
            ),
        ],
      ),
    );
  }

  Widget _buildInteractionBar(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Icon(Icons.pending_actions_rounded, size: 16, color: scheme.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Waiting for confirmation',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          OutlinedButton(
            onPressed: widget.onRejectInteraction,
            child: const Text('Reject'),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: widget.onApproveInteraction,
            child: const Text('Allow'),
          ),
        ],
      ),
    );
  }
}
