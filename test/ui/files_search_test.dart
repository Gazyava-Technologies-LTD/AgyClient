import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:agy_client/core/agy_controller.dart';
import 'package:agy_client/core/agy_ffi.dart';
import 'package:agy_client/core/models.dart';
import 'package:agy_client/ui/pages/inspector_panel.dart';
import 'package:agy_client/ui/widgets/editor_tools.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_backend.dart';

final _workspacePath = p.join(Directory.systemTemp.path, 'agy-files-test');
final _workspaceUri = pathToFileUri(_workspacePath);

class _FilesController extends AgyController {
  _FilesController() : super(backend: FakeNativeBackend());

  final searches = <String, Completer<Map<String, dynamic>>>{};
  Future<void>? lastOpen;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> body = const {},
    String service = kLanguageServerService,
    Duration timeout = const Duration(seconds: 60),
  ]) async {
    switch (method) {
      case 'ReadDir':
        return {
          'entries': [
            {'uri': pathToFileUri(p.join(_workspacePath, 'visible.dart'))},
          ],
        };
      case 'SearchFiles':
        final search = Completer<Map<String, dynamic>>();
        searches[body['query'] as String] = search;
        return search.future;
      case 'ReadFile':
        return {'content': base64Encode(utf8.encode('Foo. FOO. fooX'))};
    }
    throw UnsupportedError(method);
  }

  @override
  Future<void> openFile(String uri, {bool recordHistory = true}) =>
      lastOpen = super.openFile(uri, recordHistory: recordHistory);
}

Future<void> _pumpFiles(
  WidgetTester tester,
  AgyController controller, {
  double width = double.infinity,
  double textScale = 1,
}) => tester.pumpWidget(
  MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: SizedBox(
        width: width,
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, child) => InspectorPanel(
            controller: controller,
            activeTab: InspectorTab.files,
            onTabChanged: (_) {},
            onClose: () {},
          ),
        ),
      ),
    ),
  ),
);

Finder _field(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
);

void main() {
  test('Enter on a blank first line inserts a newline at offset zero', () {
    final editor = CodeEditingController(text: '\nhello');
    addTearDown(editor.dispose);
    editor.selection = const TextSelection.collapsed(offset: 0);

    editor.insertNewlineWithAutoIndent();

    expect(editor.text, '\n\nhello');
    expect(editor.selection.baseOffset, 1);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Workspace search aligns text at ${scale}x', (tester) async {
      final controller = _FilesController();
      addTearDown(controller.dispose);
      await _pumpFiles(tester, controller, width: 340, textScale: scale);

      const hint = 'Search workspace files…';
      final field = _field(hint);
      final icon = find.descendant(
        of: field,
        matching: find.byIcon(Icons.search_rounded),
      );
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      double centerY(Finder finder) => tester.getCenter(finder).dy;

      expect(centerY(find.text(hint)), closeTo(centerY(icon), 1));

      await tester.enterText(field, 'notes');
      await tester.pumpAndSettle();
      final input = tester.widget<EditableText>(editable);
      expect(input.focusNode.hasFocus, isTrue);
      expect(centerY(editable), closeTo(centerY(icon), 1));

      tester.testTextInput.enterText('');
      await tester.pumpAndSettle();
      expect(input.focusNode.hasFocus, isTrue);
      expect(centerY(find.text(hint)), closeTo(centerY(icon), 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Filename search shows and opens the latest workspace results', (
    tester,
  ) async {
    final controller = _FilesController();
    addTearDown(controller.dispose);
    controller.updateClientSettings(
      ClientSettings(activeWorkspaceUri: _workspaceUri),
    );
    controller.startServer();
    await controller.loadDirectory(_workspaceUri);
    await _pumpFiles(tester, controller);
    expect(find.text('visible.dart'), findsOneWidget);

    final field = _field('Search workspace files…');
    Future<void> search(String query) async {
      await tester.enterText(field, query);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
    }

    await search('old');
    await search('target');
    final relativePath = p.join('nested', 'target.dart');
    controller.searches['target']!.complete({
      'results': [
        {'path': relativePath},
      ],
    });
    await tester.pump();
    controller.searches['old']!.complete({
      'uris': [pathToFileUri(p.join(_workspacePath, 'old.dart'))],
    });
    await tester.pumpAndSettle();
    expect(find.text(relativePath), findsOneWidget);
    expect(find.text('old.dart'), findsNothing);
    expect(find.text('visible.dart'), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.text('target.dart'));
      await controller.lastOpen;
    });
    await tester.pump();
    expect(
      controller.openedFileUri,
      pathToFileUri(p.join(_workspacePath, relativePath)),
    );

    await search('missing');
    controller.searches['missing']!.complete({'files': []});
    await tester.pumpAndSettle();
    expect(find.text('No matching files'), findsOneWidget);

    await tester.enterText(field, '');
    await tester.pump();
    expect(find.text('No matching files'), findsNothing);
    expect(find.text('visible.dart'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Find, Replace and All use the same literal case-insensitive query',
    (tester) async {
      final controller = _FilesController();
      addTearDown(controller.dispose);
      controller.startServer();
      await tester.runAsync(
        () => controller.openFile(
          pathToFileUri(p.join(_workspacePath, 'file.dart')),
        ),
      );
      await _pumpFiles(tester, controller);
      await tester.tap(find.text('Edit'));
      await tester.pump();
      await tester.tap(find.byTooltip('Find & Replace in file'));
      await tester.pump();

      await tester.enterText(_field('Find in file…'), 'foo.');
      await tester.enterText(_field('Replace with…'), 'bar');
      await tester.pump();
      expect(find.text('2 hits'), findsOneWidget);

      await tester.tap(find.text('Replace'));
      await tester.pump();
      expect(controller.openedFileContent, 'bar FOO. fooX');
      expect(find.text('1 hits'), findsOneWidget);

      await tester.tap(find.text('All'));
      await tester.pump();
      expect(controller.openedFileContent, 'bar bar fooX');
      expect(find.text('0 hits'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
