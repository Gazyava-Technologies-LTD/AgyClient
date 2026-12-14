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
