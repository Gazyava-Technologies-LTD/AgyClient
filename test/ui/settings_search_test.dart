import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/ui/pages/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_backend.dart';

void main() {
  testWidgets('settings search matches multiword controls and hides unrelated sections', (
    tester,
  ) async {
    final ctrl = AgyController(backend: FakeNativeBackend());
    addTearDown(ctrl.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsPage(
            controller: ctrl,
            sidebarCollapsed: false,
            onToggleSidebar: () {},
            onBackToChat: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Search settings');
    for (final (query, target) in [
      ('auto-execution', 'General'),
      ('terminal allowlist', 'General'),
      ('theme dark', 'Appearance'),
      ('language_server path', 'Application'),
    ]) {
      await tester.enterText(search, query);
      await tester.pumpAndSettle();
      expect(find.text(target).hitTestable(), findsWidgets);
      expect(find.text('Conversations'), findsNothing);
      expect(find.text('Browser'), findsNothing);
    }
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    expect(find.text('Conversations'), findsOneWidget);
  });
}
