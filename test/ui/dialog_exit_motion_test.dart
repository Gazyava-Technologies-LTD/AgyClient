import 'package:agy_client/ui/widgets/command_palette_dialog.dart';
import 'package:agy_client/ui/widgets/conversation_delete_dialog.dart';
import 'package:agy_client/ui/widgets/dialog_lifecycle.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/layout_fixtures.dart';

void main() {
  testWidgets('Managed dialogs skip motion when requested', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showManagedDialog<void>(
                context: context,
                builder: (_) => const AlertDialog(title: Text('Dialog')),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    final dialog = tester.element(find.byType(AlertDialog));
    final route = ModalRoute.of(dialog)!;
    expect(route.transitionDuration, Duration.zero);
    expect(route.reverseTransitionDuration, Duration.zero);
    Navigator.pop(dialog);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final (label, open) in <
    (String, Future<void> Function(BuildContext, LayoutSweepController))
  >[
    (
      'command palette',
      (context, controller) => showAgyCommandPalette(
        context: context,
        controller: controller,
        onNewConversation: () {},
        onOpenSettings: () {},
        onOpenPlugins: () {},
        onOpenOverview: () {},
        onToggleSidebar: () {},
        onSelectConversation: (_) {},
        onOpenFile: (_) {},
        onSelectProject: (_) {},
      ),
    ),
    (
      'conversation deletion',
      (context, controller) => confirmConversationDeletion(
        context,
        controller,
        'sample',
        'Sample conversation',
      ),
    ),
  ]) {
    testWidgets('$label fades slowly at the start of dismissal', (tester) async {
      final controller = LayoutSweepController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => open(context, controller),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final dialog = find.byType(Dialog);
      Navigator.of(tester.element(dialog)).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final fade = tester.widget<FadeTransition>(
        find.ancestor(of: dialog, matching: find.byType(FadeTransition)).first,
      );
      expect(fade.opacity.value, greaterThan(0.75));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
    });
  }
}
