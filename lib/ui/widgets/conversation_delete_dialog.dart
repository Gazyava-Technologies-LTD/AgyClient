import 'package:material_ui/material_ui.dart';

import '../../core/agy_controller.dart';

Future<void> confirmConversationDeletion(
  BuildContext context,
  AgyController controller,
  String cascadeId,
  String title,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete conversation?'),
      content: Text(title),
      actions: [
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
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
