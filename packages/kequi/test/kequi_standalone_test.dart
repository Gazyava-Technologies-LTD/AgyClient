import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerScrollInertiaCancelEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kequi/kequi.dart';

void main() {
  testWidgets('loadKequiShader and static shader loaders resolve in standalone package', (
    tester,
  ) async {
    final program = await loadKequiShader('shaders/smooth_fade.frag');
    expect(program, isNotNull);

    await SmoothFade.load();
    await FloatingBar.load();
    await LiquidWave.loadShaders();
    await LiquidBud.load();
  });

  testWidgets('KequiBottomNav supports dynamic destinations and tap selection', (
    tester,
  ) async {
    var tapped = -1;
    final destinations = const [
      KequiNavDestination(icon: Icons.home_rounded, label: 'Home'),
      KequiNavDestination(
        icon: Icons.explore_rounded,
        label: 'Explore',
        badge: true,
      ),
      KequiNavDestination(icon: Icons.favorite_rounded, label: 'Saved'),
      KequiNavDestination(icon: Icons.settings_rounded, label: 'Settings'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: KequiBottomNav(
            index: 0,
            destinations: destinations,
            onTap: (i) => tapped = i,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite_rounded));
    await tester.pumpAndSettle();
    expect(tapped, 2);
  });

  testWidgets('KequiLiquidBottomNav handles 4 destinations safely', (
    tester,
  ) async {
    var selected = 0;
    final destinations = const [
      KequiNavDestination(icon: Icons.dns_rounded, label: 'A'),
      KequiNavDestination(icon: Icons.public_rounded, label: 'B'),
      KequiNavDestination(icon: Icons.tune_rounded, label: 'C'),
      KequiNavDestination(icon: Icons.info_rounded, label: 'D'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: KequiLiquidBottomNav(
            index: selected,
            destinations: destinations,
            style: LiquidBarStyle.mainland,
            onTap: (i) => selected = i,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('A'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.info_rounded));
    await tester.pumpAndSettle();
    expect(selected, 3);
  });

  testWidgets('KequiNavRail, ExpressivePage, ExpressiveGroup, LiquidToastHost, SmoothScroll, ShapeLoadingIndicator mount standalone', (
    tester,
  ) async {
    var railTapped = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: LiquidToastHost(
          child: Row(
            children: [
              KequiNavRail(
                index: 0,
                destinations: const [
                  KequiNavDestination(icon: Icons.star_rounded, label: 'One'),
                  KequiNavDestination(icon: Icons.bolt_rounded, label: 'Two'),
                ],
                onTap: (i) => railTapped = i,
              ),
              Expanded(
                child: SmoothScroll(
                  builder: (_, _) => ExpressivePage(
                    title: 'Demo',
                    largeTitle: false,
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
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Demo'), findsOneWidget);
    expect(find.text('Action'), findsOneWidget);
    expect(find.byType(ShapeLoadingIndicator), findsOneWidget);

    await tester.tap(find.text('Two'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(railTapped, 1);

    LiquidToast.show(const LiquidToast(message: Text('Hello kequi')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Hello kequi'), findsOneWidget);

    LiquidToast.hide();
    await tester.pump(const Duration(milliseconds: 700));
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

  testWidgets('KequiHorizontalStrip scrolls horizontally on mouse wheel', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: KequiHorizontalStrip(
              height: 60,
              itemCount: 15,
              itemBuilder: (_, i) => SizedBox(
                width: 80,
                child: Center(child: Text('Item $i')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final list = tester.widget<ListView>(find.byType(ListView));
    final controller = list.controller!;
    expect(controller.offset, 0);

    final center = tester.getCenter(find.byType(KequiHorizontalStrip));
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: center,
        scrollDelta: const Offset(0, 120),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(0));
  });

  testWidgets('KequiLazyLoader defers build and honors keepAlive', (
    tester,
  ) async {
    var built = 0;

    Widget buildHarness({required bool active, required bool keepAlive}) =>
        MaterialApp(
          home: KequiLazyLoader(
            active: active,
            keepAlive: keepAlive,
            placeholder: const Text('Placeholder'),
            builder: (_) {
              built++;
              return const Text('Loaded');
            },
          ),
        );

    await tester.pumpWidget(buildHarness(active: false, keepAlive: false));
    expect(built, 0);
    expect(find.text('Placeholder'), findsOneWidget);
    expect(find.text('Loaded', skipOffstage: false), findsNothing);

    await tester.pumpWidget(buildHarness(active: true, keepAlive: false));
    expect(built, 1);
    expect(find.text('Loaded'), findsOneWidget);

    await tester.pumpWidget(buildHarness(active: false, keepAlive: false));
    expect(find.text('Placeholder'), findsOneWidget);
    expect(find.text('Loaded', skipOffstage: false), findsNothing);

    await tester.pumpWidget(buildHarness(active: true, keepAlive: true));
    expect(built, 2);
    expect(find.text('Loaded'), findsOneWidget);

    await tester.pumpWidget(buildHarness(active: false, keepAlive: true));
    expect(find.text('Loaded', skipOffstage: false), findsOneWidget);
    final loaded = tester.element(find.text('Loaded', skipOffstage: false));
    expect(TickerMode.valuesOf(loaded).enabled, isFalse);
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

  testWidgets(
    'KequiLiquidBottomNav keeps FloatingBar.jump inside bounds at 360px width with 4 tabs',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var jumpTapped = false;
      const destinations = [
        KequiNavDestination(icon: Icons.dns_rounded, label: 'Servers'),
        KequiNavDestination(icon: Icons.public_rounded, label: 'Explore'),
        KequiNavDestination(icon: Icons.tune_rounded, label: 'Settings'),
        KequiNavDestination(icon: Icons.info_rounded, label: 'About'),
      ];

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: const SizedBox.expand(),
              bottomNavigationBar: KequiLiquidBottomNav(
                index: 0,
                destinations: destinations,
                style: LiquidBarStyle.mainland,
                onTap: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        FloatingBar.jump.value = FloatingJump(
          up: false,
          onTap: () => jumpTapped = true,
        );
        await tester.pumpAndSettle();

        final navRect = tester.getRect(find.byType(KequiLiquidBottomNav));
        expect(navRect.left, 0.0);
        expect(navRect.width, 360.0);

        final jumpIconFinder = find.byIcon(Icons.arrow_downward_rounded);
        expect(jumpIconFinder, findsOneWidget);
        final jumpIconRect = tester.getRect(jumpIconFinder);
        expect(jumpIconRect.left, greaterThanOrEqualTo(0.0));
        expect(jumpIconRect.right, lessThanOrEqualTo(360.0));

        final jumpButtonRect = tester.getRect(
          find.ancestor(of: jumpIconFinder, matching: find.byType(InkWell)),
        );
        expect(jumpButtonRect.left, greaterThanOrEqualTo(0.0));
        expect(jumpButtonRect.right, lessThanOrEqualTo(360.0));

        final addIconFinder = find.byIcon(Icons.add_rounded);
        expect(addIconFinder, findsOneWidget);
        final addButtonRect = tester.getRect(
          find.ancestor(of: addIconFinder, matching: find.byType(InkWell)),
        );
        expect(addButtonRect.left, greaterThanOrEqualTo(0.0));
        expect(addButtonRect.right, lessThanOrEqualTo(360.0));

        await tester.tap(jumpIconFinder);
        await tester.pump();
        expect(jumpTapped, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        FloatingBar.jump.value = null;
      }
    },
  );
}
