import 'dart:math' as math;

import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';

/// Antigravity 2.0 grouped model picker bound to its trigger button via
/// [OverlayPortal] + [CompositedTransformTarget]/[CompositedTransformFollower]
/// so resizing or maximizing the window keeps the popover anchored to the button.
/// Hovering or tapping `View Usage >` opens the Usage flyout side-by-side.
class ModelPickerButton extends StatefulWidget {
  const ModelPickerButton({
    super.key,
    required this.models,
    required this.selected,
    required this.quotaGroups,
    this.planName = '',
    required this.onSelected,
  });

  final List<ModelOption> models;
  final ModelOption? selected;
  final List<QuotaSummaryGroup> quotaGroups;
  final String planName;
  final ValueChanged<ModelOption> onSelected;

  @override
  State<ModelPickerButton> createState() => _ModelPickerButtonState();
}

class _ModelPickerButtonState extends State<ModelPickerButton> {
  final LayerLink _layerLink = LayerLink();
  final OverlayPortalController _portalCtrl = OverlayPortalController();

  String? _expandedFamily;
  bool _usageFlyoutOpen = false;

  void _togglePopover() {
    if (widget.models.isEmpty) return;
    if (_portalCtrl.isShowing) {
      _closePopover();
    } else {
      setState(() {
        _expandedFamily = widget.selected?.familyName;
        _usageFlyoutOpen = false;
      });
      _portalCtrl.show();
    }
  }

  void _closePopover() {
    if (_portalCtrl.isShowing) {
      _portalCtrl.hide();
    }
    if (_usageFlyoutOpen) {
      setState(() => _usageFlyoutOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sel = widget.selected;
    final family = sel?.familyName ?? 'Loading models…';
    final variant = sel?.variantLabel ?? '';

    return OverlayPortal(
      controller: _portalCtrl,
      overlayChildBuilder: (overlayCtx) => _buildOverlay(overlayCtx),
      child: CompositedTransformTarget(
        link: _layerLink,
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(999),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.models.isEmpty ? null : _togglePopover,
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
                    _portalCtrl.isShowing
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext context) {
    final groups = ModelFamilyGroup.fromModels(widget.models);

    return Stack(
      children: [
        // Dismiss barrier
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _closePopover,
          ),
        ),
        // Popover + side Usage flyout locked to the trigger button via LayerLink
        CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.topLeft,
          followerAnchor: Alignment.bottomLeft,
          offset: const Offset(0, -10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _buildModelMenuCard(context, groups),
              if (_usageFlyoutOpen) ...[
                const SizedBox(width: 10),
                _buildUsageFlyoutCard(context, groups),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModelMenuCard(
    BuildContext context,
    List<ModelFamilyGroup> groups,
  ) {
    final scheme = Theme.of(context).colorScheme;
    const width = 356.0;

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: 460,
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 12,
        shadowColor: Colors.black.withValues(alpha: 0.4),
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
                    for (final g in groups) _buildFamilyRow(context, g),
                  ],
                ),
              ),
            ),
            // View Usage flyout trigger (hover or tap opens side card)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: MouseRegion(
                onEnter: (_) => setState(() => _usageFlyoutOpen = true),
                child: Material(
                  color: _usageFlyoutOpen
                      ? scheme.secondaryContainer
                      : scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => _usageFlyoutOpen = !_usageFlyoutOpen),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        children: [
                          Icon(
                            Icons.speed_rounded,
                            size: 17,
                            color: _usageFlyoutOpen
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'View Usage',
                              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: _usageFlyoutOpen
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurface,
                                  ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: _usageFlyoutOpen
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.planName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  widget.planName,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFamilyRow(BuildContext context, ModelFamilyGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final isSelectedFamily = widget.selected?.familyName == group.familyName;
    final isExpanded = _expandedFamily == group.familyName && group.variants.length > 1;
    final activeVariant = isSelectedFamily ? widget.selected! : group.defaultVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: isSelectedFamily
            ? scheme.secondaryContainer.withValues(alpha: 0.72)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () {
                if (group.variants.length <= 1) {
                  _closePopover();
                  widget.onSelected(group.variants.first);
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
                                color: scheme.tertiaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                group.tagTitle,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: scheme.onTertiaryContainer,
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
                      Icon(Icons.check_rounded, size: 16, color: scheme.primary),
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
                        onTap: v.disabled
                            ? null
                            : () {
                                _closePopover();
                                widget.onSelected(v);
                              },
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

  /// Side-by-side Usage flyout panel matching Antigravity 2.0 (Weekly + 5h limits
  /// with color-coded progress rings per quota group).
  Widget _buildUsageFlyoutCard(
    BuildContext context,
    List<ModelFamilyGroup> fallbackGroups,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final quotaGroups = widget.quotaGroups;

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: 300,
        maxWidth: 320,
        maxHeight: 420,
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 12,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        borderRadius: ExpressiveShape.radius(ExpressiveShape.extraLarge),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Usage',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 12),
              if (quotaGroups.isNotEmpty)
                for (var i = 0; i < quotaGroups.length; i++) ...[
                  if (i > 0) const SizedBox(height: 16),
                  Text(
                    quotaGroups[i].displayName,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 10),
                  for (var bi = 0; bi < quotaGroups[i].buckets.length; bi++) ...[
                    if (bi > 0) const SizedBox(height: 12),
                    _quotaBucketRow(context, quotaGroups[i].buckets[bi]),
                  ],
                ]
              else
                for (final g in fallbackGroups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _fallbackQuotaRow(context, g),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quotaBucketRow(BuildContext context, QuotaBucketInfo bucket) {
    final scheme = Theme.of(context).colorScheme;
    final pct = (bucket.remainingFraction * 100).round().clamp(0, 100);
    final ringColor = _quotaColor(context, bucket.remainingFraction);
    final resetLabel = bucket.resetRelativeLabel;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                bucket.shortWindowLabel,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
              ),
              if (resetLabel.isNotEmpty)
                Text(
                  resetLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          '$pct% left',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: bucket.remainingFraction < 0.15
                    ? ringColor
                    : scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            value: bucket.remainingFraction.clamp(0.0, 1.0),
            strokeWidth: 2.4,
            backgroundColor: scheme.surfaceContainerHighest,
            color: ringColor,
          ),
        ),
      ],
    );
  }

  Widget _fallbackQuotaRow(BuildContext context, ModelFamilyGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final frac = group.quotaRemainingFraction ?? 1.0;
    final pct = (frac * 100).round().clamp(0, 100);
    final ringColor = _quotaColor(context, frac);

    return Row(
      children: [
        Expanded(
          child: Text(
            group.familyName,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        Text(
          '$pct% left',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 15,
          height: 15,
          child: CircularProgressIndicator(
            value: frac.clamp(0.0, 1.0),
            strokeWidth: 2.2,
            backgroundColor: scheme.surfaceContainerHighest,
            color: ringColor,
          ),
        ),
      ],
    );
  }

  Color _quotaColor(BuildContext context, double fraction) {
    if (fraction < 0.12) return Theme.of(context).colorScheme.error;
    if (fraction < 0.30) return AppTheme.orange(context);
    return AppTheme.green(context);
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
