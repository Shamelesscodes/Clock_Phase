import 'package:flutter/widgets.dart';

import '../theme/tokens.dart';

/// Minimal page indicator for the ambient panes.
///
/// Sized and dimmed to be legible up close and to vanish from across a room,
/// so it never competes with the clock it sits beside. The active dot stretches
/// rather than growing, which reads at a glance without adding a second color.
///
/// Laid out along the axis its pane actually pages on, because a row of dots
/// under a pane you swipe up and down is pointing the wrong way — it says the
/// pages are side by side when they are stacked.
class PageDots extends StatelessWidget {
  const PageDots({
    super.key,
    required this.count,
    required this.active,
    this.axis = Axis.horizontal,
    this.color = Tokens.inkSecondary,
  });

  final int count;
  final int active;

  /// The direction the pages move in, not the direction the dots are drawn:
  /// they are the same thing, which is the point.
  final Axis axis;

  final Color color;

  /// Long side of the active dot; the others are [_dot] square.
  static const double _run = 14;
  static const double _dot = 4;

  @override
  Widget build(BuildContext context) {
    if (count <= 1) return const SizedBox.shrink();

    final vertical = axis == Axis.vertical;

    final dots = [
      for (var i = 0; i < count; i++)
        Container(
          width: vertical ? _dot : (i == active ? _run : _dot),
          height: vertical ? (i == active ? _run : _dot) : _dot,
          margin: vertical
              ? const EdgeInsets.symmetric(vertical: 2.5)
              : const EdgeInsets.symmetric(horizontal: 2.5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: i == active ? 0.55 : 0.22),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
    ];

    return vertical
        ? Column(mainAxisAlignment: MainAxisAlignment.center, children: dots)
        : Row(mainAxisAlignment: MainAxisAlignment.center, children: dots);
  }
}
