import 'package:agy_client/ui/widgets/markdown_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Inline code and links scale once with the paragraph', (
    tester,
  ) async {
    Future<double> lineHeight(double scale) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: const AgyMarkdownView(
                data: 'See `code` and [link](https://example.test)',
              ),
            ),
          ),
        ),
      );
      return tester.getSize(find.byType(RichText).first).height;
    }

    final normal = await lineHeight(1);
    expect(await lineHeight(2), closeTo(normal * 2, 2));
  });

  testWidgets('A long file link wraps in a narrow chat', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 220,
            child: MediaQuery(
              data: MediaQueryData(textScaler: const TextScaler.linear(2)),
              child: const AgyMarkdownView(
                data: '[desktop_layout_preview.dart](file:///src/preview.dart)',
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      find.text('desktop_layout_preview.dart').hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
