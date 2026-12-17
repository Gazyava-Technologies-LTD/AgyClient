import 'package:agy_client/core/models.dart';
import 'package:agy_client/ui/widgets/composer_popovers.dart';
import 'package:agy_client/ui/widgets/model_picker_popover.dart';
import 'package:agy_client/ui/widgets/permission_picker_popover.dart';
import 'package:agy_client/ui/widgets/popover_motion.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final type in [AddContextButton, ModelPickerButton, PermissionPickerButton]) {
    testWidgets('$type takes keyboard focus and returns it on Escape', (tester) async {
      final editor = FocusNode();
      addTearDown(editor.dispose);
      var submitted = 0;
      var picked = 0;
      void pick() => picked++;
      const model = ModelOption(label: 'Model', id: 'one');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextField(focusNode: editor, autofocus: true, onSubmitted: (_) => submitted++),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AddContextButton(
                      enabled: true,
                      onPickFiles: pick,
                      onPickFolder: pick,
                      onInsertMention: pick,
                      onInsertAction: pick,
                      onInsertBrowser: pick,
                      onSetupDrive: pick,
                    ),
                    ModelPickerButton(
                      compact: true,
                      models: const [model],
                      selected: model,
                      quotaGroups: const [],
                      onSelected: (_) => pick(),
                    ),
                    PermissionPickerButton(
                      compact: true,
                      effectivePreset: kPresetAuto,
                      globalPreset: kPresetAuto,
                      onSelected: (_) => pick(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(editor.hasPrimaryFocus, isTrue);
      if (type != AddContextButton) {
        expect(tester.getSize(find.byType(type)).width, lessThanOrEqualTo(32));
      }
      await tester.tap(find.byType(type));
      await tester.pumpAndSettle();
      expect(find.byType(PopoverFocus), findsOneWidget);
      expect(editor.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(submitted, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PopoverFocus), findsNothing);
      expect(editor.hasPrimaryFocus, isTrue);
      expect(picked, 0);
      await tester.tap(find.byType(type));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(editor.hasFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(picked, 1);
      expect(submitted, 0);
    });
  }
}
