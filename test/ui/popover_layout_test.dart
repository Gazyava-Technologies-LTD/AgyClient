import 'package:agy_client/core/models.dart';
import 'package:agy_client/ui/widgets/model_picker_popover.dart';
import 'package:agy_client/ui/widgets/permission_picker_popover.dart';
import 'package:agy_client/ui/widgets/popover_motion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(
  WidgetTester tester,
  ValueNotifier<Alignment> alignment,
  Widget trigger,
) async {
  tester.view.physicalSize = const Size(920, 620);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(alignment.dispose);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(4),
          child: ValueListenableBuilder<Alignment>(
            valueListenable: alignment,
            child: trigger,
            builder: (context, position, child) =>
                Align(alignment: position, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byWidget(trigger));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('permissions remain clickable at either edge of the window', (
    tester,
  ) async {
    final position = ValueNotifier(Alignment.bottomLeft);
    final picks = <String>[];
    await _open(
      tester,
      position,
      PermissionPickerButton(
        compact: true,
        effectivePreset: kPresetRequestReview,
        globalPreset: kPresetRequestReview,
        onSelected: picks.add,
      ),
    );

    final option = find.descendant(
      of: find.byType(PopoverFocus),
      matching: find.text('Auto'),
    );
    expect(option.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    position.value = Alignment.bottomRight;
    tester.view.physicalSize = const Size(1100, 620);
    await tester.pumpAndSettle();
    expect(option.hitTestable(), findsOneWidget);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(picks, [kPresetAuto]);
  });

  testWidgets('split model menu and Usage stay inside the viewport', (
    tester,
  ) async {
    final position = ValueNotifier(Alignment.bottomRight);
    final picks = <ModelOption>[];
    const model = ModelOption(label: 'Gemini Pro', id: 'one');
    await _open(
      tester,
      position,
      ModelPickerButton(
        compact: true,
        models: const [model],
        selected: model,
        quotaGroups: const [],
        onSelected: picks.add,
      ),
    );
    final menu = find.byType(PopoverFocus);
    final usageTrigger = find.descendant(
      of: menu,
      matching: find.text('View Usage'),
    );
    expect(usageTrigger.hitTestable(), findsOneWidget);
    await tester.tap(usageTrigger);
    await tester.pumpAndSettle();
    final flyout = find.byKey(const ValueKey('usage_flyout'));
    expect(flyout.hitTestable(), findsOneWidget);
    expect(tester.getRect(flyout).right, lessThanOrEqualTo(920));

    position.value = Alignment.bottomLeft;
    await tester.pumpAndSettle();
    expect(flyout.hitTestable(), findsOneWidget);
    final modelOption = find.descendant(
      of: menu,
      matching: find.text('Gemini Pro'),
    );
    await tester.tap(modelOption.first);
    await tester.pumpAndSettle();
    expect(picks, [model]);
    expect(tester.takeException(), isNull);
  });
}
