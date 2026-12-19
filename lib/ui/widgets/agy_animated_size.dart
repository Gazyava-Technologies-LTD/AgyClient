import 'package:material_ui/material_ui.dart';

/// Animates size changes when the platform allows motion.
class AgyAnimatedSize extends StatelessWidget {
  const AgyAnimatedSize({
    super.key,
    required this.duration,
    this.alignment = Alignment.center,
    this.curve = Curves.linear,
    required this.child,
  });

  final Duration duration;
  final AlignmentGeometry alignment;
  final Curve curve;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // A zero-duration AnimatedSize can request layout during its own layout pass.
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: duration,
      alignment: alignment,
      curve: curve,
      child: child,
    );
  }
}
