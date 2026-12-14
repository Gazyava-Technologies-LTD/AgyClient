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

    expect(find.text('New conversation'), findsOneWidget);
    expect(find.text('Inbox'), findsOneWidget);
    expect(find.text('Tools & MCP'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Settings & Diagnostics'), findsOneWidget);
    expect(find.text('Chat'), findsOneWidget);

    await tester.tap(find.byTooltip('Collapse sidebar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Chat'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Settings & Diagnostics'), findsNothing);

    await tester.tap(find.byTooltip('Expand sidebar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('Tools & MCP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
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

  test('ModelFamilyGroup collapses effort variants into ordered family groups', () {
    final models = [
      const ModelOption(label: 'Gemini 4 Neon (High)', id: 'g4n-h', tagTitle: 'New'),
      const ModelOption(label: 'Gemini 4 Neon (Low)', id: 'g4n-l'),
      const ModelOption(label: 'Gemini 4 Neon (XHigh)', id: 'g4n-xh'),
      const ModelOption(label: 'Gemini 4 Neon (Medium)', id: 'g4n-m'),
      const ModelOption(label: 'Claude Opus 5.5 (High)', id: 'c55-h'),
      const ModelOption(label: 'Claude Opus 5.5 (Low)', id: 'c55-l'),
    ];
    final groups = ModelFamilyGroup.fromModels(models);
    expect(groups.length, 2);
    expect(groups[0].familyName, 'Gemini 4 Neon');
    expect(groups[0].tagTitle, 'New');
    expect(
      groups[0].variants.map((v) => v.variantLabel).toList(),
      ['Low', 'Medium', 'High', 'XHigh'],
    );
    expect(groups[1].familyName, 'Claude Opus 5.5');
    expect(
      groups[1].variants.map((v) => v.variantLabel).toList(),
      ['Low', 'High'],
    );
  });

  test('ChatStep parses thinkingDuration and formats Thought durations', () {
    final step = ChatStep.fromJson(2, {
      'type': 'CORTEX_STEP_TYPE_PLANNER_RESPONSE',
      'status': 'CORTEX_STEP_STATUS_DONE',
      'plannerResponse': {
        'thinking': 'Considering options',
        'response': 'Done.',
        'thinkingDuration': '3.45s',
        'messageId': 'msg-1',
      },
      'metadata': {
        'modelInfo': {'displayName': 'Gemini 4 Neon'},
      },
    });
    expect(step.thinkingDuration?.inMilliseconds, 3450);
    expect(formatThoughtDuration(step.effectiveThinkingDuration!), '3s');
    expect(formatThoughtDuration(const Duration(milliseconds: 400)), '<1s');
    expect(formatThoughtDuration(const Duration(seconds: 75)), '1m 15s');
    expect(step.messageId, 'msg-1');
    expect(step.modelLabel, 'Gemini 4 Neon');
  });
}
