import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/features/standby/standby_panes.dart';

/// The ambient screen's two panes, with a real vertical [PageView] in the clock
/// slot so that page state has somewhere to survive — or not.
Widget harness({
  required Size size,
  required double reveal,
  required PageController clock,
  bool withPane = true,
  bool widgetFirst = false,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Align(
    alignment: Alignment.topLeft,
    child: SizedBox.fromSize(
      size: size,
      child: StandbyPanes(
        reveal: AlwaysStoppedAnimation<double>(reveal),
        widgetFirst: widgetFirst,
        clockBuilder: (context, t) => ColoredBox(
          key: const Key('clock'),
          color: const Color(0xFF000000),
          child: PageView.builder(
            controller: clock,
            scrollDirection: Axis.vertical,
            itemCount: 4,
            itemBuilder: (context, index) => Center(child: Text('face $index')),
          ),
        ),
        widgetBuilder: withPane
            ? (context) =>
                  const ColoredBox(key: Key('pane'), color: Color(0xFF101010))
            : null,
      ),
    ),
  ),
);

void main() {
  const portrait = Size(300, 600);
  const landscape = Size(600, 300);

  group('rotation', () {
    testWidgets('the face on screen survives the display turning', (
      tester,
    ) async {
      // The bug: the panes used to be a Column upright and a Row on their side.
      // Those are different widget types, so every rotation tore the subtree
      // down and rebuilt it — new Scrollables, fresh PageController positions,
      // and a clock back on its first face.
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(harness(size: portrait, reveal: 1, clock: clock));
      clock.jumpToPage(2);
      await tester.pumpAndSettle();
      expect(find.text('face 2'), findsOneWidget);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock),
      );
      await tester.pumpAndSettle();

      expect(clock.page?.round(), 2);
      expect(find.text('face 2'), findsOneWidget);
      expect(find.text('face 0'), findsNothing);
    });

    testWidgets('and so does the face with the display to itself', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 0, clock: clock),
      );
      clock.jumpToPage(3);
      await tester.pumpAndSettle();

      await tester.pumpWidget(harness(size: portrait, reveal: 0, clock: clock));
      await tester.pumpAndSettle();

      expect(clock.page?.round(), 3);
      expect(find.text('face 3'), findsOneWidget);
    });
  });

  group('the reveal', () {
    testWidgets('the pane can sit to the left or above the clock', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock, widgetFirst: true),
      );
      var pane = tester.getRect(find.byKey(const Key('pane')));
      var face = tester.getRect(find.byKey(const Key('clock')));
      expect(pane.left, closeTo(0, 0.01));
      expect(pane.right, closeTo(face.left, 0.01));

      await tester.pumpWidget(
        harness(size: portrait, reveal: 1, clock: clock, widgetFirst: true),
      );
      pane = tester.getRect(find.byKey(const Key('pane')));
      face = tester.getRect(find.byKey(const Key('clock')));
      expect(pane.top, closeTo(0, 0.01));
      expect(pane.bottom, closeTo(face.top, 0.01));
    });
    testWidgets('closed, the pane is out of the tree and the clock has it all', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 0, clock: clock),
      );

      // Not merely off screen: a pane held for hours in a state nobody can see
      // would still be laid out and still be painted.
      expect(find.byKey(const Key('pane')), findsNothing);
      expect(tester.getSize(find.byKey(const Key('clock'))), landscape);
    });

    testWidgets('open, the two sit side by side on a wide display', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock),
      );

      final clockRect = tester.getRect(find.byKey(const Key('clock')));
      final paneRect = tester.getRect(find.byKey(const Key('pane')));

      expect(clockRect.width, closeTo(600 * (1 - kWidgetPaneFraction), 0.01));
      expect(paneRect.width, closeTo(600 * kWidgetPaneFraction, 0.01));
      expect(paneRect.left, closeTo(clockRect.right, 0.01));
      expect(clockRect.height, 300);
      expect(paneRect.height, 300);
    });

    testWidgets('and stack upright, where a split would squeeze the clock', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(harness(size: portrait, reveal: 1, clock: clock));

      final clockRect = tester.getRect(find.byKey(const Key('clock')));
      final paneRect = tester.getRect(find.byKey(const Key('pane')));

      expect(clockRect.height, closeTo(600 * (1 - kWidgetPaneFraction), 0.01));
      expect(paneRect.height, closeTo(600 * kWidgetPaneFraction, 0.01));
      expect(paneRect.top, closeTo(clockRect.bottom, 0.01));
      expect(clockRect.width, 300);
      expect(paneRect.width, 300);
    });

    testWidgets('half way, the pane is still hanging past the edge', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 0.5, clock: clock),
      );

      final paneRect = tester.getRect(find.byKey(const Key('pane')));
      // Its full width the whole way, so nothing inside it reflows as it
      // travels — the part still off the display is clipped by the stack.
      expect(paneRect.width, closeTo(600 * kWidgetPaneFraction, 0.01));
      expect(paneRect.right, greaterThan(600));
      expect(
        paneRect.left,
        closeTo(600 - 600 * kWidgetPaneFraction * 0.5, 0.01),
      );
    });

    testWidgets('with nothing to reveal, the clock keeps the display', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      // Every tile turned off is a complete answer on its own, and it must not
      // leave a slice of the display holding an empty pane.
      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock, withPane: false),
      );

      expect(find.byKey(const Key('pane')), findsNothing);
      expect(tester.getSize(find.byKey(const Key('clock'))), landscape);
    });
  });

  group('the third stop', () {
    testWidgets('the widget pane ends up with the whole display', (
      tester,
    ) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: kMaxReveal, clock: clock),
      );

      expect(
        tester.getRect(find.byKey(const Key('pane'))),
        Offset.zero & landscape,
      );
      // And the clock is gone rather than merely clipped: a pane that is only
      // scrolled off screen is still laid out and still painted, every frame,
      // for hours.
      expect(find.byKey(const Key('clock')), findsNothing);
    });

    testWidgets('and upright too', (tester) async {
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: portrait, reveal: kMaxReveal, clock: clock),
      );

      expect(
        tester.getRect(find.byKey(const Key('pane'))),
        Offset.zero & portrait,
      );
      expect(find.byKey(const Key('clock')), findsNothing);
    });

    testWidgets('the two panes stay joined all the way across', (tester) async {
      // The stop in the middle is where the halves of the geometry meet, so a
      // gap or an overlap would show up as the swipe crosses it.
      final clock = PageController();
      addTearDown(clock.dispose);

      for (final t in [0.4, 0.8, 1.0, 1.2, 1.6, 1.9]) {
        await tester.pumpWidget(
          harness(size: landscape, reveal: t, clock: clock),
        );

        final paneRect = tester.getRect(find.byKey(const Key('pane')));
        final clockRect = tester.getRect(find.byKey(const Key('clock')));
        expect(
          paneRect.left,
          closeTo(clockRect.right, 0.01),
          reason: 'panes separated at reveal $t',
        );
      }
    });

    testWidgets('the clock holds its size while it slides away', (
      tester,
    ) async {
      // Past the middle stop it leaves rather than shrinks, so a face does not
      // reflow on its way off the display.
      final clock = PageController();
      addTearDown(clock.dispose);

      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock),
      );
      final atSplit = tester.getSize(find.byKey(const Key('clock'))).width;

      await tester.pumpWidget(
        harness(size: landscape, reveal: 1.5, clock: clock),
      );
      final leaving = tester.getRect(find.byKey(const Key('clock')));

      expect(leaving.width, closeTo(atSplit, 0.01));
      expect(leaving.left, lessThan(0));
    });

    testWidgets('the face that was showing survives the round trip', (
      tester,
    ) async {
      // The clock leaves the tree at the third stop, which detaches its
      // controller — and a PageController reattaches at its initialPage. Coming
      // back on face 0 would be the rotation bug all over again, by a different
      // route.
      var clock = PageController();
      addTearDown(() => clock.dispose());

      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock),
      );
      clock.jumpToPage(2);
      await tester.pumpAndSettle();
      expect(find.text('face 2'), findsOneWidget);

      await tester.pumpWidget(
        harness(size: landscape, reveal: kMaxReveal, clock: clock),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('clock')), findsNothing);

      // What the screen does when the pane comes back: a fresh controller on
      // the page it remembered, because `initialPage` is final.
      clock = PageController(initialPage: 2);
      await tester.pumpWidget(
        harness(size: landscape, reveal: 1, clock: clock),
      );
      await tester.pumpAndSettle();

      expect(find.text('face 2'), findsOneWidget);
      expect(find.text('face 0'), findsNothing);
    });
  });
}
