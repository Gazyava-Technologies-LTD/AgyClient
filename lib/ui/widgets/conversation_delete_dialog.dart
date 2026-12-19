import 'package:kequi/kequi.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';

Future<void> confirmConversationDeletion(
  BuildContext context,
  AgyController controller,
  String cascadeId,
  String title,
) async {
  final scheme = Theme.of(context).colorScheme;
  final confirmed = await showDialog<bool>(
    context: context,
    animationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: ExpressiveMotion.durationFast,
            curve: ExpressiveMotion.emphasizedDecelerate,
            reverseCurve: ExpressiveMotion.emphasizedAccelerate,
          ),
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('Delete conversation?'),
      content: Text(title),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    await controller.deleteConversation(cascadeId);
  }
}
