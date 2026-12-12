"""Generates the Seven Segment face YAML.

A 7-segment digit is 7 polygons, and a *ghosted* one is 14 — the unlit layer
underneath is what makes it read as a real LCD rather than as drawn numerals.
Four digits is 56 polygons, which is not something to type by hand and get
right; the segment geometry and the lit-digit tables are the actual source, so
they live here and the YAML is output.

    python tool/gen_seven_segment.py

Writes `assets/faces/seven_segment.yaml` directly rather than to stdout, so
the box-drawing characters in its comments do not have to survive whatever
code page the console happens to be using.
"""

import io
import sys

# ── digit geometry, in the 0..1 space of each digit's square bounds ──────────
#
# The bounds are square (widthRatio/heightRatio of 0 makes the renderer fall
# back to radiusRatio * shortestSide for both), so these coordinates keep their
# proportions on any display aspect. A digit cell that stretched with the
# screen would thicken its vertical segments and thin its horizontal ones.

L, R = 0.28, 0.72           # left and right edges of the digit ink
T, M, B = 0.03, 0.50, 0.97  # top, middle and bottom rails
TH = 0.125                  # segment thickness

H = TH / 2

# Perpendicular gap between two neighbouring segments.
#
# This is the detail that decides whether the drawing reads as a real panel.
# Every segment is a hexagon mitred at 45 degrees, and two neighbours mitred
# that way meet exactly at a point when their tips reach the corner — so the
# horizontal and the vertical fuse into one continuous stroke and a "0" comes
# out as a rounded rectangle rather than as six lit cells.
#
# Pulling each tip back by H is what puts them tip to tip; anything beyond that
# opens the gap. Hence the tip inset below: half a thickness to reach the
# corner, plus the diagonal component of the gap being asked for.
#
# Kept small, and deliberately smaller than the 0.038 it was briefly grown to.
# The inset is `H + GAP/root2`, so it is dominated by half the stroke — which
# means every increase in thickness already shortens every segment on its own,
# and widening the gap on top of that shortens them twice. The digits came out
# stubby: full-height boxes with short fat bars rattling around inside them.
# A tight seam is also simply what a real panel looks like.
GAP = 0.014
K = H + GAP / (2 ** 0.5)


def horizontal(cy):
    """A horizontal segment: a hexagon mitred to 45 degrees at both ends."""
    x0, x1 = L + K, R - K
    return [
        (x0 + H, cy - H), (x1 - H, cy - H), (x1, cy),
        (x1 - H, cy + H), (x0 + H, cy + H), (x0, cy),
    ]


def vertical(cx, y0, y1):
    """A vertical segment, mitred the same way."""
    y0, y1 = y0 + K, y1 - K
    return [
        (cx, y0), (cx + H, y0 + H), (cx + H, y1 - H),
        (cx, y1), (cx - H, y1 - H), (cx - H, y0 + H),
    ]


# Named the conventional way, so the lit-digit tables below can be checked
# against any 7-segment reference.
SEGMENTS = {
    'a': horizontal(T + H),
    'b': vertical(R - H, T, M),
    'c': vertical(R - H, M, B),
    'd': horizontal(B - H),
    'e': vertical(L + H, M, B),
    'f': vertical(L + H, T, M),
    'g': horizontal(M),
}

# Which digit values light each segment.
LIT = {
    'a': [0, 2, 3, 5, 6, 7, 8, 9],
    'b': [0, 1, 2, 3, 4, 7, 8, 9],
    'c': [0, 1, 3, 4, 5, 6, 7, 8, 9],
    'd': [0, 2, 3, 5, 6, 8, 9],
    'e': [0, 2, 6, 8],
    'f': [0, 4, 5, 6, 8, 9],
    'g': [2, 3, 4, 5, 6, 8, 9],
}

# ── layout ──────────────────────────────────────────────────────────────────
#
# Half a digit cell, in pixels, as an expression the renderer evaluates per
# frame. Everything else on the face is a multiple of it.
#
# This is what stops the panel crowding itself. A cell sized off the shorter
# side alone (the previous `radiusRatio: 0.32`) keeps its proportions, but the
# digits were *spaced* across the width — so on a dock pane with the widget
# column beside it, four cells sized for a 1080px height had to fit into
# 1357px of width, and they overlapped. Taking the smaller of the two limits
# means the digits shrink to fit the narrower axis instead of colliding.
#
# Raised along with the tighter spacing below. The readout was legible at arm's
# length and not from a nightstand, which is the distance this face is actually
# read at; four digits set small, thin, and far apart is the combination that
# made it hard work.
#
#   0.207 * width   keeps the whole readout inside 91% of the width
#   0.385 * height  keeps the digit ink inside 73% of the height
#
# The width limit is the one that binds on any pane wider than it is tall, which
# is every arrangement this face is actually read in — so the way to make the
# digits taller is to give the row less horizontal work to do, which is what the
# tightened pitch below is for. Raising the height limit alone does nothing.
CELL = 'min(0.207*canvas.width, 0.385*canvas.height)'

# Digit centres, as multiples of the half-cell, measured from the middle of the
# canvas. The inner pair straddles the colon; the outer pair sits 1.30 ink
# widths further out, an ink width being 0.88 of the half-cell.
# Pulled in from 0.7568 / 1.9008, which spaced neighbours 1.30 ink widths apart
# and set the four digits reading as four separate objects rather than as one
# readout. 1.24 groups them the way a real panel does.
#
# It does not go further than that: the digits must still not touch, and the
# face test holds the pitch above 1.15 ink widths for exactly that reason. At
# 1.18 there is 4% of margin left, and the room bought is what lets the cell —
# and so the height of every digit — grow.
INNER = 0.7100
OUTER = 1.7484

# Static fallbacks, used by anything that reads the geometry without evaluating
# the bindings, and by the renderer if an expression ever fails to compile.
RADIUS = 0.30
CENTRE_Y = 0.55

INK = '#111111'
GHOST_OPACITY = 0.17

# Left to right. Each digit is driven by one whitelisted expression variable.
DIGITS = [
    ('h1', -OUTER, 0.5 - 0.32, 'time.hourTens'),
    ('h2', -INNER, 0.5 - 0.13, 'time.hourOnes'),
    ('m1', INNER, 0.5 + 0.13, 'time.minuteTens'),
    ('m2', OUTER, 0.5 + 0.32, 'time.minuteOnes'),
]


def points_yaml(points, indent):
    pad = ' ' * indent
    return '\n'.join(f'{pad}- [{x:.4f}, {y:.4f}]' for x, y in points)


def segment(element_id, offset, fallback_x, points, opacity, expression=None):
    out = [
        f'  - type: SHAPE',
        f'    id: {element_id}',
        f'    shapeType: POLYGON',
        f'    x: {fallback_x:.4f}',
        f'    y: {CENTRE_Y}',
        # Both zero on purpose: it is what selects the square, aspect-stable
        # bounds derived from radiusRatio instead of the canvas dimensions.
        f'    widthRatio: 0.0',
        f'    heightRatio: 0.0',
        f'    radiusRatio: {RADIUS}',
        f"    fill: '{INK}'",
        f"    color: '{INK}'",
        f'    opacity: {opacity}',
        f'    points:',
        points_yaml(points, 6),
        f'    bindings:',
        f"      x: '=0.5 {'+' if offset >= 0 else '-'} {abs(offset)}*{CELL}/canvas.width'",
        f"      radiusRatio: '={CELL}/canvas.shortestSide'",
    ]
    if expression:
        out += [f"      visible: '={expression}'"]
    return '\n'.join(out)


def lit_expression(variable, values):
    """`(v==0)+(v==2)+…` — nonzero exactly when the digit lights this segment.

    The expression language has no boolean OR, but a comparison yields 1 or 0
    and `visible` only asks whether the result is above zero, so a sum of
    equality tests is the idiomatic set membership test here.
    """
    return '+'.join(f'({variable}=={v})' for v in values)


def main():
    print(f"""# OpenClock face — hand-written, and generated by tool/gen_seven_segment.py
#
# A real 7-segment display: each digit is 7 polygons drawn twice. The lower
# copy is always painted at {GHOST_OPACITY:.0%} — those are the unlit segments, and they are
# the whole point. The upper copy carries a `visible` expression that is
# nonzero only for the digit values that light that segment.
#
# Segment naming is the conventional one:
#
#      --a--
#     |     |
#     f     b
#     |     |
#      --g--
#     |     |
#     e     c
#     |     |
#      --d--
#
# Every cell binds its size and its position to the canvas rather than fixing
# them, so the four digits shrink to fit whichever axis runs out first. Sized
# off the shorter side alone they collided on a dock pane, where the clock has
# the height of the display but only 58% of its width.

schemaVersion: 1
id: seven_segment
name: Seven Segment
author:
  name: OpenClock Core
  id: core-01
version: 2.0.0
description: A real LCD panel — every segment faintly present, the lit ones black over the top.
license: MIT
previewStyle: DIGITAL

background:
  type: solid
  color: '#E9E9E7'

elements:""")

    # Ghost layer first: every segment of every digit, always painted. Listed
    # before the lit layer because elements paint in document order.
    for name, offset, fallback_x, _ in DIGITS:
        print(f'\n  # ── {name}: unlit segments ' + '─' * 34)
        for key, points in SEGMENTS.items():
            print()
            print(
                segment(
                    f'ghost_{name}_{key}',
                    offset,
                    fallback_x,
                    points,
                    GHOST_OPACITY,
                )
            )

    for name, offset, fallback_x, variable in DIGITS:
        print(f'\n  # ── {name}: lit segments, driven by {variable} ' + '─' * 8)
        for key, points in SEGMENTS.items():
            print()
            print(
                segment(
                    f'lit_{name}_{key}',
                    offset,
                    fallback_x,
                    points,
                    1.0,
                    lit_expression(variable, LIT[key]),
                )
            )

    # The colon and the header ride the same half-cell, so the whole face
    # scales as one thing rather than drifting apart as the canvas changes.
    colon_offset = 0.375
    print('\n  # ── colon and readouts ' + '─' * 38)
    for index, sign in enumerate(('-', '+')):
        print(f"""
  - type: SHAPE
    id: colon_{index}
    shapeType: CIRCLE
    x: 0.5
    y: {CENTRE_Y + (colon_offset * RADIUS if sign == '+' else -colon_offset * RADIUS):.4f}
    widthRatio: 0.0
    heightRatio: 0.0
    radiusRatio: 0.0197
    fill: '{INK}'
    color: '{INK}'
    opacity: 1.0
    bindings:
      y: '={CENTRE_Y} {sign} {colon_offset}*{CELL}/canvas.height'
      radiusRatio: '=0.0656*{CELL}/canvas.shortestSide'""")

    # 1.22 half-cells above the centre: the digit ink reaches 0.94 of one, so
    # this clears it by a little under a third of a cell whatever size the
    # cells came out at.
    header_y = f"'={CENTRE_Y} - 1.22*{CELL}/canvas.height'"
    print(f"""
  - type: TIME
    id: meridiem
    x: 0.443
    y: {CENTRE_Y - 1.22 * RADIUS:.4f}
    color: '{INK}'
    fontSizeSp: 15
    fontFamily: MONOSPACE
    fontWeight: BOLD
    format12h: a
    format24h: a
    showSeconds: false
    letterSpacing: 2.0
    opacity: 0.9
    align: CENTER
    bindings:
      y: {header_y}

  - type: BATTERY
    id: battery
    x: 0.565
    y: {CENTRE_Y - 1.22 * RADIUS:.4f}
    color: '{INK}'
    fontSizeSp: 14
    fontFamily: MONOSPACE
    fontWeight: BOLD
    showPercentage: true
    showIcon: true
    opacity: 0.9
    align: CENTER
    bindings:
      y: {header_y}

metadata:
  category: Retro
  theme: Light
  builtIn: 'true'
  orientation: landscape
  tags: lcd, seven-segment, ghost, retro""")


OUTPUT = 'assets/faces/seven_segment.yaml'

if __name__ == '__main__':
    buffer = io.StringIO()
    stdout, sys.stdout = sys.stdout, buffer
    try:
        main()
    finally:
        sys.stdout = stdout

    with open(OUTPUT, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write(buffer.getvalue())
    print(f'wrote {OUTPUT}')
