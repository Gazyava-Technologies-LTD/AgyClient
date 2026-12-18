import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerScrollInertiaCancelEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kequi/kequi.dart';

void main() {
  testWidgets('ExpressiveGroup, SmoothScroll, and ShapeLoadingIndicator mount standalone', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Demo')),
          body: SmoothScroll(
            builder: (_, controller) => ListView(
              controller: controller,
              children: [
                ExpressiveGroup(
                  children: [
                    ExpressiveActionTile(
                      icon: Icons.tune_rounded,
                      title: 'Action',
                      onTap: () {},
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Center(child: ShapeLoadingIndicator()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Demo'), findsOneWidget);
    expect(find.text('Action'), findsOneWidget);
    expect(find.byType(ShapeLoadingIndicator), findsOneWidget);
  });

  testWidgets('ExpressiveSwitchTile toggles on tap and respects disabled state', (
    tester,
  ) async {
    var value = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ExpressiveGroup(
              children: [
                ExpressiveSwitchTile(
                  icon: Icons.bolt_rounded,
                  title: 'Enabled tile',
                  subtitle: 'Sub',
                  value: value,
                  onChanged: (v) => setState(() => value = v),
                ),
                const ExpressiveSwitchTile(
                  icon: Icons.block_rounded,
                  title: 'Disabled tile',
                  value: false,
                  onChanged: null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(value, isFalse);
    await tester.tap(find.text('Enabled tile'));
    await tester.pumpAndSettle();
    expect(value, isTrue);

    await tester.tap(find.text('Disabled tile'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('ShapeLoadingIndicator repaints frames without scheduling widget rebuilds', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: ShapeLoadingIndicator()),
      ),
    );
    await tester.pump();

    expect(
      find.descendant(
        of: find.byType(ShapeLoadingIndicator),
        matching: find.byType(AnimatedBuilder),
      ),
      findsNothing,
    );

    var scheduledBuilds = 0;
    final owner = tester.binding.buildOwner!;
    final prev = owner.onBuildScheduled;
    owner.onBuildScheduled = () {
      scheduledBuilds++;
      prev?.call();
    };
    try {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(scheduledBuilds, 0);
    } finally {
      owner.onBuildScheduled = prev;
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('ShapeMorphCycle asleep stops _morph and restarts without drift', (
    tester,
  ) async {
    await tester.pump();
    final cycle = ShapeMorphCycle(vsync: tester);
    ShapeMorphCycle? fresh;
    try {
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pump(const Duration(milliseconds: 50));
      expect(cycle.progress, greaterThan(0.0));
      expect(cycle.progress, lessThan(1.0));

      cycle.asleep = true;
      final frozenProgress = cycle.progress;
      final frozenDegrees = cycle.degrees;
      var notifications = 0;
      cycle.addListener(() => notifications++);

      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(cycle.progress, frozenProgress);
      expect(cycle.degrees, frozenDegrees);
      expect(notifications, 0);

      cycle.asleep = false;
      fresh = ShapeMorphCycle(vsync: tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(cycle.progress, closeTo(fresh.progress, 1e-6));
      expect(cycle.degrees, closeTo(fresh.degrees, 1e-6));
      expect(notifications, greaterThan(0));

      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 50));
      expect(cycle.progress, greaterThan(0.0));
      expect(cycle.progress, lessThan(1.0));
    } finally {
      fresh?.dispose();
      cycle.dispose();
    }
  });

  testWidgets(
    'SmoothScroll handles first tick cleanly and cancels inertia on zero-delta event',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 300,
              child: SmoothScroll(
                builder: (_, controller) => ListView.builder(
                  controller: controller,
                  itemCount: 50,
                  itemExtent: 40,
                  itemBuilder: (_, i) => Text('Item $i'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final list = tester.widget<ListView>(find.byType(ListView));
      final controller = list.controller!;
      expect(controller, isA<SmoothScrollController>());
      expect(controller.offset, 0.0);

      final center = tester.getCenter(find.byType(ListView));
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: center,
          scrollDelta: const Offset(0, 180),
        ),
      );
      // First frame after idle pointerScroll receives elapsed == Duration.zero
      // to establish baseline; the next frame scrolls with positive dt.
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, 0.0);

      await tester.pump(const Duration(milliseconds: 16));
      final afterFirstStep = controller.offset;
      expect(afterFirstStep, greaterThan(0.0));
      expect(afterFirstStep, lessThan(180.0));
      expect(controller.position.isScrollingNotifier.value, isTrue);

      tester.binding.handlePointerEvent(
        PointerScrollInertiaCancelEvent(position: center),
      );
      await tester.pumpAndSettle();
      expect(controller.offset, afterFirstStep);
      expect(controller.position.isScrollingNotifier.value, isFalse);

      // Mid-frame start delivers positive elapsed on the first tick and scrolls immediately.
      SchedulerBinding.instance.scheduleFrameCallback(
        (_) => controller.position.pointerScroll(100),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.offset, greaterThan(afterFirstStep));
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );
}
