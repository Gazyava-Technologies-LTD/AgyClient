import 'dart:math' as math;

import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';

/// Compact Antigravity 2.0 model selector pill that opens a grouped MD3 Expressive
/// popover (family rows with expandable effort tier pills + View Usage dialog).
class ModelPickerButton extends StatefulWidget {
  const ModelPickerButton({
    super.key,
    required this.models,
    required this.selected,
    required this.onSelected,
  });

  final List<ModelOption> models;
  final ModelOption? selected;
  final ValueChanged<ModelOption> onSelected;

  @override
  State<ModelPickerButton> createState() => _ModelPickerButtonState();
}

class _ModelPickerButtonState extends State<ModelPickerButton> {
  final GlobalKey _anchorKey = GlobalKey();

  void _openPopover() {
    if (widget.models.isEmpty) return;
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final origin = box.localToGlobal(Offset.zero);
    final size = box.size;
    final groups = ModelFamilyGroup.fromModels(widget.models);

    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss model picker',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 140),
      transitionBuilder: (context, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            alignment: Alignment.bottomLeft,
            child: child,
          ),
        );
      },
      pageBuilder: (dialogCtx, _, _) {
        return _PositionedModelPopover(
          anchorOrigin: origin,
          anchorSize: size,
          groups: groups,
          selected: widget.selected,
          onSelect: (opt) {
            Navigator.of(dialogCtx).pop();
            widget.onSelected(opt);
          },
          onViewUsage: () {
            Navigator.of(dialogCtx).pop();
            _showUsageDialog(context, groups);
          },
        );
      },
    );
  }

  void _showUsageDialog(BuildContext context, List<ModelFamilyGroup> groups) {
    final scheme = Theme.of(context).colorScheme;
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const ExpressiveIconBadge(
                      icon: Icons.speed_rounded,
                      size: 36,
                      iconSize: 18,
                      accent: ExpressiveAccent.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Model Usage & Quotas',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Flexible(
                  child: SingleChildScrollView(
                    child: ExpressiveGroup(
                      outerCorner: ExpressiveShape.large,
                      children: [
                        for (final g in groups)
                          ExpressiveGroupTile(
                            color: scheme.surfaceContainerLow,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    ModelProviderGlyph(
                                      familyName: g.familyName,
                                      provider: g.provider,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        g.familyName,
                                        style: Theme.of(ctx)
                                            .textTheme
                                            .labelLarge
                                            ?.copyWith(fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                    Text(
                                      g.quotaRemainingFraction != null
                                          ? '${(g.quotaRemainingFraction! * 100).round()}%'
                                          : '—',
                                      style: Theme.of(ctx)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(
                                            color: scheme.primary,
                                            fontWeight: FontWeight.w700,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ],
                                ),
                                if (g.quotaRemainingFraction != null) ...[
                                  const SizedBox(height: 8),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(999),
                                    child: LinearProgressIndicator(
                                      value: g.quotaRemainingFraction!.clamp(0.0, 1.0),
                                      minHeight: 6,
                                      backgroundColor: scheme.surfaceContainerHighest,
                                    ),
                                  ),
                                ],
                                if (g.quotaResetTime != null &&
                                    g.quotaResetTime!.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Resets: ${_formatReset(g.quotaResetTime!)}',
                                    style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatReset(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}.${dt.month.toString().padLeft(2, '0')} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sel = widget.selected;
    final family = sel?.familyName ?? 'Loading models…';
    final variant = sel?.variantLabel ?? '';

    return Material(
      key: _anchorKey,
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.models.isEmpty ? null : _openPopover,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sel != null) ...[
                ModelProviderGlyph(
                  familyName: sel.familyName,
                  provider: sel.provider,
                  size: 15,
                ),
                const SizedBox(width: 7),
              ] else ...[
                Icon(Icons.auto_awesome_rounded, size: 15, color: scheme.primary),
                const SizedBox(width: 6),
              ],
              Text(
                family,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
              ),
              if (variant.isNotEmpty) ...[
                const SizedBox(width: 5),
                Text(
                  variant,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
              const SizedBox(width: 3),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PositionedModelPopover extends StatefulWidget {
  const _PositionedModelPopover({
    required this.anchorOrigin,
    required this.anchorSize,
    required this.groups,
    required this.selected,
    required this.onSelect,
    required this.onViewUsage,
  });

  final Offset anchorOrigin;
  final Size anchorSize;
  final List<ModelFamilyGroup> groups;
  final ModelOption? selected;
  final ValueChanged<ModelOption> onSelect;
  final VoidCallback onViewUsage;

  @override
  State<_PositionedModelPopover> createState() => _PositionedModelPopoverState();
}

class _PositionedModelPopoverState extends State<_PositionedModelPopover> {
  String? _expandedFamily;

  @override
  void initState() {
    super.initState();
    _expandedFamily = widget.selected?.familyName;
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final scheme = Theme.of(context).colorScheme;
    const popoverWidth = 368.0;
    final left = widget.anchorOrigin.dx
        .clamp(12.0, math.max(12.0, screen.width - popoverWidth - 12.0))
        .toDouble();
    final spaceAbove = widget.anchorOrigin.dy - 16;
    final spaceBelow = screen.height - (widget.anchorOrigin.dy + widget.anchorSize.height) - 16;
    final openAbove = spaceAbove > spaceBelow && spaceAbove > 240;

    return Stack(
      children: [
        Positioned(
          left: left,
          top: openAbove ? null : widget.anchorOrigin.dy + widget.anchorSize.height + 8,
          bottom: openAbove ? screen.height - widget.anchorOrigin.dy + 8 : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: popoverWidth,
              minWidth: popoverWidth,
              maxHeight: math
                  .min(480.0, math.max(spaceAbove, spaceBelow).clamp(220.0, 480.0))
                  .toDouble(),
            ),
            child: Material(
              color: scheme.surfaceContainerHigh,
              elevation: 10,
              shadowColor: Colors.black.withValues(alpha: 0.35),
              borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                    child: Text(
                      'Model',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final group in widget.groups)
                            _buildFamilyRow(context, group),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Material(
                      color: scheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(16),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.onViewUsage,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.speed_rounded,
                                size: 17,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'View Usage',
                                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                        fontWeight: FontWeight.w500,
                                      ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFamilyRow(BuildContext context, ModelFamilyGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final isSelectedFamily = widget.selected?.familyName == group.familyName;
    final isExpanded = _expandedFamily == group.familyName && group.variants.length > 1;
    final activeVariant =
        isSelectedFamily ? widget.selected! : group.defaultVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: isSelectedFamily
            ? scheme.secondaryContainer.withValues(alpha: 0.65)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () {
                if (group.variants.length <= 1) {
                  widget.onSelect(group.variants.first);
                } else {
                  setState(() {
                    _expandedFamily =
                        _expandedFamily == group.familyName ? null : group.familyName;
                  });
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    SizedBox(
                      width: 20,
                      child: Center(
                        child: ModelProviderGlyph(
                          familyName: group.familyName,
                          provider: group.provider,
                          size: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              group.familyName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontWeight: isSelectedFamily
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelectedFamily
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurface,
                                  ),
                            ),
                          ),
                          if (activeVariant.variantLabel.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              activeVariant.variantLabel,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                          if (group.tagTitle.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                group.tagTitle,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: scheme.onSurface,
                                    ),
                              ),
                            ),
                          ],
                          if (group.description.isNotEmpty) ...[
                            const SizedBox(width: 5),
                            Tooltip(
                              message: group.description,
                              child: Icon(
                                Icons.info_outline_rounded,
                                size: 14,
                                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (isSelectedFamily) ...[
                      Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (group.variants.length > 1)
                      Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.chevron_right_rounded,
                        size: 17,
                        color: scheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ),
            ),
            if (isExpanded)
              Padding(
                padding: const EdgeInsets.fromLTRB(40, 0, 12, 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final v in group.variants)
                      _effortPill(
                        context,
                        option: v,
                        selected: widget.selected?.id == v.id,
                        onTap: v.disabled ? null : () => widget.onSelect(v),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _effortPill(
    BuildContext context, {
    required ModelOption option,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final label = option.variantLabel.isNotEmpty ? option.variantLabel : option.label;
    return Material(
      color: selected ? scheme.primary : scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.onPrimary : scheme.onSurface,
                ),
          ),
        ),
      ),
    );
  }
}

/// Custom vector provider glyphs matching Antigravity 2.0 (Gemini 4-point star,
/// Claude terracotta starburst, Orchestrator icon).
class ModelProviderGlyph extends StatelessWidget {
  const ModelProviderGlyph({
    super.key,
    required this.familyName,
    required this.provider,
    this.size = 16,
  });

  final String familyName;
  final String provider;
  final double size;

  @override
  Widget build(BuildContext context) {
    final lower = familyName.toLowerCase();
    final prov = provider.toLowerCase();

    if (lower.contains('claude') || prov.contains('anthropic')) {
      return CustomPaint(
        size: Size.square(size),
        painter: _ClaudeStarburstPainter(),
      );
    }
    if (lower.contains('gemini') || prov.contains('google')) {
      return CustomPaint(
        size: Size.square(size),
        painter: _GeminiSparkPainter(),
      );
    }
    if (lower.contains('orchestrator')) {
      return Icon(
        Icons.hub_outlined,
        size: size,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }
    return Icon(
      Icons.auto_awesome_rounded,
      size: size,
      color: Theme.of(context).colorScheme.primary,
    );
  }
}

class _GeminiSparkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.48;
    final path = Path()
      ..moveTo(cx, cy - r)
      ..quadraticBezierTo(cx, cy, cx + r, cy)
      ..quadraticBezierTo(cx, cy, cx, cy + r)
      ..quadraticBezierTo(cx, cy, cx - r, cy)
      ..quadraticBezierTo(cx, cy, cx, cy - r)
      ..close();

    final paint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFEA4335),
          Color(0xFFFBBC05),
          Color(0xFF34A853),
          Color(0xFF4285F4),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ClaudeStarburstPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.46;
    final paint = Paint()
      ..color = const Color(0xFFD97757)
      ..strokeWidth = size.width * 0.11
      ..strokeCap = StrokeCap.round;

    const rays = 10;
    for (var i = 0; i < rays; i++) {
      final angle = (i * math.pi * 2) / rays;
      final end = Offset(
        center.dx + math.cos(angle) * r,
        center.dy + math.sin(angle) * r,
      );
      canvas.drawLine(center, end, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
