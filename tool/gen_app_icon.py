"""Generates the launcher icon at every density Android asks for.

    python tool/gen_app_icon.py

Two icons are produced, because Android needs both:

  * The legacy square PNG (`ic_launcher.png`), still used by older launchers
    and anywhere an app icon is shown outside the home screen.
  * An adaptive icon — a separate foreground and background layer that the
    launcher masks into whatever shape the device uses. Without one, modern
    Android shrinks the legacy icon into a white circle, which on a dark icon
    looks like a mistake rather than a design.

The mark is the app's own Seven Segment face, drawn from the very same segment
geometry — `gen_seven_segment` is imported rather than copied, so the icon
cannot drift away from the thing it depicts.

It used to be a teal dial with two white hands, which is the icon every clock
app on the store already has, and which said nothing about this one. A ghosted
seven-segment readout says both halves of what OpenClock is in one glance: it
is a digital clock, and the unlit segments are visible — which is the detail
the whole rendering approach is built around.
"""

import math
import os
import sys

from PIL import Image, ImageDraw

# Imported for its geometry, not run. Same directory as this file, which is not
# necessarily on the path when invoked as `python tool/gen_app_icon.py`.
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_seven_segment as seg  # noqa: E402

# ── palette, from lib/core/theme/tokens.dart ────────────────────────────────

GROUND = (11, 13, 18, 255)      # a touch above Tokens.base, so the tile still
                                # reads as an object on a black wallpaper
ACCENT = (78, 236, 213, 255)    # Tokens.accent
INK = (242, 244, 248, 255)      # Tokens.inkPrimary

# Drawn at this multiple of the target and downsampled, which is the whole
# anti-aliasing strategy: PIL's shape drawing has no AA of its own, and at
# 48px a hard-edged ring looks visibly stepped.
SUPERSAMPLE = 8


def _bloom(size, center, radius, color, peak_alpha):
    """A soft radial falloff, matching the glow behind the app's surfaces."""
    layer = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    pixels = layer.load()
    cx, cy = center[0] * size, center[1] * size
    span = radius * size
    # Coarse but cheap: this is a background wash, and it is downsampled 8x.
    step = 2
    for y in range(0, size, step):
        for x in range(0, size, step):
            d = math.hypot(x - cx, y - cy) / span
            if d >= 1.0:
                continue
            # Smoothstep, so the edge of the wash has no visible boundary.
            t = 1.0 - d
            alpha = int(peak_alpha * t * t * (3 - 2 * t))
            if alpha <= 0:
                continue
            for dy in range(step):
                for dx in range(step):
                    if x + dx < size and y + dy < size:
                        pixels[x + dx, y + dy] = (*color[:3], alpha)
    return layer


# The two digits shown. Nine o'clock, from the 9:41 the whole app previews at.
READOUT = '67'

# Height of the digit ink as a fraction of the tile.
INK_HEIGHT = 0.56

# Distance between digit centres, as a fraction of one digit's cell. Tight
# enough that the pair reads as one readout rather than two marks.
PITCH = 0.52

# How present the unlit segments are.
#
# This is the whole idea of the icon, so it has to survive being 48 pixels wide
# on a busy wallpaper — but it is also the *unlit* layer, and pushing it further
# would turn every digit into an eight.
GHOST_ALPHA = 72


def _digit(draw, box_left, box_top, box, value, lit, ghost):
    """One seven-segment digit, in a cell of `box` pixels square.

    The points come straight from the face generator, in its own 0..1 cell
    space, so this is the same drawing the clock renders — at a different size
    and in different colours.
    """
    for name, points in seg.SEGMENTS.items():
        on = int(value) in seg.LIT[name]
        draw.polygon(
            [(box_left + x * box, box_top + y * box) for x, y in points],
            fill=lit if on else ghost,
        )


def draw_mark(size, scale=1.0):
    """The readout alone, on a transparent ground.

    [scale] shrinks it for the adaptive foreground, where the outer third of
    the canvas is reserved for the launcher's mask and anything drawn there
    may be cropped away.
    """
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)

    ink_height = size * INK_HEIGHT * scale
    # The face's ink spans T..B of its cell, not the whole of it.
    box = ink_height / (seg.B - seg.T)
    pitch = box * PITCH
    top = size / 2 - ink_height / 2 - seg.T * box
    ghost = (*ACCENT[:3], GHOST_ALPHA)

    for i, value in enumerate(READOUT):
        centre = size / 2 + (i - (len(READOUT) - 1) / 2) * pitch
        _digit(draw, centre - box / 2, top, box, value, ACCENT, ghost)

    return img


def legacy_icon(size):
    """The square icon, rounded the way a pre-adaptive launcher expects."""
    big = size * SUPERSAMPLE
    img = Image.new('RGBA', (big, big), (0, 0, 0, 0))

    tile = Image.new('RGBA', (big, big), GROUND)
    tile.alpha_composite(_bloom(big, (0.30, 0.22), 0.85, ACCENT, 34))

    mask = Image.new('L', (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, big - 1, big - 1], radius=int(big * 0.225), fill=255
    )
    img.paste(tile, (0, 0), mask)
    img.alpha_composite(draw_mark(big))
    return img.resize((size, size), Image.LANCZOS)


def adaptive_foreground(size):
    big = size * SUPERSAMPLE
    img = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    # 0.66 keeps the mark inside the 72dp safe zone of the 108dp canvas.
    img.alpha_composite(draw_mark(big, scale=0.66))
    return img.resize((size, size), Image.LANCZOS)


def adaptive_background(size):
    big = size * SUPERSAMPLE
    img = Image.new('RGBA', (big, big), GROUND)
    img.alpha_composite(_bloom(big, (0.30, 0.22), 0.85, ACCENT, 34))
    return img.resize((size, size), Image.LANCZOS)


# Legacy icons are 48dp, adaptive layers 108dp, at each density multiplier.
DENSITIES = {
    'mdpi': 1,
    'hdpi': 1.5,
    'xhdpi': 2,
    'xxhdpi': 3,
    'xxxhdpi': 4,
}

RES = 'android/app/src/main/res'


def main():
    for name, factor in DENSITIES.items():
        folder = f'{RES}/mipmap-{name}'
        os.makedirs(folder, exist_ok=True)

        legacy_icon(int(48 * factor)).save(f'{folder}/ic_launcher.png')
        adaptive_foreground(int(108 * factor)).save(
            f'{folder}/ic_launcher_foreground.png'
        )
        adaptive_background(int(108 * factor)).save(
            f'{folder}/ic_launcher_background.png'
        )
        print(f'{folder}: {int(48 * factor)}px legacy, '
              f'{int(108 * factor)}px adaptive')

    # Store listings and the README want one big flat copy.
    os.makedirs('docs', exist_ok=True)
    legacy_icon(512).save('docs/app_icon.png')
    print('docs/app_icon.png: 512px')


if __name__ == '__main__':
    main()
