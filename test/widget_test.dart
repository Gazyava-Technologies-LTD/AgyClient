import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:agy_client/core/models.dart';
import 'package:agy_client/main.dart';

void main() {
  testWidgets('AgyClient renders Antigravity 2.0 shell and switches sections',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final controller = createTestController();
    await controller.initialize();

    await tester.pumpWidget(AgyClientApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Antigravity'), findsOneWidget);
    expect(find.text('New conversation'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.text('Tools & MCP'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Settings & Diagnostics'), findsOneWidget);

    await tester.tap(find.text('Tools & MCP'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('No MCP servers reported by language_server.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  test('ChatStep parses plannerResponse, runCommand, and userInput JSON', () {
    final userStep = ChatStep.fromJson(0, {
      'type': 'CORTEX_STEP_TYPE_USER_INPUT',
      'status': 'CORTEX_STEP_STATUS_DONE',
      'userInput': {
        'items': [
          {'text': 'Hello Agy'},
        ],
      },
    });
    expect(userStep.kind, ChatStepKind.userInput);
    expect(userStep.text, 'Hello Agy');

    final cmdStep = ChatStep.fromJson(1, {
      'type': 'CORTEX_STEP_TYPE_RUN_COMMAND',
      'status': 'CORTEX_STEP_STATUS_DONE',
      'runCommand': {
        'commandLine': 'cargo test',
        'exitCode': 0,
        'stdout': 'ok',
      },
    });
    expect(cmdStep.kind, ChatStepKind.runCommand);
    expect(cmdStep.text, 'cargo test');
    expect(cmdStep.exitCode, 0);
    expect(cmdStep.codeOrOutput, 'ok');
  });
}
