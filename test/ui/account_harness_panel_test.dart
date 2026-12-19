import 'package:agy_client/ui/theme.dart';
import 'package:agy_client/ui/widgets/account_harness_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/layout_fixtures.dart';

void main() {
  testWidgets('cluster prompt fields retain a rounded outline on focus', (
    tester,
  ) async {
    final controller = LayoutSweepController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAgyTheme(
          brightness: Brightness.light,
          seedColor: const Color(kAgyDefaultSeedArgb),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 340,
            child: AccountHarnessPanel(controller: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> checkFocusedOutline(Finder field) async {
      final decorator = find.descendant(
        of: field,
        matching: find.byType(InputDecorator),
      );
      await tester.ensureVisible(field);
      final initial = tester.widget<InputDecorator>(decorator);
      expect(initial.isFocused, isFalse);
      final enabled = initial.decoration.enabledBorder! as OutlineInputBorder;

      await tester.tap(field);
      await tester.pumpAndSettle();
      final focused = tester.widget<InputDecorator>(decorator);
      final outline = focused.decoration.focusedBorder;
      final scheme = Theme.of(tester.element(decorator)).colorScheme;
      expect(focused.isFocused, isTrue);
      expect(
        outline,
        isA<OutlineInputBorder>()
            .having(
              (border) => border.borderRadius,
              'radius',
              enabled.borderRadius,
            )
            .having(
              (border) => border.borderSide.color,
              'color',
              scheme.primary,
            )
            .having(
              (border) => border.borderSide.width,
              'width',
              greaterThan(0),
            ),
      );
      expect(enabled.borderRadius.topLeft.x, greaterThan(0));
    }

    await checkFocusedOutline(find.byType(TextField));
    final customMode = find.text('Custom');
    await tester.ensureVisible(customMode);
    await tester.tap(customMode);
    await tester.pumpAndSettle();
    await checkFocusedOutline(
      find.widgetWithText(
        TextField,
        'Assigned sub-task for $sweepAccountEmail…',
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
