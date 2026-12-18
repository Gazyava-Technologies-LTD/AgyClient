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

  testWidgets(
    'ProjectPickerButton keeps text-editing keys working and blocks ancestor shortcuts',
    (tester) async {
      final editor = FocusNode();
      addTearDown(editor.dispose);
      var ctrlK = 0;
      const projects = [
        ProjectItem(id: 'proj-1', name: 'Alpha'),
        ProjectItem(id: 'proj-2', name: 'Beta'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.keyK, control: true):
                  () => ctrlK++,
            },
            child: Scaffold(
              body: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextField(focusNode: editor, autofocus: true),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ProjectPickerButton(
                        projects: projects,
                        selected: projects.first,
                        onSelected: (_) {},
                        onCreateNewProject: () {},
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(editor.hasPrimaryFocus, isTrue);

      await tester.tap(find.byType(ProjectPickerButton));
      await tester.pumpAndSettle();
      expect(find.byType(PopoverFocus), findsOneWidget);
      expect(editor.hasFocus, isFalse);

      final searchField = find.widgetWithText(TextField, 'Search Projects');
      expect(searchField, findsOneWidget);
      final searchEditable = tester.widget<EditableText>(
        find.descendant(of: searchField, matching: find.byType(EditableText)),
      );
      expect(searchEditable.focusNode.hasPrimaryFocus, isTrue);

      await tester.enterText(searchField, 'alpha');
      await tester.pump();
      final searchCtrl = tester.widget<TextField>(searchField).controller!;
      expect(searchCtrl.text, 'alpha');
      expect(searchCtrl.selection, const TextSelection.collapsed(offset: 5));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(searchCtrl.selection, const TextSelection.collapsed(offset: 4));
      expect(searchEditable.focusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(searchCtrl.selection, const TextSelection.collapsed(offset: 5));
      expect(searchEditable.focusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pump();
      expect(searchCtrl.selection, const TextSelection.collapsed(offset: 0));
      expect(searchEditable.focusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pump();
      expect(searchCtrl.selection.isCollapsed, isTrue);
      expect(searchCtrl.selection.baseOffset, 5);
      expect(searchEditable.focusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(ctrlK, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(PopoverFocus), findsNothing);
      expect(searchField, findsNothing);
      expect(editor.hasPrimaryFocus, isTrue);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(ctrlK, 1);
    },
  );
}
