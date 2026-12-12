import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../core/theme/tokens.dart';
import '../../core/widgets/page_dots.dart';
import '../../data/image_store.dart';
import '../../domain/app_settings.dart';
import '../../render/face_painter.dart';
import 'checklist_tiles.dart';
import 'now_playing_tile.dart';

/// The companion column beside the clock.
///
/// Pages independently of the clock pane — that independence is the whole
/// point of the two-pane layout, and it is why each pane owns its own
/// [PageController] rather than sharing one.
class WidgetPane extends StatelessWidget {
  const WidgetPane({
    super.key,
    required this.controller,
    required this.snapshot,
    required this.options,
    required this.settings,
    required this.accent,
    required this.axis,
    required this.currentPage,
    required this.onPageChanged,
  });

  final PageController controller;
  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final AppSettings settings;
  final Color accent;

  /// The axis the tiles page along — the one the panes themselves are not
  /// using, which flips when the display turns.
  final Axis axis;

  final int currentPage;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final tone = HSLColor.fromColor(accent);
    final tint = options.transform(
      tone
          .withLightness(tone.lightness.clamp(0.65, 0.88))
          .withSaturation(tone.saturation.clamp(0.0, 0.78))
          .toColor(),
    );
    final tiles = settings.widgets;
    final paneFirst = settings.widgetPreferences.paneFirst;
    if (tiles.isEmpty) return const SizedBox.shrink();

    return _PaneBackdrop(
      tint: tint,
      effects: options.effects,
      axis: axis,
      paneFirst: paneFirst,
      child: Stack(
        children: [
          Positioned.fill(
            child: PageView.builder(
              controller: controller,
              scrollDirection: axis,
              itemCount: tiles.length,
              onPageChanged: onPageChanged,
              itemBuilder: (context, index) =>
                  tiles[index] == AmbientWidget.photos &&
                      settings.albumPhotos.isNotEmpty
                  ? _tileFor(tiles[index], tint)
                  : _TilePadding(
                      axis: axis,
                      paneFirst: paneFirst,
                      child: _tileFor(tiles[index], tint),
                    ),
            ),
          ),
          // A single tile has nowhere to page to, so the dots would be three
          // pixels of decoration claiming otherwise.
          if (tiles.length > 1)
            // Down the trailing edge when the tiles stack, along the bottom when
            // they sit side by side. Trailing rather than leading so that in the
            // two-pane arrangement these hug the outside of the display while the
            // clock's own dots hug the other side.
            Positioned(
              left: axis == Axis.horizontal || paneFirst ? 0 : null,
              right: axis == Axis.horizontal || !paneFirst ? 0 : null,
              top: axis == Axis.vertical || paneFirst ? 0 : null,
              bottom: axis == Axis.vertical || !paneFirst ? 0 : null,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: PageDots(
                  count: tiles.length,
                  active: currentPage.clamp(0, tiles.length - 1),
                  axis: axis,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tileFor(AmbientWidget widget, Color tint) => switch (widget) {
    AmbientWidget.bigTime => BigTimeTile(
      snapshot: snapshot,
      options: options,
      settings: settings,
      tint: tint,
    ),
    AmbientWidget.month => MonthTile(
      snapshot: snapshot,
      options: options,
      tint: tint,
    ),
    AmbientWidget.photos => PhotosTile(
      snapshot: snapshot,
      options: options,
      settings: settings,
      tint: tint,
    ),
    AmbientWidget.calendar => CalendarTile(
      snapshot: snapshot,
      options: options,
      tint: tint,
    ),
    AmbientWidget.battery => BatteryTile(
      snapshot: snapshot,
      options: options,
      tint: tint,
    ),
    AmbientWidget.analog => AnalogTile(
      snapshot: snapshot,
      options: options,
      tint: tint,
    ),
    AmbientWidget.seconds => SecondsTile(
      snapshot: snapshot,
      options: options,
      tint: tint,
    ),
    AmbientWidget.yearProgress => YearProgressTile(
      snapshot: snapshot,
      options: options,
      tint: tint,
    ),
    AmbientWidget.nowPlaying => NowPlayingTile(options: options, tint: tint),
    AmbientWidget.weather ||
    AmbientWidget.forecast ||
    AmbientWidget.events ||
    AmbientWidget.tasks ||
    AmbientWidget.worldClock ||
    AmbientWidget.sun ||
    AmbientWidget.quote => ChecklistTile(
      kind: widget,
      now: snapshot.now,
      options: options,
      settings: settings,
      tint: tint,
    ),
  };
}

/// What the widget pane sits on.
///
/// Pure black beside a coloured clock face reads as a hole in the display
/// rather than as the other half of one screen — the two panes are adjacent and
/// nothing joined them. One soft wash of the pane's own accent, brightest at
/// the seam and falling away to black at the outside edge, is enough to make
/// them look like the same object.
///
/// One gradient, painted once and never animated, over a surface that already
/// repaints on the clock tick. Minimal keeps its true black: the point of that
/// level is that most of the panel is switched off, and a wash across two
/// fifths of the display is precisely what it exists to refuse.
class _PaneBackdrop extends StatelessWidget {
  const _PaneBackdrop({
    required this.tint,
    required this.effects,
    required this.axis,
    required this.paneFirst,
    required this.child,
  });

  final Color tint;
  final EffectsLevel effects;
  final Axis axis;
  final bool paneFirst;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!effects.allowsGradients) {
      return ColoredBox(color: Tokens.ambientBlack, child: child);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Tokens.ambientBlack,
        gradient: RadialGradient(
          // Off the leading edge, which is the side the clock is on when the
          // two share the display, and harmless when the pane has it to itself.
          center: Alignment(
            paneFirst && axis == Axis.vertical ? 0.9 : -0.9,
            paneFirst && axis == Axis.horizontal ? 0.6 : -0.6,
          ),
          radius: 1.5,
          colors: [
            tint.withValues(alpha: effects.allowsGlass ? 0.23 : 0.13),
            tint.withValues(alpha: 0.065),
            const Color(0x00000000),
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Insets a tile and keeps it roughly square.
///
/// On a phone in landscape the pane is already near-square, but on a wide
/// display it would otherwise stretch into a tall slab with its content
/// stranded at the top. Squaring it keeps the widget reading as a tile.
class _TilePadding extends StatelessWidget {
  const _TilePadding({
    required this.child,
    required this.axis,
    required this.paneFirst,
  });

  final Widget child;
  final bool paneFirst;

  /// Which edge the page dots are on, which is the edge that needs the room.
  final Axis axis;

  /// Room left for the page dots to sit in.
  ///
  /// Reserved rather than overlapped: the dots are drawn in the pane's stack at
  /// a fixed offset from an edge, so without this the tile grows under them and
  /// whatever is against that edge — the transport controls, the weekday — sits
  /// behind them.
  static const double _dotsGutter = 26;

  @override
  Widget build(BuildContext context) => Padding(
    // Symmetric on the axis the dots are *not* on. The old inset was 8 on the
    // left against 20 on the right, which pushed every tile off the pane's
    // centre line and left the clock beside it looking closer on one side.
    padding: axis == Axis.vertical
        ? EdgeInsets.fromLTRB(
            paneFirst ? _dotsGutter : 14,
            18,
            paneFirst ? 14 : _dotsGutter,
            18,
          )
        : EdgeInsets.fromLTRB(
            14,
            paneFirst ? _dotsGutter : 18,
            14,
            paneFirst ? 18 : _dotsGutter,
          ),
    child: LayoutBuilder(
      builder: (context, bounds) => Center(
        child: AspectRatio(
          aspectRatio: (bounds.maxWidth / bounds.maxHeight).clamp(0.85, 1.35),
          child: child,
        ),
      ),
    ),
  );
}

/// The time on its own, set as large as the tile allows.
///
/// StandBy's plainest widget, and the one that earns its place: at four in the
/// morning the thing being looked for is the time, and a clock face across the
/// pane may be a design first and a readout second.
class BigTimeTile extends StatelessWidget {
  const BigTimeTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.settings,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final AppSettings settings;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final now = snapshot.now;
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);
    final is24 = settings.is24Hour;

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unit = constraints.biggest.shortestSide;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                DateFormat('EEEE').format(now).toUpperCase(),
                style: Tokens.overline.copyWith(
                  color: tint.withValues(alpha: 0.9),
                  fontSize: math.max(10, unit * 0.052),
                  letterSpacing: 2.4,
                ),
              ),
              SizedBox(height: unit * 0.02),
              // Scaled down rather than wrapped: a 12-hour clock at 10:41
              // is two glyphs wider than a 24-hour one, and a tile that
              // reflowed at eleven in the morning would be worse than one
              // whose digits are a few points smaller all day.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat(is24 ? 'HH:mm' : 'h:mm').format(now),
                      style: Tokens.display
                          .weighted(FontWeight.w300)
                          .copyWith(
                            fontSize: unit * 0.40,
                            height: 1.0,
                            letterSpacing: -unit * 0.018,
                            color: ink,
                          ),
                    ),
                    if (!is24)
                      Padding(
                        padding: EdgeInsets.only(
                          left: unit * 0.03,
                          top: unit * 0.05,
                        ),
                        child: Text(
                          DateFormat('a').format(now),
                          style: Tokens.body
                              .weighted(FontWeight.w500)
                              .copyWith(
                                fontSize: unit * 0.11,
                                height: 1.0,
                                color: muted,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(height: unit * 0.03),
              Text(
                DateFormat('d MMMM').format(now),
                style: Tokens.body.copyWith(
                  color: muted,
                  fontSize: math.max(12, unit * 0.072),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// This month as a grid, with today marked.
///
/// Every cell is derived from the date already in hand — no calendar
/// permission, no events, nothing that could arrive from outside the device.
/// What it answers is "what day of the week is the 23rd", which is the
/// question a wall calendar exists for.
class MonthTile extends StatelessWidget {
  const MonthTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final now = snapshot.now;
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);

    final first = DateTime(now.year, now.month);
    // DateTime.weekday is 1 for Monday. The grid starts on Monday, so the
    // leading blanks are simply that number minus one.
    final leading = first.weekday - 1;
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unit = constraints.biggest.shortestSide;
          final cell = math.max(9.0, unit * 0.062);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DateFormat('MMMM yyyy').format(now).toUpperCase(),
                style: Tokens.overline.copyWith(
                  color: tint.withValues(alpha: 0.9),
                  fontSize: math.max(10, unit * 0.05),
                  letterSpacing: 2.2,
                ),
              ),
              SizedBox(height: unit * 0.04),
              Expanded(
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (final label in const [
                          'M',
                          'T',
                          'W',
                          'T',
                          'F',
                          'S',
                          'S',
                        ])
                          Expanded(
                            child: Center(
                              child: Text(
                                label,
                                style: Tokens.overline.copyWith(
                                  color: muted.withValues(alpha: 0.65),
                                  fontSize: cell * 0.72,
                                  letterSpacing: 0,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    SizedBox(height: unit * 0.018),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, bounds) => GridView.count(
                          crossAxisCount: 7,
                          childAspectRatio:
                              (bounds.maxWidth / 7) /
                              (bounds.maxHeight /
                                  ((leading + daysInMonth + 6) ~/ 7)),
                          padding: EdgeInsets.zero,
                          physics: const NeverScrollableScrollPhysics(),
                          children: [
                            for (var i = 0; i < leading; i++)
                              const SizedBox.shrink(),
                            for (var day = 1; day <= daysInMonth; day++)
                              _DayCell(
                                day: day,
                                today: day == now.day,
                                ink: ink,
                                muted: muted,
                                tint: tint,
                                fontSize: cell,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.today,
    required this.ink,
    required this.muted,
    required this.tint,
    required this.fontSize,
  });

  final int day;
  final bool today;
  final Color ink;
  final Color muted;
  final Color tint;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      '$day',
      style: Tokens.body.copyWith(
        // Today reads as the one lit cell in the grid, which is the only
        // thing this tile is really being asked.
        color: today ? Colors.black : ink,
        fontSize: fontSize,
        height: 1.0,
      ),
    );

    if (!today) return Center(child: label);
    return Center(
      child: Container(
        width: fontSize * 1.9,
        height: fontSize * 1.9,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
        child: label,
      ),
    );
  }
}

/// The user's own pictures, one at a time.
///
/// Advanced off the clock tick that already exists rather than a timer of its
/// own: the index is a function of the time, so the slide changes when the
/// minute does and the tile costs nothing to hold still in between. Rotating
/// at all is also the burn-in answer — a single photograph held on an OLED
/// panel from midnight to seven is exactly the image that ghosts in.
class PhotosTile extends StatelessWidget {
  const PhotosTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.settings,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final AppSettings settings;
  final Color tint;

  /// Which slide belongs to [now], given [count] pictures and one every
  /// [everyMinutes].
  ///
  /// Derived from the clock rather than counted from whenever the tile happened
  /// to be built. That is what lets the slideshow advance off the minute tick
  /// the screen already runs — no timer of its own — and it means paging away
  /// from the tile and back does not restart the sequence.
  static int slideIndex(DateTime now, int count, int everyMinutes) {
    if (count <= 0) return 0;
    // Clamped rather than trusted: a zero would divide by nothing, and this is
    // reachable from stored settings written by an older build.
    final step = everyMinutes < AppSettings.minPhotoIntervalMinutes
        ? AppSettings.minPhotoIntervalMinutes
        : everyMinutes;
    final minutes = now.hour * 60 + now.minute;
    return (minutes ~/ step) % count;
  }

  @override
  Widget build(BuildContext context) {
    final photos = settings.albumPhotos;
    final muted = options.transform(Tokens.inkSecondary);

    if (photos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(Tokens.spaceSm),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final unit = constraints.biggest.shortestSide;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  size: unit * 0.20,
                  color: tint.withValues(alpha: 0.5),
                ),
                SizedBox(height: unit * 0.05),
                Text(
                  'Choose photos in Settings',
                  style: Tokens.body.copyWith(
                    color: muted,
                    fontSize: math.max(12, unit * 0.068),
                  ),
                ),
              ],
            );
          },
        ),
      );
    }

    final now = snapshot.now;
    final index = slideIndex(now, photos.length, settings.photoIntervalMinutes);
    final ordered = photos;
    final day =
        DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
    final shuffled = settings.standby.enabled('shuffle')
        ? ([...photos]..shuffle(math.Random(day)))
        : ordered;
    final name = shuffled[index];

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: options.transform(const Color(0xFF0A0B0F))),
          // Cross-faded, so a slide arriving in the middle of the night is a
          // change in the room's light rather than a flash.
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 700),
            child: _Slide(key: ValueKey(name), name: name, options: options),
          ),
          // The same reasoning as the album art in the music tile: a
          // photograph is the one thing on this screen whose brightness the
          // app did not choose, so it gets a scrim rather than being allowed
          // to be the brightest object in a dark room.
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x33000000),
                    Color(0x00000000),
                    Color(0x55000000),
                  ],
                  stops: [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          if (settings.standby.enabled('overlay'))
            Positioned(
              left: Tokens.spaceMd,
              right: Tokens.spaceMd,
              bottom: Tokens.spaceMd,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    (settings.is24Hour ? DateFormat.Hm() : DateFormat.jm())
                        .format(now),
                    style: Tokens.mono.copyWith(
                      fontSize: 42,
                      color: options.transform(Colors.white),
                      shadows: const [
                        Shadow(color: Colors.black, blurRadius: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (photos.length > 1 && !settings.standby.enabled('overlay'))
            Positioned(
              left: Tokens.spaceMd,
              bottom: Tokens.spaceMd,
              child: Text(
                DateFormat('EEE d MMM').format(snapshot.now).toUpperCase(),
                style: Tokens.overline.copyWith(
                  color: options
                      .transform(const Color(0xFFFFFFFF))
                      .withValues(alpha: 0.85),
                  letterSpacing: 2.0,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({super.key, required this.name, required this.options});

  final String name;
  final FaceRenderOptions options;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: FaceImageStore.resolve(name),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return const SizedBox.expand();
        return ColorFiltered(
          colorFilter: ColorFilter.mode(
            options.transform(const Color(0xFFFFFFFF)),
            BlendMode.modulate,
          ),
          child: Image.file(
            file,
            fit: BoxFit.cover,
            // The tile is a few hundred points across; a phone photograph is
            // four thousand pixels wide. Without this each slide would decode
            // at full resolution into a widget a tenth that size.
            cacheWidth: 900,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => const SizedBox.expand(),
          ),
        );
      },
    );
  }
}

/// Oversized day number with weekday and month.
class CalendarTile extends StatelessWidget {
  const CalendarTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final now = snapshot.now;
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Scale the day number to the tile so it reads as the hero element
          // whatever the display size.
          final unit = constraints.biggest.shortestSide;
          final daySize = unit * 0.52;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Weekday on top in the accent, the way every calendar app
              // since the paper ones has arranged it: what day it is, then
              // which one of the month, then which month.
              TileLabel(
                DateFormat('EEEE').format(now).toUpperCase(),
                unit: unit,
                color: tint,
              ),
              SizedBox(height: unit * 0.01),
              Text(
                DateFormat('d').format(now),
                style: Tokens.display
                    .weighted(FontWeight.w200)
                    .copyWith(
                      fontSize: daySize,
                      height: 1.0,
                      letterSpacing: -daySize * 0.045,
                      color: ink,
                    ),
              ),
              SizedBox(height: unit * 0.02),
              Text(
                DateFormat('MMMM yyyy').format(now),
                style: Tokens.body.copyWith(
                  color: muted,
                  fontSize: math.max(12, unit * 0.075),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Charge percentage as a ring, with an explicit charging state.
class BatteryTile extends StatelessWidget {
  const BatteryTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final percent = snapshot.batteryPercent;
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);

    // Green while charging, amber when low, otherwise the face's own accent —
    // so the color itself carries the state before you read the number.
    final ringColor = snapshot.isCharging
        ? options.transform(const Color(0xFF5BE58A))
        : (percent != null && percent <= 20)
        ? options.transform(Tokens.accentWarm)
        : tint;

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, outer) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TileLabel(
              snapshot.isCharging ? 'CHARGING' : 'BATTERY',
              unit: outer.biggest.shortestSide,
              color: ringColor,
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final unit = constraints.biggest.shortestSide;
                  return Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: CustomPaint(
                        painter: _BatteryRingPainter(
                          fraction: (percent ?? 0) / 100,
                          color: ringColor,
                          trackColor: muted.withValues(alpha: 0.16),
                        ),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    percent?.toString() ?? '--',
                                    style: Tokens.display
                                        .weighted(FontWeight.w300)
                                        .copyWith(
                                          fontSize: unit * 0.34,
                                          height: 1.0,
                                          color: ink,
                                        ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '%',
                                      style: Tokens.body
                                          .weighted(FontWeight.w400)
                                          .copyWith(
                                            fontSize: unit * 0.13,
                                            height: 1.0,
                                            color: muted,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatteryRingPainter extends CustomPainter {
  const _BatteryRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.075;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - stroke) / 2,
    );

    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = trackColor,
    );

    if (fraction <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_BatteryRingPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// Small analog companion dial with a live seconds readout.
class AnalogTile extends StatelessWidget {
  const AnalogTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unit = constraints.biggest.shortestSide;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TileLabel(
                DateFormat('EEE d').format(snapshot.now).toUpperCase(),
                unit: unit,
                color: tint,
              ),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(
                      painter: _MiniDialPainter(
                        now: snapshot.now,
                        handColor: ink,
                        accent: tint,
                        tickColor: muted.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The small uppercase heading every tile carries.
///
/// Sized off the tile rather than fixed, because these tiles are drawn at
/// anything from a 150px preview card to a 950px pane on a docked phone, and
/// an 11pt label on the latter is a smudge in the corner.
class TileLabel extends StatelessWidget {
  const TileLabel(this.text, {super.key, required this.unit, this.color});

  final String text;
  final double unit;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Tokens.overline.copyWith(
      color: (color ?? Tokens.inkTertiary).withValues(alpha: 0.9),
      fontSize: math.max(10, unit * 0.050),
      letterSpacing: math.max(1.6, unit * 0.011),
    ),
  );
}

/// The seconds, big, over a ring that empties across the minute.
///
/// The one tile that genuinely needs a 1 Hz tick, which is why the setting
/// that turns it on says so and why the ambient screen raises its own rate
/// only while this is among the chosen tiles.
class SecondsTile extends StatelessWidget {
  const SecondsTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final now = snapshot.now;
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unit = constraints.biggest.shortestSide;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TileLabel('SECONDS', unit: unit, color: tint),
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(
                      painter: _SweepPainter(
                        // Drains rather than fills, so the ring is emptiest at
                        // the moment the minute turns over.
                        fraction: 1.0 - now.second / 60.0,
                        color: tint,
                        trackColor: muted.withValues(alpha: 0.16),
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              now.second.toString().padLeft(2, '0'),
                              style: Tokens.mono.copyWith(
                                fontSize: unit * 0.42,
                                height: 1.0,
                                color: ink,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                DateFormat('HH:mm').format(now),
                style: Tokens.body.copyWith(
                  color: muted,
                  fontSize: math.max(11, unit * 0.062),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Two bars: how far through today, and how far through the year.
///
/// Both are pure arithmetic on the date already in hand, and both change
/// slowly enough that a minute tick renders them exactly.
class YearProgressTile extends StatelessWidget {
  const YearProgressTile({
    super.key,
    required this.snapshot,
    required this.options,
    required this.tint,
  });

  final ClockSnapshot snapshot;
  final FaceRenderOptions options;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final now = snapshot.now;
    final ink = options.transform(Tokens.inkPrimary);
    final muted = options.transform(Tokens.inkSecondary);

    final dayFraction =
        (now.hour * 3600 + now.minute * 60 + now.second) / 86400.0;

    // Counted against this year's own length so a leap year is not off by a
    // day for eleven months.
    final startOfYear = DateTime(now.year);
    final daysInYear = DateTime(now.year + 1).difference(startOfYear).inDays;
    final yearFraction =
        now.difference(startOfYear).inMinutes / (daysInYear * 1440.0);

    return Padding(
      padding: const EdgeInsets.all(Tokens.spaceSm),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final unit = constraints.biggest.shortestSide;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TileLabel('${now.year}', unit: unit, color: tint),
              SizedBox(height: unit * 0.04),
              Text(
                '${(yearFraction * 100).toStringAsFixed(1)}%',
                style: Tokens.display
                    .weighted(FontWeight.w200)
                    .copyWith(
                      fontSize: unit * 0.30,
                      height: 1.0,
                      letterSpacing: -unit * 0.012,
                      color: ink,
                    ),
              ),
              SizedBox(height: unit * 0.07),
              _ProgressBar(
                label: 'YEAR',
                fraction: yearFraction,
                color: tint,
                trackColor: muted.withValues(alpha: 0.16),
                labelColor: muted,
                unit: unit,
              ),
              SizedBox(height: unit * 0.05),
              _ProgressBar(
                label: 'TODAY',
                fraction: dayFraction,
                color: tint.withValues(alpha: 0.55),
                trackColor: muted.withValues(alpha: 0.16),
                labelColor: muted,
                unit: unit,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.label,
    required this.fraction,
    required this.color,
    required this.trackColor,
    required this.labelColor,
    required this.unit,
  });

  final String label;
  final double fraction;
  final Color color;
  final Color trackColor;
  final Color labelColor;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final height = math.max(4.0, unit * 0.032);
    // `Expanded` needs whole numbers, so the fraction is carried as thousandths
    // — fine enough that a bar never visibly snaps as it fills. Clamped away
    // from a flex of zero on the empty side, which would make an almost-full
    // bar look completely full.
    final filled = (fraction.clamp(0.0, 1.0) * 1000).round().clamp(0, 999);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Tokens.overline.copyWith(
            color: labelColor,
            fontSize: math.max(8, unit * 0.042),
            letterSpacing: 2.0,
          ),
        ),
        SizedBox(height: unit * 0.022),
        ClipRRect(
          borderRadius: BorderRadius.circular(height),
          child: SizedBox(
            height: height,
            child: Row(
              // Stretch, or the childless `ColoredBox`es take the smallest
              // height the loose cross-axis constraints allow — which is zero,
              // and the bar paints nothing at all.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: filled,
                  child: ColoredBox(color: color),
                ),
                Expanded(
                  flex: 1000 - filled,
                  child: ColoredBox(color: trackColor),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Ring drawn from the top, used by the seconds tile.
///
/// Deliberately thinner than the battery ring: this one surrounds a number
/// that is the point of the tile, where the battery's ring *is* the tile.
class _SweepPainter extends CustomPainter {
  const _SweepPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.038;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - stroke) / 2,
    );

    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = trackColor,
    );

    if (fraction <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * fraction.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_SweepPainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// A proper dial, with everything sized off its own radius.
///
/// The hands used to be 3.4 and 2.4 logical pixels wide whatever the dial was.
/// That reads fine on the 150px preview card it was drawn against and turns
/// into two scratches on a 950px nightstand pane, which is the size this
/// actually gets. Nothing here is an absolute measurement any more.
class _MiniDialPainter extends CustomPainter {
  const _MiniDialPainter({
    required this.now,
    required this.handColor,
    required this.accent,
    required this.tickColor,
  });

  final DateTime now;
  final Color handColor;
  final Color accent;
  final Color tickColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 * 0.94;
    if (radius <= 0) return;

    final tickPaint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 12; i++) {
      final angle = (i * 30) * math.pi / 180 - math.pi / 2;
      final major = i % 3 == 0;
      // The quarters are longer and brighter, so the dial can be read at a
      // glance from across a room without carrying numerals.
      tickPaint
        ..strokeWidth = radius * (major ? 0.035 : 0.016)
        ..color = major ? tickColor : tickColor.withValues(alpha: 0.45);
      final inner = radius * (major ? 0.80 : 0.87);
      canvas.drawLine(
        center + Offset(math.cos(angle), math.sin(angle)) * inner,
        center + Offset(math.cos(angle), math.sin(angle)) * (radius * 0.95),
        tickPaint,
      );
    }

    final minute = now.minute + now.second / 60.0;
    final hour = (now.hour % 12) + minute / 60.0;

    void hand(double turns, double length, double width, Color color) {
      final angle = turns * 2 * math.pi - math.pi / 2;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        // A short tail past the pin, which is what makes a drawn dial read as
        // a mechanism rather than as two spokes.
        center - direction * (radius * 0.13),
        center + direction * (radius * length),
        Paint()
          ..color = color
          ..strokeWidth = radius * width
          ..strokeCap = StrokeCap.round,
      );
    }

    hand(hour / 12, 0.52, 0.062, handColor);
    hand(minute / 60, 0.78, 0.042, handColor.withValues(alpha: 0.85));

    // Pin: a filled disc in the accent, cored out in the tile's own dark so
    // the two hands do not merge into a blob where they cross.
    canvas.drawCircle(center, radius * 0.055, Paint()..color = accent);
    canvas.drawCircle(
      center,
      radius * 0.022,
      Paint()..color = const Color(0xFF07080B),
    );
  }

  @override
  bool shouldRepaint(_MiniDialPainter old) =>
      old.now.minute != now.minute ||
      old.now.hour != now.hour ||
      old.handColor != handColor ||
      old.tickColor != tickColor ||
      old.accent != accent;
}
