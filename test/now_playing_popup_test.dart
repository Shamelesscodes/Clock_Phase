import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openclock/app/providers.dart';
import 'package:openclock/core/now_playing.dart';
import 'package:openclock/features/standby/now_playing_popup.dart';
import 'package:openclock/render/face_painter.dart';

NowPlaying session({bool isPlaying = true}) => NowPlaying(
  title: 'Idioteque',
  artist: 'Radiohead',
  album: 'Kid A',
  isPlaying: isPlaying,
  durationMs: 200000,
  positionMs: 50000,
  speed: isPlaying ? 1.0 : 0.0,
  anchoredAt: DateTime.now(),
);

Widget host(NowPlaying? playing) => ProviderScope(
  overrides: [
    nowPlayingProvider.overrideWith(
      (ref) => Stream<NowPlaying?>.value(playing),
    ),
  ],
  child: const MaterialApp(
    home: Scaffold(
      backgroundColor: Color(0xFF000000),
      body: NowPlayingOverlay(
        options: FaceRenderOptions.preview,
        tint: Color(0xFF4EECD5),
        topInset: 14,
      ),
    ),
  ),
);

/// Never [WidgetTester.pumpAndSettle]: a playing badge animates forever by
/// design, and settling would wait for a meter that is not going to stop.
Future<void> advance(WidgetTester tester, Duration by) async {
  await tester.pump();
  await tester.pump(by);
}

void main() {
  testWidgets('nothing playing draws nothing at all', (tester) async {
    await tester.pumpWidget(host(null));
    await advance(tester, const Duration(milliseconds: 300));

    expect(find.byType(PlayingMeter), findsNothing);
  });

  testWidgets('a session with no title is not a session', (tester) async {
    await tester.pumpWidget(host(const NowPlaying(isPlaying: true)));
    await advance(tester, const Duration(milliseconds: 300));

    expect(find.byType(PlayingMeter), findsNothing);
  });

  testWidgets('a live session puts a badge on the face', (tester) async {
    await tester.pumpWidget(host(session()));
    await advance(tester, const Duration(milliseconds: 300));

    expect(find.byType(PlayingMeter), findsOneWidget);
    // The badge is cover art and a meter, nothing else: no transport until it
    // is asked for.
    expect(find.byIcon(Icons.fast_forward_rounded), findsNothing);
  });

  testWidgets('tapping it opens the transport', (tester) async {
    await tester.pumpWidget(host(session()));
    await advance(tester, const Duration(milliseconds: 300));

    await tester.tap(find.byType(PlayingMeter));
    await advance(tester, const Duration(milliseconds: 300));

    expect(find.byIcon(Icons.fast_rewind_rounded), findsOneWidget);
    expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);
    // Playing, so the control offered is the one that stops it.
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    expect(find.text('Idioteque'), findsOneWidget);
    expect(find.text('Radiohead'), findsOneWidget);
  });

  testWidgets('a paused session offers play instead', (tester) async {
    await tester.pumpWidget(host(session(isPlaying: false)));
    await advance(tester, const Duration(milliseconds: 300));

    await tester.tap(find.byType(PlayingMeter));
    await advance(tester, const Duration(milliseconds: 300));

    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
  });

  testWidgets('the transport closes itself when nobody touches it', (
    tester,
  ) async {
    await tester.pumpWidget(host(session()));
    await advance(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byType(PlayingMeter));
    await advance(tester, const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    // Still there a moment before the timeout, and gone a moment after: a
    // bright surface on a nightstand must not outlast the person who opened it.
    await tester.pump(const Duration(seconds: 5));
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
    expect(find.byType(PlayingMeter), findsOneWidget);
  });

  testWidgets('touching it puts the countdown back to the start', (
    tester,
  ) async {
    await tester.pumpWidget(host(session()));
    await advance(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byType(PlayingMeter));
    await advance(tester, const Duration(milliseconds: 300));

    await tester.pump(const Duration(seconds: 4));
    // A press on any control counts, not only the taps that did something.
    await tester.tap(find.byIcon(Icons.fast_forward_rounded));
    await tester.pump(const Duration(seconds: 4));

    // Past the original deadline, well short of the new one.
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
  });

  testWidgets('the face behind is dimmed only while the transport is open', (
    tester,
  ) async {
    await tester.pumpWidget(host(session()));
    await advance(tester, const Duration(milliseconds: 300));

    Finder scrim() => find.descendant(
      of: find.byType(NowPlayingOverlay),
      matching: find.byType(AnimatedOpacity),
    );

    expect(tester.widget<AnimatedOpacity>(scrim()).opacity, 0);

    await tester.tap(find.byType(PlayingMeter));
    await advance(tester, const Duration(milliseconds: 300));
    expect(tester.widget<AnimatedOpacity>(scrim()).opacity, 1);

    // And tapping that dimmed area is a way out, not a dead zone.
    await tester.tapAt(const Offset(20, 560));
    await advance(tester, const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.pause_rounded), findsNothing);
  });

  testWidgets('tapping the cover puts it away again', (tester) async {
    await tester.pumpWidget(host(session()));
    await advance(tester, const Duration(milliseconds: 300));
    await tester.tap(find.byType(PlayingMeter));
    await advance(tester, const Duration(milliseconds: 300));

    await tester.tap(find.byType(CustomPaint).last);
    await advance(tester, const Duration(milliseconds: 300));

    expect(find.byIcon(Icons.pause_rounded), findsNothing);
    expect(find.byType(PlayingMeter), findsOneWidget);
  });
}
