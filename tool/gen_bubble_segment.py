"""Generates the Bubble Segment face YAML.

A seven-segment display drawn with a compass. Each digit is two whole rings,
one above the other, overlapping so that each rim just grazes the other ring's
hole. The overlap is the lens through the middle of the digit, and every
segment is a piece of those two rings:

         a = the middle band above the upper hole, plus the top-left shoulder
         b = the whole right band of the upper ring, lens tip included
         c = the right band of the lower ring, outside the upper ring
         d = a, mirrored
         e = the lower ring's left band above its shoulder, lens tip included
         f = the upper ring's left band below its shoulder, outside the lower ring
         g = the middle band between the two holes

The face is written the way the geometry is thought about, with the renderer
doing the rest:

    - each ring is one PATH of true arcs: an outer circle and a hole;
    - each segment is its ring with a `clipPath` — the band or wedge it owns;
    - every piece carries the same `cutPath`, the rules: two verticals
      tangent to the holes, a diagonal on each left shoulder, and each rim
      where it runs through the other ring. A cut is a real gap, so the
      background shows through it whatever the background is.

Outlines and sizing formulas are defined once, in the face's `paths:` and
`variables:` blocks, and referred to as `@name` and `var.name`.

Every digit is drawn twice: its whole silhouette at 17%, always present, and
then the lit segments over it. The hour follows the app's 12/24-hour setting
through `time.is24Hour`: a 24-hour clock keeps its leading zero, and a 12-hour
one drops the whole first digit, ghost included, while the hour is one figure.

    python tool/gen_bubble_segment.py

Writes `assets/faces/bubble_segment.yaml`.
"""

import io
import math
import sys

# ── ring geometry, in the 0..1 box of each digit ─────────────────────────────

# Total ink height: three rims and one hole, which fixes the outer radius.
INK_H = 0.96

# The hole as a fraction of the outer radius.
RIN_FRAC = 0.44

R_OUT = INK_H / (3 + RIN_FRAC)
R_IN = RIN_FRAC * R_OUT

# Centre to centre. At this distance each rim touches the other ring's hole.
RING_D = R_OUT + R_IN

CX = 0.5
CY_TOP = 0.5 - RING_D / 2
CY_BOT = 0.5 + RING_D / 2

# Shoulder diagonals, in degrees off the horizontal.
CUT_DEG = 22.0

# Width of every cut.
RULE = 0.013

# The vertical rules sit with their inner edge on the holes.
XC = R_IN + RULE / 2

# Where a shoulder diagonal crosses its vertical rule, from its ring's centre.
T0 = XC / math.cos(math.radians(CUT_DEG))

# Screen angle (0 to the right, clockwise because y grows downwards) at which
# the two rims cross.
BETA = math.degrees(math.asin(RING_D / 2 / R_OUT))

LIT = {
    'a': [0, 2, 3, 5, 6, 7, 8, 9],
    'b': [0, 1, 2, 3, 4, 7, 8, 9],
    'c': [0, 1, 3, 4, 5, 6, 7, 8, 9],
    'd': [0, 2, 3, 5, 6, 8, 9],
    'e': [0, 2, 6, 8],
    'f': [0, 4, 5, 6, 8, 9],
    'g': [2, 3, 4, 5, 6, 8, 9],
}

GROUND = '#EE3B2E'
INK = '#FFFFFF'
BLACK = '#000000'
GHOST_OPACITY = 0.17

# ── path data ───────────────────────────────────────────────────────────────


def num(value):
    text = f'{value:.4f}'.rstrip('0').rstrip('.')
    return '0' if text in ('', '-0') else text


def pt(x, y):
    return f'{num(x)} {num(y)}'


def polar(cy, r, deg):
    a = math.radians(deg)
    return (CX + r * math.cos(a), cy + r * math.sin(a))


def polygon(points):
    """A closed outline, turned clockwise on screen.

    Every region in a clip or a cut is written the same way round, so where two
    of them overlap they add up rather than cancelling into a hole."""
    area = sum(x0 * y1 - x1 * y0
               for (x0, y0), (x1, y1) in zip(points, points[1:] + points[:1]))
    if area < 0:
        points = points[::-1]
    return 'M' + ' L'.join(pt(x, y) for x, y in points) + ' Z'


def circle(cx, cy, r, clockwise=True):
    s = 1 if clockwise else 0
    return (f'M{pt(cx + r, cy)} A{num(r)} {num(r)} 0 1 {s} {pt(cx - r, cy)} '
            f'A{num(r)} {num(r)} 0 1 {s} {pt(cx + r, cy)} Z')


def rect(x0, y0, x1, y1):
    return polygon([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])


def bar(p0, p1, width):
    """A rectangle `width` wide along the line from p0 to p1."""
    (x0, y0), (x1, y1) = p0, p1
    length = math.hypot(x1 - x0, y1 - y0)
    nx = -(y1 - y0) / length * width / 2
    ny = (x1 - x0) / length * width / 2
    return polygon([(x0 + nx, y0 + ny), (x1 + nx, y1 + ny),
                    (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)])


def wedge(p0, deg1, deg2):
    """Everything between two rays from p0, out past the digit's box. The rays
    must be less than a half turn apart."""
    k = 3.0
    d1 = (math.cos(math.radians(deg1)), math.sin(math.radians(deg1)))
    d2 = (math.cos(math.radians(deg2)), math.sin(math.radians(deg2)))
    x, y = p0
    return polygon([
        (x, y),
        (x + k * d1[0], y + k * d1[1]),
        (x + k * (d1[0] + d2[0]), y + k * (d1[1] + d2[1])),
        (x + k * d2[0], y + k * d2[1]),
    ])


def rim_strip(cy, start, end):
    """A band one rule wide along a ring's rim, clockwise from `start` to `end`."""
    ro, ri = R_OUT + RULE / 2, R_OUT - RULE / 2
    large = 1 if end - start > 180 else 0
    return (f'M{pt(*polar(cy, ro, start))} '
            f'A{num(ro)} {num(ro)} 0 {large} 1 {pt(*polar(cy, ro, end))} '
            f'L{pt(*polar(cy, ri, end))} '
            f'A{num(ri)} {num(ri)} 0 {large} 0 {pt(*polar(cy, ri, start))} Z')


# Where each shoulder diagonal meets its vertical rule.
SHOULDER_TOP = polar(CY_TOP, T0, 180 + CUT_DEG)
SHOULDER_BOT = polar(CY_BOT, T0, 180 - CUT_DEG)
UP, DOWN = 270, 90

DIGIT_PATHS = {
    'ring_top': circle(CX, CY_TOP, R_OUT) + ' ' + circle(CX, CY_TOP, R_IN, clockwise=False),
    'ring_bottom': circle(CX, CY_BOT, R_OUT) + ' ' + circle(CX, CY_BOT, R_IN, clockwise=False),
    'rings': '@ring_top @ring_bottom',
    'disc_top': circle(CX, CY_TOP, R_OUT),
    'disc_bottom': circle(CX, CY_BOT, R_OUT),
    'rules': ' '.join([
        bar((CX - XC, CY_TOP - R_OUT), (CX - XC, CY_BOT + R_OUT), RULE),
        bar((CX + XC, CY_TOP - R_OUT), (CX + XC, CY_BOT + R_OUT), RULE),
        bar(SHOULDER_TOP, polar(CY_TOP, R_OUT + RULE, 180 + CUT_DEG), RULE),
        bar(SHOULDER_BOT, polar(CY_BOT, R_OUT + RULE, 180 - CUT_DEG), RULE),
        # The upper rim through the lower ring, and the other way round.
        rim_strip(CY_TOP, BETA, 180 - BETA),
        rim_strip(CY_BOT, 180 + BETA, 360 - BETA),
    ]),
    # The side pieces that stop at the other ring are cut by it as well.
    'rules_and_disc_top': '@rules @disc_top',
    'rules_and_disc_bottom': '@rules @disc_bottom',
    'band_left_top': rect(CX - XC, -2, CX + XC, CY_TOP) + ' ' + wedge(SHOULDER_TOP, 180 + CUT_DEG, UP),
    'band_right': rect(CX + XC, -2, 3, 3),
    'band_left_bottom': rect(CX - XC, CY_BOT, CX + XC, 3) + ' ' + wedge(SHOULDER_BOT, 180 - CUT_DEG, DOWN),
    'shoulder_bottom_up': wedge(SHOULDER_BOT, 180 - CUT_DEG, UP),
    'shoulder_top_down': wedge(SHOULDER_TOP, 180 + CUT_DEG, DOWN),
    'waist': rect(CX - XC, CY_TOP, CX + XC, CY_BOT),
}

SEGMENTS = {
    #     outline,        clip,                   cut
    'a': ('@ring_top', '@band_left_top', '@rules'),
    'b': ('@ring_top', '@band_right', '@rules'),
    'c': ('@ring_bottom', '@band_right', '@rules_and_disc_top'),
    'd': ('@ring_bottom', '@band_left_bottom', '@rules'),
    'e': ('@ring_bottom', '@shoulder_bottom_up', '@rules'),
    'f': ('@ring_top', '@shoulder_top_down', '@rules_and_disc_bottom'),
    'g': ('@rings', '@waist', '@rules'),
}

# ── layout ──────────────────────────────────────────────────────────────────

VARIABLES = {
    # Half a digit cell in pixels. Taking the smaller of a width and a height
    # limit is what stops four digits colliding on a narrow dock pane.
    'cell': 'min(0.170*canvas.width, 0.380*canvas.height)',
    # One readout glyph height in pixels: 32 sp.
    'gh': 'canvas.shortestSide*32/360',
    'twelve': '1 - time.is24Hour',
    'figures': '1 + (battery.percentage >= 10) + (battery.percentage >= 100)',
}

# Digit centres in half-cells from the middle. The inner pair straddles the
# colon and sits further apart: grouping hours and minutes reads as a time.
INNER = 0.78
OUTER = 2.10

COLON_R = 0.145

# ── the digits' expressions ─────────────────────────────────────────────────


def one_of(value, digits):
    return f'oneOf({value}, {", ".join(str(d) for d in digits)})'


def hour_tens(key):
    tens = one_of('time.hourTens', LIT[key])
    # On a 12-hour clock the tens of the hour is 1 whenever it is shown at all.
    if 1 in LIT[key]:
        return f'if(time.is24Hour, {tens}, time.hour12 >= 10)'
    return f'time.is24Hour*{tens}'


def hour_ones(key):
    return one_of('if(time.is24Hour, time.hourOnes, time.hour12%10)', LIT[key])


DIGITS = [
    # name, offset, lit expression, visibility of the whole digit
    ('h1', -OUTER, hour_tens, 'time.is24Hour + (time.hour12 >= 10)'),
    ('h2', -INNER, hour_ones, None),
    ('m1', INNER, lambda k: one_of('time.minuteTens', LIT[k]), None),
    ('m2', OUTER, lambda k: one_of('time.minuteOnes', LIT[k]), None),
]

# ── readouts ────────────────────────────────────────────────────────────────
#
# Measured in glyph heights from an anchor at the top centre of the face, and
# drawn in one square frame of FRAME glyph heights centred FRAME_X to the right
# of the anchor, so every readout piece shares its placement.
ANCHOR_Y = 0.055
FRAME = 3.5
FRAME_X = 0.9

MERIDIEM_W = 0.68
MERIDIEM_GAP = 0.22
MERIDIEM_T = 0.12
MERIDIEM_OPACITY = 0.92
MERIDIEM_RUN = 2 * MERIDIEM_W + MERIDIEM_GAP

GLYPHS = {'A': 'abcefg', 'P': 'abefg', 'M': 'bcefhk'}

BATTERY_OPACITY = 0.80
BAT_LEFT = MERIDIEM_RUN / 2 + 0.5
BAT_TOP = -0.5
BAT_W = 1.3
BAT_H = 0.42
BAT_STROKE = BAT_H * 0.09
BAT_BODY_W = BAT_W * 0.86
BAT_RADIUS = BAT_H * 0.28
BAT_INSET = BAT_STROKE * 1.8

PCT_H = 0.46
PCT_W = PCT_H * 0.6
PCT_GAP = PCT_H * 0.26
PCT_T = PCT_H * 0.14
PCT_PITCH = PCT_W + PCT_GAP
PCT_CX = BAT_LEFT + BAT_BODY_W / 2
PCT_CY = BAT_TOP + 1.0 - PCT_H / 2
PCT_SLOTS = [
    # name, figure, shown when
    ('hundreds', 'floor(battery.percentage/100)', 'battery.percentage >= 100'),
    ('tens', 'floor(battery.percentage/10)%10', 'battery.percentage >= 10'),
    ('ones', 'floor(battery.percentage)%10', None),
]


def frame_pt(x, y):
    return ((x - (FRAME_X - FRAME / 2)) / FRAME, (y + FRAME / 2) / FRAME)


def frame_polygon(points):
    return polygon([frame_pt(x, y) for x, y in points])


def frame_rounded_rect(x, y, w, h, r):
    (X, Y), W, H, R = frame_pt(x, y), w / FRAME, h / FRAME, r / FRAME
    corner = f'A{num(R)} {num(R)} 0 0 1'
    return (f'M{pt(X + R, Y)} H{num(X + W - R)} {corner} {pt(X + W, Y + R)} '
            f'V{num(Y + H - R)} {corner} {pt(X + W - R, Y + H)} '
            f'H{num(X + R)} {corner} {pt(X, Y + H - R)} '
            f'V{num(Y + R)} {corner} {pt(X + R, Y)} Z')


def hex_bar(x0, y0, x1, y1, t):
    """A bar with pointed ends, tip to tip from (x0, y0) to (x1, y1)."""
    length = math.hypot(x1 - x0, y1 - y0)
    ux, uy = (x1 - x0) / length, (y1 - y0) / length
    h = t / 2
    ax, ay, nx, ny = ux * h, uy * h, -uy * h, ux * h
    return [
        (x0, y0), (x0 + ax + nx, y0 + ay + ny), (x1 - ax + nx, y1 - ay + ny),
        (x1, y1), (x1 - ax - nx, y1 - ay - ny), (x0 + ax - nx, y0 + ay - ny),
    ]


def glyph_bars(keys, left, top, w, h, t):
    """The bars of a segment glyph in a w×h box at (left, top)."""
    s = t * 0.4
    x0, x1, xm = left + t / 2, left + w - t / 2, left + w / 2
    y0, y1, ym = top + t / 2, top + h - t / 2, top + h / 2
    table = {
        'a': (x0 + s, y0, x1 - s, y0, t),
        'b': (x1, y0 + s, x1, ym - s, t),
        'c': (x1, ym + s, x1, y1 - s, t),
        'd': (x0 + s, y1, x1 - s, y1, t),
        'e': (x0, ym + s, x0, y1 - s, t),
        'f': (x0, y0 + s, x0, ym - s, t),
        'g': (x0 + s, ym, x1 - s, ym, t),
        'h': (x0 + t * 0.9, y0 + t * 0.9, xm - t * 0.35, ym - t * 0.5, t * 0.8),
        'k': (x1 - t * 0.9, y0 + t * 0.9, xm + t * 0.35, ym - t * 0.5, t * 0.8),
    }
    return {key: frame_polygon(hex_bar(*table[key])) for key in keys}


# ── YAML ────────────────────────────────────────────────────────────────────


def quoted(text):
    return "'" + text.replace("'", "''") + "'"


def shape(element_id, *, shape_type='PATH', x=0.5, y=0.5, radius=0.3,
          path=None, clip=None, cut=None, fill=INK, stroke=None,
          stroke_width=None, opacity=1.0, fill_rule=None, bindings=None,
          extra=()):
    out = [
        '  - type: SHAPE',
        f'    id: {element_id}',
        f'    shapeType: {shape_type}',
        f'    x: {num(x)}',
        f'    y: {num(y)}',
    ]
    if shape_type == 'RECTANGLE':
        out += list(extra)
    else:
        # Zero on both selects square bounds sized by radiusRatio, which keep
        # their shape whatever the canvas aspect.
        out += ['    widthRatio: 0.0', '    heightRatio: 0.0', f'    radiusRatio: {num(radius)}']
    if fill:
        out.append(f'    fill: {quoted(fill)}')
    if stroke:
        out += [f'    stroke: {quoted(stroke)}', f'    strokeWidthDp: {stroke_width}']
    out += [f'    color: {quoted(fill or stroke)}', f'    opacity: {opacity}']
    if path:
        out.append(f'    path: {quoted(path)}')
    if fill_rule:
        out.append(f'    fillRule: {fill_rule}')
    if clip:
        out.append(f'    clipPath: {quoted(clip)}')
    if cut:
        out.append(f'    cutPath: {quoted(cut)}')
    if bindings:
        out.append('    bindings:')
        out += [f'      {key}: {quoted("=" + value)}' for key, value in bindings.items()]
    return '\n'.join(out)


def digit_elements():
    out = []
    for name, offset, lit, whole in DIGITS:
        sign = '+' if offset >= 0 else '-'
        placement = {
            'x': f'0.5 {sign} {abs(offset)}*var.cell/canvas.width',
            'radiusRatio': 'var.cell/canvas.shortestSide',
        }
        out.append(f'  # ── {name} ─────────────────────────────────────────────\n')
        out.append(shape(
            f'ghost_{name}', path='@rings', cut='@rules', opacity=GHOST_OPACITY,
            bindings={**placement, **({'visible': whole} if whole else {})},
        ))
        out.append('')
        for key in 'abcdefg':
            outline, clip, cut = SEGMENTS[key]
            out.append(shape(
                f'lit_{name}_{key}', path=outline, clip=clip, cut=cut,
                bindings={**placement, 'visible': lit(key)},
            ))
            out.append('')
    return out


def colon_elements():
    out = ['  # ── separator ─────────────────────────────────────────\n']
    for element_id, sign in [('colon_top', '-'), ('colon_bottom', '+')]:
        out.append(shape(element_id, shape_type='CIRCLE', radius=0.03, bindings={
            'y': f'0.5 {sign} {num(RING_D)}*var.cell/canvas.height',
            'radiusRatio': f'{COLON_R}*var.cell/canvas.shortestSide',
        }))
        out.append('')
    return out


READOUT_PLACEMENT = {
    'x': f'0.5 + {FRAME_X}*var.gh/canvas.width',
    'radiusRatio': f'{num(FRAME / 2)}*var.gh/canvas.shortestSide',
}


def readout(element_id, path, opacity, visible=None, **kwargs):
    bindings = dict(READOUT_PLACEMENT)
    bindings.update(kwargs.pop('placement', {}))
    if visible:
        bindings['visible'] = visible
    return shape(element_id, y=ANCHOR_Y, path=path, opacity=opacity,
                 bindings=bindings, **kwargs)


def readout_elements():
    out = ['  # ── readouts ──────────────────────────────────────────\n']

    # AM or PM, only on a 12-hour clock.
    for slot, letter, visible in [
        (0, 'A', 'var.twelve*time.isAM'),
        (0, 'P', 'var.twelve*time.isPM'),
        (1, 'M', 'var.twelve'),
    ]:
        left = -MERIDIEM_RUN / 2 + slot * (MERIDIEM_W + MERIDIEM_GAP)
        bars = glyph_bars(GLYPHS[letter], left, -0.5, MERIDIEM_W, 1.0, MERIDIEM_T)
        out.append(readout(f'meridiem_{letter.lower()}', ' '.join(bars.values()),
                           MERIDIEM_OPACITY, visible))
        out.append('')

    outline = round(BATTERY_OPACITY * 0.55, 3)
    out.append(readout('battery_outline', ' '.join([
        frame_rounded_rect(BAT_LEFT, BAT_TOP, BAT_BODY_W, BAT_H, BAT_RADIUS + BAT_STROKE / 2),
        frame_rounded_rect(BAT_LEFT + BAT_STROKE, BAT_TOP + BAT_STROKE,
                           BAT_BODY_W - 2 * BAT_STROKE, BAT_H - 2 * BAT_STROKE,
                           BAT_RADIUS - BAT_STROKE / 2),
    ]), outline, fill_rule='EVEN_ODD'))
    out.append('')
    out.append(readout('battery_nub', frame_rounded_rect(
        BAT_LEFT + BAT_BODY_W + BAT_STROKE * 0.6, BAT_TOP + BAT_H * 0.3,
        BAT_W * 0.1, BAT_H * 0.4, BAT_STROKE,
    ), outline))
    out.append('')

    # The charge bar grows from the left, so its width and centre both follow
    # the level.
    fill_left = BAT_LEFT + BAT_INSET
    fill_w = BAT_BODY_W - 2 * BAT_INSET
    fill_h = BAT_H - 2 * BAT_INSET
    fill_cy = BAT_TOP + BAT_H / 2
    out.append(shape('battery_fill', shape_type='RECTANGLE', y=ANCHOR_Y,
                     opacity=BATTERY_OPACITY, bindings={
        'x': f'0.5 + ({num(fill_left)} + {num(fill_w / 2)}*battery.level)*var.gh/canvas.width',
        'y': f'{ANCHOR_Y} {"+" if fill_cy >= 0 else "-"} {num(abs(fill_cy))}*var.gh/canvas.height',
        'widthRatio': f'{num(fill_w)}*battery.level*var.gh/canvas.width',
        'heightRatio': f'{num(fill_h)}*var.gh/canvas.height',
        'visible': 'battery.level',
    }, extra=[
        '    widthRatio: 0.05',
        '    heightRatio: 0.02',
        f'    cornerRadiusRatio: {num(BAT_H * 0.16 / fill_h)}',
    ]))
    out.append('')

    cx, cy = BAT_LEFT + BAT_BODY_W / 2, BAT_TOP + BAT_H / 2
    h, w = BAT_H * 0.62, BAT_H * 0.30
    bolt = frame_polygon([
        (cx + w * 0.15, cy - h / 2), (cx - w * 0.45, cy + h * 0.08),
        (cx - w * 0.02, cy + h * 0.08), (cx - w * 0.15, cy + h / 2),
        (cx + w * 0.48, cy - h * 0.1), (cx + w * 0.03, cy - h * 0.1),
    ])
    out.append(readout('battery_bolt', bolt, round(BATTERY_OPACITY * 0.75, 3),
                       'battery.charging', fill=BLACK))
    out.append('')
    out.append(readout('battery_bolt_edge', bolt, BATTERY_OPACITY, 'battery.charging',
                       fill=None, stroke=INK, stroke_width=1.0))
    out.append('')

    # The charge in figures, centred under the body however many there are:
    # drawn as if there were none, and shifted half a pitch for each.
    shifted = {'x': f'0.5 + ({FRAME_X} + {num(PCT_PITCH / 2)}*var.figures)*var.gh/canvas.width'}
    for index, (name, figure, shown) in enumerate(PCT_SLOTS):
        left = PCT_CX + (index - 2.5) * PCT_PITCH - PCT_W / 2
        bars = glyph_bars('abcdefg', left, PCT_CY - PCT_H / 2, PCT_W, PCT_H, PCT_T)
        for key, path in bars.items():
            lit = one_of(figure, LIT[key])
            out.append(readout(f'charge_{name}_{key}', path, BATTERY_OPACITY,
                               f'({shown})*{lit}' if shown else lit, placement=shifted))
            out.append('')
    return out


def main():
    out = [f"""# OpenClock face — generated by tool/gen_bubble_segment.py
#
# A seven-segment display drawn with a compass. Each digit is two whole rings
# overlapping into a lens. Every segment is its ring clipped to the band or
# wedge it owns, with the rules — two verticals tangent to the holes, a diagonal
# on each left shoulder, and each rim where it runs through the other ring —
# cut out of it as real gaps.
#
# Every digit is drawn twice: its whole silhouette at {GHOST_OPACITY:.0%}, always present,
# and the lit segments over it.
#
# The hour follows the app's 12/24-hour setting: a 24-hour clock keeps its
# leading zero, and a 12-hour one drops the first digit, ghost and all, while
# the hour is a single figure. AM/PM shows only on a 12-hour clock.

schemaVersion: 1
id: bubble_segment
name: Bubble Segment
author:
  name: OpenClock Core
  id: core-01
version: 3.0.0
description: Seven segments cut from two overlapping rings — white on vermilion.
license: MIT
previewStyle: DIGITAL

background:
  type: solid
  color: '{GROUND}'

variables:"""]
    out += [f'  {name}: {quoted(value)}' for name, value in VARIABLES.items()]
    out.append('\npaths:')
    out += [f'  {name}: {quoted(value)}' for name, value in DIGIT_PATHS.items()]
    out.append('\nelements:\n')
    out += digit_elements() + colon_elements() + readout_elements()
    out.append("""metadata:
  category: Geometric
  theme: Dark
  builtIn: 'true'
""")

    text = '\n'.join(out)
    io.open('assets/faces/bubble_segment.yaml', 'w', encoding='utf-8', newline='\n').write(text)
    print(
        f'wrote assets/faces/bubble_segment.yaml  '
        f'({text.count("  - type:")} elements, {len(text) // 1024} KB; '
        f'R={R_OUT:.4f} r={R_IN:.4f} d={RING_D:.4f} beta={BETA:.1f})',
        file=sys.stderr,
    )


if __name__ == '__main__':
    main()
