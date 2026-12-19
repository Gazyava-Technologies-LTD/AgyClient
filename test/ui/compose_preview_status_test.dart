import 'package:agy_client/ui/widgets/sidecar_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Compose preview diagnostics scroll in a short output pane', (
    tester,
  ) async {
    final message = List.generate(
      24,
      (index) => 'Diagnostic line $index',
    ).join('\n');
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 220,
            height: 85,
            child: ComposePreviewStatus(message: message),
          ),
        ),
      ),
    );

    final scrollable = find.byType(Scrollable);
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.axisDirection, AxisDirection.down);
    expect(position.maxScrollExtent, greaterThan(0));
    await tester.drag(scrollable, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
