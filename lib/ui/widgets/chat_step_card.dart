import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import 'markdown_view.dart';

/// Borderless Material 3 Expressive step rendering where shape and surface tone
/// define hierarchy instead of 1px outlines.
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
      _ => _buildToolPill(context, step),
    };
  }

  Widget _buildUserBubble(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(24),
            topRight: Radius.circular(8),
            bottomLeft: Radius.circular(24),
            bottomRight: Radius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            child: SelectableText(
              step.text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurface,
                    height: 1.5,
                  ),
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
          Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: scheme.surfaceContainerLow,
              borderRadius: ExpressiveShape.radius(
                _thinkingExpanded ? ExpressiveShape.large : ExpressiveShape.full,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => setState(() => _thinkingExpanded = !_thinkingExpanded),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: _thinkingExpanded ? 12 : 7,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: _thinkingExpanded ? MainAxisSize.max : MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.psychology_alt_rounded,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            step.isRunning ? 'Thinking…' : 'Thought process',
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          if (_thinkingExpanded) const Spacer() else const SizedBox(width: 6),
                          Icon(
                            _thinkingExpanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 16,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                      if (_thinkingExpanded) ...[
                        const SizedBox(height: 10),
                        SelectableText(
                          step.thinking,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (hasText) const SizedBox(height: 12),
        ],
        if (hasText)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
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
    return ExpressiveCard(
      color: scheme.surfaceContainerLow,
      corner: ExpressiveShape.large,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExpressiveIconBadge(
                icon: Icons.campaign_rounded,
                size: 28,
                iconSize: 16,
                accent: ExpressiveAccent.primary,
              ),
              const SizedBox(width: 10),
              Text(
                step.title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
          if (step.text.isNotEmpty) ...[
            const SizedBox(height: 10),
            AgyMarkdownView(
              data: step.text,
              codeFontSize: widget.codeFontSize,
            ),
          ],
          if (step.fileUri != null && widget.onOpenFile != null) ...[
            const SizedBox(height: 10),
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
    return ExpressiveCard(
      color: scheme.surfaceContainerLow,
      corner: ExpressiveShape.large,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          ExpressiveIconBadge(
            icon: Icons.checklist_rounded,
            size: 32,
            iconSize: 18,
            accent: ExpressiveAccent.secondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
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
    return ExpressiveNotice(
      color: scheme.error,
      icon: Icons.error_outline_rounded,
      text: step.text,
    );
  }

  Widget _buildToolPill(BuildContext context, ChatStep step) {
    final scheme = Theme.of(context).colorScheme;
    final icon = switch (step.kind) {
      ChatStepKind.runCommand => Icons.terminal_rounded,
      ChatStepKind.viewFile => Icons.visibility_outlined,
      ChatStepKind.codeAction => Icons.edit_note_rounded,
      ChatStepKind.mcpTool => Icons.extension_rounded,
      ChatStepKind.search => Icons.search_rounded,
      _ => Icons.handyman_outlined,
    };

    final hasBody = step.codeOrOutput.trim().isNotEmpty ||
        (step.kind == ChatStepKind.runCommand && step.text.isNotEmpty);

    return Material(
      color: step.waitingForInteraction
          ? scheme.primaryContainer.withValues(alpha: 0.45)
          : scheme.surfaceContainerLow,
      borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: hasBody
                ? () => setState(() => _detailsExpanded = !_detailsExpanded)
                : (step.fileUri != null && widget.onOpenFile != null
                    ? () => widget.onOpenFile!(step.fileUri!)
                    : null),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  if (step.isRunning)
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: scheme.primary,
                      ),
                    )
                  else
                    Icon(icon, size: 17, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text(
                    step.title,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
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
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        step.subtitle,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                      ),
                    ),
                  ],
                  if (step.exitCode != null) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: step.exitCode == 0
                            ? scheme.tertiaryContainer
                            : scheme.errorContainer,
                        borderRadius: BorderRadius.circular(999),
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
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (_detailsExpanded && hasBody)
            Container(
              color: scheme.surfaceContainer,
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                step.codeOrOutput.isNotEmpty ? step.codeOrOutput : step.text,
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: widget.codeFontSize - 0.5,
                  height: 1.45,
                  color: scheme.onSurface,
                ),
              ),
            ),
          if (step.waitingForInteraction)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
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
          Icon(Icons.verified_user_outlined, size: 16, color: scheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Action requires approval',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          TextButton(
            onPressed: widget.onRejectInteraction,
            child: const Text('Deny'),
          ),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: widget.onApproveInteraction,
            child: const Text('Allow'),
          ),
        ],
      ),
    );
  }
}
