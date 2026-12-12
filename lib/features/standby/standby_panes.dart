import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

/// Share of the display the widget pane takes while it shares it with a clock.
const double kWidgetPaneFraction = 0.42;

/// The furthest along the swipe the panes go: clock alone, both, widget alone.
const double kMaxReveal = 2.0;

/// The clock and its companion pane, and the geometry that moves between them.
///
/// One horizontal swipe walks three stops, in this order:
///
/// ```
///   0                    1                       2
///   ┌──────────┐         ┌───────┬────┐          ┌──────────┐
///   │  09:41   │   ──▸   │ 09:41 │ 87%│    ──▸   │   87%    │
///   └──────────┘         └───────┴────┘          └──────────┘
///     clock                  both                  widget
/// ```
///
/// The middle stop is the arrangement this screen has always had; the two ends
/// give either pane the whole display. Each pane still pages vertically and
/// independently — that is what the other axis is for.
///
/// Every stop is `Positioned` children of one `Stack`, in both orientations,
/// and that is not a stylistic choice. The panes used to be a `Column` upright
/// and a `Row` on their side, and because those are different widget types
/// Flutter tore the subtree down and rebuilt it every time the display turned:
/// new `Scrollable`s, fresh `PageController` positions, and a clock that came
/// back on its first face. One `Stack` throughout keeps the element tree alive
/// across a rotation, and with it the page each pane was on.
class StandbyPanes extends StatelessWidget {
  const StandbyPanes({
    super.key,
    required this.reveal,
    required this.clockBuilder,
    required this.widgetBuilder,
    this.fraction = kWidgetPaneFraction,
    this.widgetFirst = false,
  });

  /// Where along the three stops the panes are, 0–[kMaxReveal]. Driven by the
  /// swipe while a finger is down and by a spring to the nearest stop after it
  /// lifts.
  final Animation<double> reveal;

  /// Handed the reveal clamped to 0–1, so the face can be drawn a little larger
  /// while it has the display to itself and give the size back as the pane
  /// arrives, rather than jumping a step at the end of the swipe.
  ///
  /// Called only while the clock is at least partly on screen.
  final Widget Function(BuildContext context, double reveal) clockBuilder;

  /// Null when there are no tiles to show, which also stops the swipe leaving
  /// the first stop.
  ///
  /// Called only while the pane is at least partly on screen: a closed pane is
  /// out of the tree entirely, so it costs no layout and no paint on a display
  /// that will sit in that state for hours.
  final WidgetBuilder? widgetBuilder;

  final double fraction;
  final bool widgetFirst;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side reads well only while the display is wider than it is
        // tall. Upright the same split would squeeze the clock into a narrow
        // column, so the pane arrives from the bottom instead — the same idea
        // along the other axis.
        final stacked = constraints.maxHeight > constraints.maxWidth;
        final main = stacked ? constraints.maxHeight : constraints.maxWidth;
        final cross = stacked ? constraints.maxWidth : constraints.maxHeight;

        double position(double start, double extent) =>
            widgetFirst ? main - start - extent : start;

        /// Positions a pane along the main axis and stretches it across.
        Widget place(double start, double extent, Widget child) => Positioned(
          left: stacked ? 0 : position(start, extent),
          top: stacked ? position(start, extent) : 0,
          width: stacked ? cross : extent,
          height: stacked ? extent : cross,
          child: child,
        );

        return AnimatedBuilder(
          animation: reveal,
          builder: (context, _) {
            final t = widgetBuilder == null
                ? 0.0
                : reveal.value.clamp(0.0, kMaxReveal);

            // Split at the middle stop, where the two panes are adjacent and
            // together fill the display. Before it the widget pane slides in
            // from the trailing edge at its final size; after it the clock
            // slides off the leading edge at *its* final size while the widget
            // pane grows into the space. Both halves agree at t == 1, which is
            // what keeps the whole swipe continuous.
            final double clockStart;
            final double clockExtent;
            final double paneStart;
            final double paneExtent;

            if (t <= 1) {
              paneExtent = main * fraction;
              clockStart = 0;
              clockExtent = main - paneExtent * t;
              paneStart = clockExtent;
            } else {
              final u = t - 1;
              clockExtent = main * (1 - fraction);
              paneExtent = lerpDouble(main * fraction, main, u)!;
              paneStart = lerpDouble(clockExtent, 0, u)!;
              // Follows the pane rather than being computed from the edge, so
              // the two never separate or overlap mid-travel.
              clockStart = paneStart - clockExtent;
            }

            return Stack(
              children: [
                // Gone once it is entirely off the leading edge. A pane that is
                // only clipped away is still laid out and still painted, every
                // frame, for hours.
                if (clockStart + clockExtent > 0)
                  place(
                    clockStart,
                    clockExtent,
                    clockBuilder(context, t.clamp(0.0, 1.0)),
                  ),

                if (t > 0)
                  place(paneStart, paneExtent, widgetBuilder!(context)),
              ],
            );
          },
        );
      },
    );
  }
}
