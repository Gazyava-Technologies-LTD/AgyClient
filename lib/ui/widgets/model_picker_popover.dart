import 'dart:async';
import 'dart:math' as math;

import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models.dart';
import 'popover_motion.dart';

/// Antigravity 2.0 grouped model picker bound to its trigger button via
/// [OverlayPortal] so it stays in the window when the trigger moves.
/// Hovering or tapping `View Usage >` opens the Usage flyout side-by-side.
class ModelPickerButton extends StatefulWidget {
  const ModelPickerButton({
    super.key,
    this.compact = false,
    required this.models,
    required this.selected,
    required this.quotaGroups,
    this.planName = '',
    required this.onSelected,
    this.onRefreshQuota,
    this.refreshingQuota = false,
  });

  final List<ModelOption> models;
  final ModelOption? selected;
  final List<QuotaSummaryGroup> quotaGroups;
  final String planName;
  final ValueChanged<ModelOption> onSelected;
  final VoidCallback? onRefreshQuota;
  final bool refreshingQuota;

  final bool compact;

  @override
  State<ModelPickerButton> createState() => _ModelPickerButtonState();
}

class _ModelPickerButtonState extends State<ModelPickerButton> {
  final OverlayPortalController _portalCtrl = OverlayPortalController();

  String? _expandedFamily;
  bool _usageFlyoutOpen = false;
  bool _hoveringUsageTrigger = false;
  bool _hoveringUsageCard = false;
  Timer? _usageHideTimer;
  DateTime? _lastQuotaRefreshAt;

  @override
  void dispose() {
    _usageHideTimer?.cancel();
    super.dispose();
  }

  void _triggerUsageRefreshIfStale() {
    final cb = widget.onRefreshQuota;
    if (cb == null) return;
    final now = DateTime.now();
    if (_lastQuotaRefreshAt != null &&
        now.difference(_lastQuotaRefreshAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastQuotaRefreshAt = now;
    cb();
  }

  void _openUsageFlyout({bool refresh = false}) {
    _usageHideTimer?.cancel();
    if (refresh) {
      _triggerUsageRefreshIfStale();
    }
    if (!_usageFlyoutOpen) {
      setState(() => _usageFlyoutOpen = true);
    }
  }

  void _scheduleCloseUsageFlyout() {
    _usageHideTimer?.cancel();
    _usageHideTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      if (!_hoveringUsageTrigger && !_hoveringUsageCard && _usageFlyoutOpen) {
        setState(() => _usageFlyoutOpen = false);
      }
    });
  }

  void _closeUsageFlyoutNow() {
    _usageHideTimer?.cancel();
    _hoveringUsageTrigger = false;
    _hoveringUsageCard = false;
    if (_usageFlyoutOpen) {
      setState(() => _usageFlyoutOpen = false);
    }
  }

  void _togglePopover() {
    if (widget.models.isEmpty && !_portalCtrl.isShowing) return;
    if (_portalCtrl.isShowing) {
      _closePopover();
    } else {
      _usageHideTimer?.cancel();
      setState(() {
        _expandedFamily = widget.selected?.familyName;
        _usageFlyoutOpen = false;
        _hoveringUsageTrigger = false;
        _hoveringUsageCard = false;
      });
      _portalCtrl.show();
    }
  }

  void _closePopover() {
    _usageHideTimer?.cancel();
    _hoveringUsageTrigger = false;
    _hoveringUsageCard = false;
    final wasShowing = _portalCtrl.isShowing;
    if (wasShowing) {
      _portalCtrl.hide();
    }
    if (_usageFlyoutOpen || wasShowing) {
      setState(() => _usageFlyoutOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sel = widget.selected;
    final family = sel?.familyName ?? 'Loading models…';
    final variant = sel?.variantLabel ?? '';

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: _portalCtrl,
      overlayChildBuilder: (context, layoutInfo) => PopoverFocus(
        onDismiss: _closePopover,
        child: _buildOverlay(context, layoutInfo),
      ),
      child: Material(
        color: _portalCtrl.isShowing
            ? scheme.surfaceContainerHigh
            : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: (widget.models.isEmpty && !_portalCtrl.isShowing)
              ? null
              : _togglePopover,
          child: widget.compact
              ? Tooltip(
                  message: sel?.label ?? family,
                  child: SizedBox.square(
                    dimension: 32,
                    child: Center(
                      child: sel == null
                          ? Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: scheme.primary,
                            )
                          : ModelProviderGlyph(
                              familyName: sel.familyName,
                              provider: sel.provider,
                              size: 16,
                            ),
                    ),
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (sel != null) ...[
                        ModelProviderGlyph(
                          familyName: sel.familyName,
                          provider: sel.provider,
                          size: 16,
                        ),
                        const SizedBox(width: 7),
                      ] else ...[
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 15,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            family,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                          ),
                        ),
                      ),
                      if (variant.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 76),
                          child: Text(
                            variant,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                      const SizedBox(width: 2),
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
    );
  }

  Widget _buildOverlay(
    BuildContext context,
    OverlayChildLayoutInfo layoutInfo,
  ) {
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
        AnchoredPopover(
          layoutInfo: layoutInfo,
          child: LayoutBuilder(
            builder: (context, constraints) {
              const idealMenuWidth = 294.0;
              final availableWidth = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 554.0;
              final menuWidth = _usageFlyoutOpen
                  ? math.min(idealMenuWidth, availableWidth * 0.52)
                  : math.min(idealMenuWidth, availableWidth);
              return Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  PopoverMotion(
                    alignment: Alignment.bottomLeft,
                    child: _buildModelMenuCard(
                      context,
                      groups,
                      width: menuWidth,
                    ),
                  ),
                  Flexible(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 170),
                      switchInCurve: ExpressiveMotion.emphasizedDecelerate,
                      switchOutCurve: ExpressiveMotion.emphasizedAccelerate,
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.95, end: 1.0).animate(anim),
                          alignment: Alignment.bottomLeft,
                          child: child,
                        ),
                      ),
                      child: _usageFlyoutOpen
                          ? MouseRegion(
                              key: const ValueKey('usage_flyout'),
                              onEnter: (_) {
                                _hoveringUsageCard = true;
                                _openUsageFlyout();
                              },
                              onExit: (_) {
                                _hoveringUsageCard = false;
                                _scheduleCloseUsageFlyout();
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: _buildUsageFlyoutCard(context, groups),
                              ),
                            )
                          : const SizedBox.shrink(key: ValueKey('usage_empty')),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildModelMenuCard(
    BuildContext context,
    List<ModelFamilyGroup> groups, {
    double width = 294.0,
  }) {
    final scheme = Theme.of(context).colorScheme;

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: 410,
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: 0.36),
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 4),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      'Model',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                          ),
                    ),
                  ),
                  const Spacer(),
                  if (widget.onRefreshQuota != null)
                    Tooltip(
                      message: 'Refresh models & quota',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: widget.onRefreshQuota,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            Icons.refresh_rounded,
                            size: 14,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final g in groups) _buildFamilyRow(context, g),
                  ],
                ),
              ),
            ),
            // View Usage flyout trigger (hover opens side card, leave closes it)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 3, 6, 6),
              child: MouseRegion(
                onEnter: (_) {
                  _hoveringUsageTrigger = true;
                  _openUsageFlyout(refresh: true);
                },
                onExit: (_) {
                  _hoveringUsageTrigger = false;
                  _scheduleCloseUsageFlyout();
                },
                child: Material(
                  color: _usageFlyoutOpen
                      ? scheme.secondaryContainer
                      : scheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      if (_usageFlyoutOpen) {
                        _closeUsageFlyoutNow();
                      } else {
                        _openUsageFlyout(refresh: true);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7.5),
                      child: Row(
                        children: [
                          Icon(
                            Icons.speed_rounded,
                            size: 15,
                            color: _usageFlyoutOpen
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'View Usage',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: _usageFlyoutOpen
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurface,
                                  ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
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
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                child: Text(
                  widget.planName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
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

    return MouseRegion(
      onEnter: (_) {
        if (_usageFlyoutOpen && !_hoveringUsageCard) {
          _closeUsageFlyoutNow();
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: isSelectedFamily
              ? scheme.secondaryContainer.withValues(alpha: 0.72)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 20,
                        child: Center(
                          child: ModelProviderGlyph(
                            familyName: group.familyName,
                            provider: group.provider,
                            size: 16.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 5,
                          runSpacing: 2,
                          children: [
                            Text(
                              group.familyName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: isSelectedFamily
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelectedFamily
                                        ? scheme.onSecondaryContainer
                                        : scheme.onSurface,
                                  ),
                            ),
                            if (activeVariant.variantLabel.isNotEmpty)
                              Text(
                                activeVariant.variantLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      fontSize: 11.5,
                                      color: scheme.onSurfaceVariant,
                                    ),
                              ),
                            if (group.tagTitle.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  group.tagTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                ),
                              ),
                            if (group.description.isNotEmpty)
                              Tooltip(
                                message: group.description,
                                child: Icon(
                                  Icons.info_outline_rounded,
                                  size: 12.5,
                                  color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (isSelectedFamily) ...[
                        Icon(Icons.check_rounded, size: 15, color: scheme.primary),
                        const SizedBox(width: 3),
                      ],
                      if (group.variants.length > 1)
                        AnimatedRotation(
                          turns: isExpanded ? 0.25 : 0.0,
                          duration: ExpressiveMotion.durationFast,
                          curve: ExpressiveMotion.emphasizedDecelerate,
                          child: Icon(
                            Icons.chevron_right_rounded,
                            size: 15,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: ExpressiveMotion.durationFast,
                curve: ExpressiveMotion.emphasizedDecelerate,
                alignment: Alignment.topCenter,
                child: isExpanded
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(34, 0, 10, 8),
                        child: Wrap(
                          spacing: 5,
                          runSpacing: 5,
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
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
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
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.onPrimary : scheme.onSurface,
                ),
          ),
        ),
      ),
    );
  }

  /// Compact side-by-side Usage flyout matching Antigravity 2.0 proportions.
  Widget _buildUsageFlyoutCard(
    BuildContext context,
    List<ModelFamilyGroup> fallbackGroups,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final quotaGroups = widget.quotaGroups;

    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: 238,
        maxWidth: 252,
        maxHeight: 340,
      ),
      child: Material(
        color: scheme.surfaceContainerHigh,
        elevation: 10,
        shadowColor: Colors.black.withValues(alpha: 0.36),
        borderRadius: ExpressiveShape.radius(ExpressiveShape.large),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(13),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      'Usage',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                          ),
                    ),
                  ),
                  const Spacer(),
                  if (widget.refreshingQuota)
                    SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.7,
                        color: scheme.primary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (quotaGroups.isNotEmpty)
                for (var i = 0; i < quotaGroups.length; i++) ...[
                  if (i > 0) const SizedBox(height: 11),
                  Text(
                    quotaGroups[i].displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  for (var bi = 0; bi < quotaGroups[i].buckets.length; bi++) ...[
                    if (bi > 0) const SizedBox(height: 7),
                    _quotaBucketRow(context, quotaGroups[i].buckets[bi]),
                  ],
                ]
              else
                for (final g in fallbackGroups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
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

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxTrailing = constraints.maxWidth.isFinite
            ? math.max(0.0, constraints.maxWidth - 44.0)
            : double.infinity;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bucket.shortWindowLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w500,
                        ),
                  ),
                  if (resetLabel.isNotEmpty)
                    Text(
                      resetLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxTrailing),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '$pct% left',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: bucket.remainingFraction < 0.15
                                ? ringColor
                                : scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                    const SizedBox(width: 7),
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        value: bucket.remainingFraction.clamp(0.0, 1.0),
                        strokeWidth: 2.0,
                        backgroundColor: scheme.surfaceContainerHighest,
                        color: ringColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _fallbackQuotaRow(BuildContext context, ModelFamilyGroup group) {
    final scheme = Theme.of(context).colorScheme;
    final frac = group.quotaRemainingFraction ?? 1.0;
    final pct = (frac * 100).round().clamp(0, 100);
    final ringColor = _quotaColor(context, frac);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxTrailing = constraints.maxWidth.isFinite
            ? math.max(0.0, constraints.maxWidth - 44.0)
            : double.infinity;
        return Row(
          children: [
            Expanded(
              child: Text(
                group.familyName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxTrailing),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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
                ),
              ),
            ),
          ],
        );
      },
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
        size: Size.square(size * 0.94),
        painter: _ClaudeStarburstPainter(),
      );
    }
    if (lower.contains('gemini') || prov.contains('google')) {
      return CustomPaint(
        size: Size.square(size * 1.08),
        painter: _GeminiSparkPainter(),
      );
    }
    if (lower.contains('orchestrator')) {
      return Icon(
        Icons.hub_outlined,
        size: size * 0.96,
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
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final cy = h / 2;
    final r = w * 0.50;
    // Official Google Gemini 4-point sparkle geometry (4 tangent quarter-arcs:
    // cubic control offset = 0.5523 * r from tip, i.e. 0.4477 * r from center).
    final c = r * 0.4477;

    final path = Path()
      ..moveTo(cx, cy - r)
      ..cubicTo(cx, cy - c, cx + c, cy, cx + r, cy)
      ..cubicTo(cx + c, cy, cx, cy + c, cx, cy + r)
      ..cubicTo(cx, cy + c, cx - c, cy, cx - r, cy)
      ..cubicTo(cx - c, cy, cx, cy - c, cx, cy - r)
      ..close();

    canvas.save();
    canvas.clipPath(path);

    // Official Google Gemini 4-color palette:
    // Vibrant Google Blue core & right point, with smooth radial blooms for
    // Red (top), Yellow (left), and Green (bottom).
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..color = const Color(0xFF3186FF)
        ..isAntiAlias = true,
    );

    void drawBloom(Offset center, double radius, Color color, double solidStop) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [color, color, color.withValues(alpha: 0.0)],
          stops: [0.0, solidStop, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius))
        ..isAntiAlias = true;
      canvas.drawCircle(center, radius, paint);
    }

    // Bottom: Google Green
    drawBloom(Offset(cx, h), r * 0.98, const Color(0xFF34A853), 0.30);
    // Left: Google Yellow
    drawBloom(Offset(0, cy), r * 1.04, const Color(0xFFFBBC04), 0.32);
    // Top: Google Red
    drawBloom(Offset(cx, 0), r * 0.98, const Color(0xFFEA4335), 0.30);
    // Right & center-right: official Gemini Blue
    drawBloom(Offset(w, cy), r * 1.12, const Color(0xFF4285F4), 0.34);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ClaudeStarburstPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.46;
    const color = Color(0xFFD97757);
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width * 0.105
      ..strokeCap = StrokeCap.round;

    // 12 slightly varied rays + solid core matching official Claude sunburst weight
    const rays = 12;
    for (var i = 0; i < rays; i++) {
      final angle = (i * math.pi * 2) / rays - math.pi / 12;
      final len = i.isEven ? r : r * 0.84;
      final end = Offset(
        center.dx + math.cos(angle) * len,
        center.dy + math.sin(angle) * len,
      );
      canvas.drawLine(center, end, paint);
    }
    canvas.drawCircle(center, r * 0.28, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
