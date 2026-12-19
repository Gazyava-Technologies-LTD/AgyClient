import 'package:agy_client/core/models.dart';
import 'package:agy_client/ui/theme.dart';
import 'package:agy_client/ui/widgets/chat_step_card.dart';
import 'package:agy_client/ui/widgets/split_chat_pane.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/layout_fixtures.dart';

class _SplitReplyController extends LayoutSweepController {
  @override
  String get splitCascadeId => 'main';

  @override
  List<ChatStep> get splitSteps => const [_longResponse];
}

const _longResponse = ChatStep(
  index: 1,
  kind: ChatStepKind.plannerResponse,
  rawType: 'PLANNER_RESPONSE',
  status: 'DONE',
  messageId: 'reply',
  text: 'Viewport settings updated.',
  modelLabel: 'Experimental Long Context Reasoning Model with Extended Thinking',
);

Future<void> _pumpNarrowChat(WidgetTester tester, Widget body) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAgyTheme(
        brightness: Brightness.light,
        seedColor: const Color(kAgyDefaultSeedArgb),
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
      home: Scaffold(
        body: Center(child: SizedBox(width: 340, height: 540, child: body)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('response metadata fits in a 340px split chat at 2x', (
    tester,
  ) async {
    final controller = _SplitReplyController();
    addTearDown(controller.dispose);
    await _pumpNarrowChat(
      tester,
      SplitChatPane(controller: controller, onOpenFile: (_) {}),
    );

    expect(tester.getSize(find.byType(SplitChatPane)).width, 340);
    expect(find.text(_longResponse.modelLabel).hitTestable(), findsOneWidget);
    expect(find.byTooltip('Copy response').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('response metadata and token usage fit together at 340px and 2x', (
    tester,
  ) async {
    const usage = StepTokenUsage(
      inputTokens: 1234567,
      cacheReadTokens: 123456,
      outputTokens: 789123,
      llmCalls: 123,
    );
    await _pumpNarrowChat(
      tester,
      SingleChildScrollView(
        child: ChatStepCard(
          step: _longResponse,
          tokenUsage: usage,
          showThinking: false,
          codeFontSize: 13,
          onFeedback: (_) {},
          onRevertHere: () {},
        ),
      ),
    );

    expect(find.text(_longResponse.modelLabel).hitTestable(), findsOneWidget);
    expect(find.text(usage.compactLabel).hitTestable(), findsOneWidget);
    expect(find.byTooltip(usage.tooltipText), findsOneWidget);
    expect(find.byTooltip('Revert to this step').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
