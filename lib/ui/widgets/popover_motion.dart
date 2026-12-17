import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

/// Smooth Material 3 Expressive entrance animation (fade + subtle scale + slide)
/// for anchored overlay popovers and side flyouts.
class PopoverMotion extends StatelessWidget {
  const PopoverMotion({
    super.key,
    required this.child,
    this.alignment = Alignment.bottomLeft,
    this.slideOffset = const Offset(0, 8),
    this.duration = const Duration(milliseconds: 190),
  });

  final Widget child;
  final Alignment alignment;
  final Offset slideOffset;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: ExpressiveMotion.emphasizedDecelerate,
      builder: (context, t, inner) {
        final scale = 0.94 + (0.06 * t);
        final dx = slideOffset.dx * (1.0 - t);
        final dy = slideOffset.dy * (1.0 - t);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(dx, dy),
            child: Transform.scale(
              scale: scale,
              alignment: alignment,
              child: inner,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Positions an overlay menu relative to its trigger, within the overlay.
class AnchoredPopover extends StatelessWidget {
  const AnchoredPopover({
    super.key,
    required this.layoutInfo,
    required this.child,
    this.alignRight = false,
  });

  final OverlayChildLayoutInfo layoutInfo;
  final Widget child;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    final anchor = MatrixUtils.transformRect(
      layoutInfo.childPaintTransform,
      Offset.zero & layoutInfo.childSize,
    );
    return CustomSingleChildLayout(
      delegate: _PopoverPlacement(anchor, alignRight: alignRight),
      child: child,
    );
  }
}

class _PopoverPlacement extends SingleChildLayoutDelegate {
  const _PopoverPlacement(this.anchor, {required this.alignRight});

  static const _margin = 8.0;
  static const _gap = 10.0;

  final Rect anchor;
  final bool alignRight;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.deflate(const EdgeInsets.all(_margin)).loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = alignRight ? anchor.right - childSize.width : anchor.left;
    final above = anchor.top - _gap - childSize.height;
    final below = anchor.bottom + _gap;
    final top =
        above >= _margin || below + childSize.height > size.height - _margin
        ? above
        : below;
    return Offset(
      left.clamp(
        _margin,
        math.max(_margin, size.width - childSize.width - _margin),
      ),
      top.clamp(
        _margin,
        math.max(_margin, size.height - childSize.height - _margin),
      ),
    );
  }

  @override
  bool shouldRelayout(covariant _PopoverPlacement oldDelegate) =>
      anchor != oldDelegate.anchor || alignRight != oldDelegate.alignRight;
}

/// Portal children share the shell's shortcut ancestors. Keep focus and
/// keyboard navigation inside the menu until it closes.
class PopoverFocus extends StatefulWidget {
  const PopoverFocus({super.key, required this.onDismiss, required this.child});

  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<PopoverFocus> createState() => _PopoverFocusState();
}

class _PopoverFocusState extends State<PopoverFocus> {
  final _scope = FocusScopeNode(debugLabel: 'Popover');
  final _shortcuts = ShortcutManager(
    shortcuts: WidgetsApp.defaultShortcuts,
    modal: true,
  );

  @override
  void initState() {
    super.initState();
    // Wait for the portal to attach its focus scope. Preserve child autofocus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_scope.hasFocus) _scope.requestFocus();
    });
  }

  @override
  void dispose() {
    _scope.dispose();
    _shortcuts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts.manager(
      manager: _shortcuts,
      child: DefaultTextEditingShortcuts(
        child: FocusScope(
          node: _scope,
          onKeyEvent: (_, event) {
            if (event.logicalKey != LogicalKeyboardKey.escape) {
              return KeyEventResult.ignored;
            }
            if (event is KeyDownEvent) widget.onDismiss();
            return KeyEventResult.handled;
          },
          child: widget.child,
        ),
      ),
    );
  }
}
