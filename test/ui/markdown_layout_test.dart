import 'dart:ui' show BoxHeightStyle;

import 'package:agy_client/ui/widgets/markdown_view.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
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

  testWidgets(
    'Wrapped inline code keeps punctuation and copies verbatim at 2x',
    (tester) async {
      const code = 'desktop_layout_preview.dart';
      const text = 'Updated the viewport defaults in $code.';
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
            width: 380,
              child: MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(2)),
                child: AgyMarkdownView(
                  data: 'Updated the viewport defaults in `$code`.',
                ),
              ),
            ),
          ),
        ),
      );

      final paragraph = find.byType(RichText);
      final render = tester.renderObject<RenderParagraph>(paragraph);
      final codeStart = text.indexOf(code);
      final period = text.length - 1;
      Rect boundsOf(int offset) => render
          .getBoxesForSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 1),
            boxHeightStyle: BoxHeightStyle.max,
          )
          .single
          .toRect();
      final firstCodeGlyph = boundsOf(codeStart);
      final lastCodeGlyph = boundsOf(period - 1);
      final periodGlyph = boundsOf(period);
      expect(firstCodeGlyph.top, lessThan(lastCodeGlyph.top));
      expect(periodGlyph.top, closeTo(lastCodeGlyph.top, 0.1));
      expect(periodGlyph.left, closeTo(lastCodeGlyph.right, 0.1));
      expect(periodGlyph.right, lessThanOrEqualTo(render.size.width));

      final context = tester.element(paragraph);
      Actions.invoke(
        context,
        const SelectAllTextIntent(SelectionChangedCause.keyboard),
      );
      Actions.invoke(context, CopySelectionTextIntent.copy);
      await tester.pump();
      expect(copied, text);
      expect(tester.takeException(), isNull);
    },
  );
}
