import 'dart:ui' as ui;

import 'package:agy_client/ui/widgets/sidecar_panel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Android screenshot taps are scaled and padded areas are ignored',
    (tester) async {
      final png = await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawColor(Colors.black, BlendMode.src);
        final picture = recorder.endRecording();
        final image = await picture.toImage(100, 200);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        picture.dispose();
        return bytes!.buffer.asUint8List();
      });
      final inputs = <(int, int)>[];
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: 200,
                height: 100,
                child: AndroidScreenPreview(
                  png: png!,
                  frameSize: const Size(100, 200),
                  onTap: (x, y) => inputs.add((x, y)),
                ),
              ),
            ),
          ),
        );
        final provider = tester.widget<Image>(find.byType(Image)).image;
        await precacheImage(provider, tester.element(find.byType(Image)));
      });
      await tester.pumpAndSettle();
      final frame = tester.getRect(find.byType(Image));
      expect(frame.size, const Size(50, 100));
      await tester.tapAt(frame.centerLeft.translate(-1, 0));
      expect(inputs, isEmpty);
      await tester.tapAt(frame.centerLeft.translate(1, 0));
      await tester.tapAt(frame.bottomRight.translate(-0.2, -0.2));
      expect(inputs, [(2, 100), (99, 199)]);
    },
  );
}
