# Clock Phase 🕒

> **Ambient clock experience, visual clockface designer, and OLED-first nightstand display**

Clock Phase is an open-source Android clock app built for a phone that sits on a nightstand with the
screen on for hours. It has a StandBy-style ambient display, fifteen built-in faces, a
drag-and-drop face designer, and a portable `.clock` package format. Built with **Flutter**,
**Dart 3 sealed classes**, and **SQLite**.

Core clock features work offline. Live weather uses the internet. The app requires no account.

[Download the Android APK](https://github.com/Shamelesscodes/Clock_Phase/releases/latest) ·
[Browse and share clock faces](https://github.com/Shamelesscodes/Clock_Phase/discussions/1)

In the Clock Face Gallery, attach a ZIP containing your exported `.clock` file and add a screenshot.
To try a community design, extract its `.clock` file and import it from the app's **Library**.

See [Contributing](CONTRIBUTING.md) to propose changes to the app.

## Screenshots

<img src="docs/screenshots/standby.png" alt="StandBy in landscape with the Obsidian face and calendar widget" width="680">

<img src="docs/screenshots/faces.png" alt="Clock Phase home screen and built-in clock faces" width="260"> <img src="docs/screenshots/designer.png" alt="Visual clock face designer editing the battery element" width="260">

---

## 🌙 StandBy Ambient Display

Landscape, full-screen, screen held awake. **Two axes, two questions**: swipe across to walk three
arrangements, swipe along to change the face — or, over the pane, the tile. Each pane still pages
**independently**, so you keep the clock you like while cycling what sits beside it, and rotating
the phone never changes either of them.

```
   swipe ↔ walks three stops ─────────────────────────────────▸

   ┌────────────────┐   ┌──────────────┬───────┐   ┌────────────────┐
   │                │   │              │ ▓▓▓▓▓ │   │  ▓▓▓▓▓▓▓▓▓▓▓▓  │
   │     09:41      │   │    09:41     │ ▓ 87% │   │  ▓            │
   │    ────────    │   │   ────────   │ ▓  ⚡  │   │  ▓    87%     │
   │ Tue, August 11 │   │ Tue, Aug 11  │ ▓▓▓▓▓ │   │  ▓  charging  │
   │                │   │              │  •• ○ │   │  ▓▓▓▓▓▓▓▓▓▓▓▓  │
   │     • ○ •      │   │    • ○ •     │       │   │      • • ○     │
   └────────────────┘   └──────────────┴───────┘   └────────────────┘
      clock alone            both panes              widget alone
      swipe ↕                swipe ↕  swipe ↕            swipe ↕
```

The middle stop is the classic StandBy split. The ends give either pane the whole display — worth
having for a face you designed to be looked at, and for the tiles that are a screen's worth of
content on their own (a month grid, a photograph) rather than two-fifths of a phone on its side.
Whichever stop you leave it on is remembered.

- **Left pane** — every face you have, built-in or your own, swiped vertically.
- **Widget pane** — enable and reorder individual tiles in Settings. In the split layout the
  pane can sit on either side in landscape or above or below the clock in portrait. Swiping
  the pane fully away removes it from the widget tree.
- **Weather, Forecast, and Sunrise & Sunset** use a city chosen in Settings and share a local
  weather cache. Live data comes from [Open-Meteo](https://open-meteo.com/).
- **Calendar and Month** show the local date. **Upcoming Events** adds the next seven days
  from visible Android calendars with read permission. **Daily Tasks** shows recurring
  tasks and due times in Standby and resets completion each day. **World Clock** supports
  up to six time zones, and **Daily Quote** rotates through bundled quotes offline.
- **Now Playing** — cover art, transport, and a **scrubbable** progress bar for whatever the device
  is playing, read from Android's media session rather than from any one music app. The playhead is
  extrapolated from the session's anchor and speed, so the bar moves continuously instead of only
  when playback state changes.
- **Media badge** — with the pane swiped away there is no Now Playing tile, so a small pill sits at
  the top of the face instead: the cover art and a four-bar meter, and nothing else. Tapping it
  opens a transport — the cover as a disc with the playhead drawn around its rim, and play/pause,
  previous, and next below — which closes itself after six seconds without input. The meter only
  animates where a face's own animations would: plugged in, and with effects that allow it.
- **Photos** — choose a named album or the original photo library in Settings → Widgets.
  Each album can play in order or use the shuffle setting, and the optional clock overlay
  follows the app's time format. Pictures are copied into the app and validated on import. The slide
  advances off the clock tick the screen already runs, which doubles as burn-in insurance, and how
  long each picture stays up is yours to set between **one minute and an hour**. Whole minutes is as
  fine as it goes, deliberately: that is when the ambient screen wakes, and a slideshow that
  advanced between those wakeups would put the whole display on a per-second tick to change a photo.
- **In-place settings** — a tune button in the corner of the ambient display opens the handful of
  options you would only ever change *because of what is in front of you*: the arrangement, effects,
  clock format, face size, and the colour the face draws its type in. It closes itself on the same
  timer as everything else there.
- **Text colour** — recolours the type on every face without touching its geometry. A face's shapes
  are its design in a way its ink is not, so a red bar behind white numerals stays a red bar.
- **Tile colour** — pin every tile to one accent, or let each take its hue from the face beside it.
  The colour is blended into the tile's own surface rather than dusted over one corner of it, so the
  swatch you pick is the colour you get, at every effects level. Minimal is the one exception and
  deliberately so: its tiles stay true black — that is the entire point of the level — and carry the
  colour in their hairline instead.
  For a face backed by a **photograph** that hue is read out of the picture: the dominant saturated
  colour, sampled once from a 24×24 thumbnail and cached, then pushed into a brightness and
  saturation that still reads on a near-black display. An average would return mud; the colour a
  person would name is usually a small vivid region, not the majority of the frame.
- **Night mode** — warms the display and suppresses the blue channel on a schedule, or on demand.
- **Smart automation** — set a daily Standby start independently of charging, switch between
  Work and Sleep appearances at chosen times, and dim Standby using the device's light sensor.
- **Layout lock** — tap the lock in Standby controls to prevent accidental taps and swipes.
  Hold anywhere on the display to unlock.
- **Tap** reveals brightness, night mode, settings, and exit, then hides itself after five seconds.
  The backlight it dims belongs to that screen alone: it is handed back the moment ambient leaves
  the tree, and again whenever the app is backgrounded.
- **Full-bleed mode** — one face across the whole display, a swipe away and also a setting, because
  the gesture writes what the setting reads. The face takes a little extra size while it has the
  display to itself and gives it back as the pane arrives, interpolated across the swipe rather
  than switched at the end of it.
- **Orientation** — landscape, portrait, or auto. Upright the two panes stack instead of sitting
  side by side, and faces drop the landscape size boost that would otherwise push them off-screen.
  Both arrangements are the same widget tree, which is what keeps a rotation from resetting either
  pane to its first page.
- **Over the lock screen** — opt in, and ambient mode draws in front of the keyguard and wakes the
  display to do it, so a phone put on its stand becomes a clock without being unlocked first. The
  keyguard stays armed underneath; nothing here unlocks anything, and leaving ambient asks the
  system for your PIN or biometric the normal way. The manifest attributes are only the
  *capability* — the setting is read natively in `onCreate`, before the first frame, so a charger
  firing at 2am can put the clock up with no Dart running and someone who turned the feature off
  never sees it flash over their lock screen.
- **Screen stays on** — the wakelock is re-asserted on every tick, because a single `enable()` call
  does not reliably survive a whole night against OEM power managers.

---

## 🔋 Power Is The Feature

This is a screen that stays lit for hours, so nearly every design decision was made against
panel draw rather than against the frame budget.

- **Minute-boundary ticking.** The clock schedules one timer that fires exactly on the next
  minute — not a 1 Hz poll, and never a per-frame callback. A face showing seconds opts into
  1 Hz and the settings screen says so plainly. Over an hour that is **60 wakeups instead of
  216,000 frames**.
- **The backdrop never re-rasterizes.** Background and elements are separate painters behind
  their own `RepaintBoundary`, so a tick repaints digits and nothing else.
- **Glass without blur.** The frosted surfaces throughout the app are layered translucent
  gradients and hairline borders — there is no `BackdropFilter` anywhere. A real blur means an
  offscreen buffer and a two-pass gaussian *every frame the panel is visible*, which on a
  nightstand display is the most expensive thing the UI could possibly do.
- **Dimming is arithmetic, not compositing.** Brightness and night tint are applied to colors as
  channel math, not by wrapping the tree in a `ColorFiltered` layer that would force a
  full-screen offscreen pass.
- **Effects levels.** *Full* / *Reduced* / *Minimal*, where Minimal is true black with hairlines
  only — on OLED most of the panel is physically off.
- **Refresh-rate cap (30–90 Hz).** An idle render pipeline does not make the *panel* idle: it keeps
  scanning at whatever rate the system chose, and scanning costs power regardless. Flutter has no
  API for this, so it goes through a platform channel to `Window.preferredRefreshRate`, snapped to
  a mode the display actually advertises and released the moment ambient closes.
- **Backlight control.** Ambient mode can lower the system backlight, which saves far more than
  dimming pixels alone, and restores it on exit.
- **The editor tells you the cost.** A live OLED footprint meter estimates how much panel a design
  lights up while you are designing it.

---

## 🛡️ OLED Burn-in Protection

- **Pixel grid dimming** — a checkerboard rests half the sub-pixels; the phase flips every 60 s so
  the mask itself cannot burn in. Cells are exactly **one physical pixel**, which is what keeps it
  invisible: sized in logical pixels it becomes 2–3 device pixels and reads as a screen door.
  Drawn as a **2×2 texture tiled by the GPU** — one `drawRect` for the whole screen. The obvious
  alternatives are both unusable: a draw call per cell is hundreds of thousands of calls, and
  batching them into one `Path` is worse, needing ~1.3 M rects on a 1080×2400 panel at 3×, which
  stutters visibly. Phase flips are a translation in the shader matrix, not a rebuild.
- **Position shift** — the layout walks the four corners of a small square, ±0–20 dp.
- **Hybrid** — both, with the travel halved since the dimming carries most of the load.
- **One strength slider** drives travel distance, how often it moves, and mask opacity together.

All of it is a pure function of wall-clock time, so it rides the existing minute tick instead of
owning a timer.

---

## 🎨 Visual Face Designer

- **Direct manipulation** — drag elements on a canvas that renders through the exact same painter
  the ambient screen uses. What you drag is what ships.
- **Snap guides** — dashed centre and thirds guides engage as you approach them.
- **Drag to resize** — pull a corner handle to scale the selection. That means font size for text,
  radius for a dial, width and height for a rectangle.
- **Six element types** — Time, Date, Text, Battery, Analog dial, and Shapes (circle, ring,
  rectangle, divider).
- **Eight font families** — mono, sans, rounded, soft, geometric, condensed, serif, system. Each is
  previewed in its own typeface in the picker.
- **Gradient fills on any element**, with 2–4 stops and a direction dial.
- **Full typography** — family, weight (thin→black), size, tracking, alignment, opacity, per-glyph
  digit colors, and an ambient bloom.
- **Per-element clock convention** — each time element chooses 12-hour, 24-hour, or "follow the
  app setting", with its own AM/PM and zero-padding toggles.
- **Layers** — drag to reorder, or send to front/back; duplicate, lock, hide, delete.
- **Backgrounds** — solid, linear gradient, radial glow, or a **photograph**, with six presets
  (OLED True Black, Deep Space, Sunset Glow, Cyberpunk Neon, Soft Pastel, Terminal Green). A
  photographic backdrop carries fit, opacity, a readability scrim, and the colour showing behind
  it; the image itself is copied into the app's own store and travels inside the `.clock` package,
  so a shared face keeps its picture and never names a path on someone else's device.
- **Undo/redo** that understands gestures — a drag across the canvas is one undo step, not two
  hundred.
- **Editing a built-in forks it.** Bundled faces live in the asset bundle and are never
  overwritten; the copy records what it came from.

---

## 🕰️ Built-In Faces

| Face | Character |
|------|-----------|
| **Obsidian** | Near-black canvas, one teal bloom, hairline rule under the time |
| **Pastel Bubble** | Cotton-candy digits, each its own color, inside a soft halo |
| **Typography Mono** | The time as the entire composition, on true black |
| **Cyberpunk Neon** | Magenta bloom over a cyan scanline |
| **Minimal Analog** | Quiet dial, warm second hand, thin outer ring |
| **Battery Focus** | Charge state front and centre, for an overnight charge |
| **Bubble Pop** | Fat rounded digits, one candy colour each, haloed on true black |
| **Moss** | Heavy rounded numerals fading green to lime across muted olive |
| **Flip Deck** | Two big square split-flap cards: stacked upright, side by side on a wide screen |
| **Seven Segment** | A real LCD panel — every segment faintly present, the lit ones over the top |
| **Split Fiction** | Black sweeps clockwise across paper as the hour passes, inverting the figures wherever it reaches |
| **Bubble Segment** | Seven segments cut from two overlapping rings, white on vermilion; follows the 12/24-hour setting |

---

## 📦 Format & Safety

Faces are **declarative JSON** — layout data only, never code — so importing a stranger's face
cannot execute anything. The risk is the archive, not the design, and that is where the guards are:

- **Zip-Slip protection** — `..` segments, absolute paths, drive letters, and both slash styles are
  rejected. One bad path refuses the whole package.
- **Size caps enforced before inflation** — 5 MB per package, 2 MB per entry checked against the
  *declared* uncompressed size, 16 entries, 500 KB per design.
- **Structural caps** — 50 elements, 500 characters per string, normalized coordinates.
- **Recovery over rejection** on import: slightly out-of-range geometry is clamped rather than
  refused.

`.clock` files are ZIP bundles of `manifest.json` + `design.json`, **schema v1** — byte-compatible
with the original Kotlin implementation, so faces move between them.

---

## 🛠️ Tech Stack

| Layer | Technology |
|-------|------------|
| **Language** | Dart 3 (sealed classes, exhaustive pattern matching) |
| **UI** | Flutter, fully custom design system — no Material surfaces |
| **Rendering** | `CustomPainter` throughout, layered by repaint frequency |
| **State** | Riverpod |
| **Local storage** | SQLite (`openclock.db`) + SharedPreferences |
| **Packages** | `archive` for `.clock` ZIP bundles |
| **Fonts** | Bundled locally (JetBrains Mono, Instrument Serif) — nothing fetched at runtime |

No code generation or `build_runner`. The weather tiles use the Open-Meteo API.

---

## 🚀 Build & Run

### Prerequisites
- Flutter SDK 3.35+ (Dart 3.9+)
- Android SDK, min SDK 21
- JDK 17 (Android Studio's bundled JBR works: `flutter config --jdk-dir "<studio>/jbr"`)

```bash
flutter pub get
flutter test          # 377 tests
flutter analyze       # clean
flutter run --release
```

---

## 🎨 Declarative 2D Graphics & Polygon System

OpenClock includes a declarative 2D graphics engine letting users build arbitrary digital/analog watchfaces, 7-segment LCDs, stars, logos, and custom indicators in YAML/JSON.

### Key Capabilities
- **Primitives**: `TIME`, `DATE`, `BATTERY`, `TEXT`, `SHAPE` (`CIRCLE`, `RING`, `RECTANGLE`, `LINE`, `POLYGON`, `PATH`).
- **Paths**: `shapeType: PATH` draws SVG path data — `M L H V C Q A Z`, absolute or relative — in
  the shape's own 0–1 box, so arcs are true arcs and one shape can hold several outlines.
  `fillRule: EVEN_ODD` turns overlaps into holes.
- **Clips and cuts**: any shape can carry `clipPath` (draw only inside it) and `cutPath` (never
  draw inside it). A cut is a real gap, so it works over photographs and gradients, not only over
  a solid colour.
- **Slices and blending**: `sweepAngle` (0–360, bindable) turns a `CIRCLE` into a pie slice and a
  `RING` into an arc, clockwise from twelve. `blendMode: DIFFERENCE` (or `MULTIPLY`, `SCREEN`)
  mixes a shape with what is beneath it — a difference fill of the sum of a face's two colours
  swaps them under the shape, text included, which is how Split Fiction inverts its figures.
- **Reuse**: a top-level `paths:` block names outlines for use as `@name` inside any path, and a
  `variables:` block names expressions for use as `var.name` in any binding. `oneOf(v, a, b, …)`
  tests set membership in one call.
- **Polygon System**:
  - **Regular Polygons**: Specify `polygonSides: 3..12` (default `6`).
  - **Custom Polygons**: Specify `points: [[x, y], ...]` with normalized coordinates relative to local bounds (`[0.0, 0.0]` top-left to `[1.0, 1.0]` bottom-right).
- **Matrix Transformations**: `rotation` (degrees), `scaleX`, `scaleY`, position `x`/`y`, `widthRatio`, `heightRatio`, `opacity`, `align`.
- **Styling**: `fill` color, `stroke` color, `strokeWidthDp` (with legacy `color` fallback).
- **Responsive bindings**: any geometric property can be an expression over a whitelisted set of
  values — `time.*`, `date.*`, `battery.*`, and `canvas.*`. That is what lets one design serve both
  a portrait phone and a landscape dock instead of shipping two faces.

### Sizing against the canvas *and* against the type

`canvas.width`, `canvas.height`, `canvas.shortestSide`, `canvas.aspect`, `canvas.isLandscape`, and
`canvas.isPortrait` describe the surface. `canvas.textScale` describes the *type*: how many logical
pixels one authored `sp` is actually drawn at, after canvas-relative scaling and the user's own
face-size setting.

It exists because the schema sizes type in `sp` and shapes as fractions of the canvas. On a square
canvas the two agree; on a wide dock pane the fractions stretch while the type does not — which is
exactly how a card sized to hold two digits ends up narrower than the digits inside it. A face that
wants a box around its own type has to be able to ask how big that type is:

```yaml
# A card 1.55 line-heights wide, whatever aspect the display turns out to be.
widthRatio: '=min(0.47, 158.1 * canvas.textScale / canvas.width)'
```

```yaml
# Four 7-segment digits that shrink to fit whichever axis runs out first.
radiusRatio: '=min(0.188*canvas.width, 0.315*canvas.height)/canvas.shortestSide'
x: '=0.5 - 1.9008*min(0.188*canvas.width, 0.315*canvas.height)/canvas.width'
```

### Example: Chamfered 7-Segment LCD Segment
```yaml
elements:
  - type: SHAPE
    id: segment_a
    x: 0.5
    y: 0.3
    widthRatio: 0.30
    heightRatio: 0.05
    shapeType: POLYGON
    points:
      - [0.08, 0.0]
      - [0.92, 0.0]
      - [1.00, 0.5]
      - [0.92, 1.0]
      - [0.08, 1.0]
      - [0.00, 0.5]
    fill: "#050505"
    stroke: "#333333"
    strokeWidthDp: 2.0
```

### Example: Concave 10-Point Star
```yaml
elements:
  - type: SHAPE
    id: star
    x: 0.5
    y: 0.5
    widthRatio: 0.3
    heightRatio: 0.3
    shapeType: POLYGON
    points:
      - [0.50, 0.00]
      - [0.62, 0.35]
      - [1.00, 0.35]
      - [0.69, 0.57]
      - [0.81, 1.00]
      - [0.50, 0.73]
      - [0.19, 1.00]
      - [0.31, 0.57]
      - [0.00, 0.35]
      - [0.38, 0.35]
    fill: "#00F5FF"
    stroke: "#FF007F"
    strokeWidthDp: 3.0
    rotation: 45
```

---

Render every surface to PNG without a device attached:
```bash
flutter test tool/preview_capture_test.dart   # -> build/preview/
# Sample renders are checked in under docs/preview/
```

Release APK:
```bash
flutter build apk --release
# build/app/outputs/flutter-apk/app-release.apk  (~49 MB, universal)
```

> ### Building from a path with a space in it
>
> The Flutter Gradle plugin mis-escapes spaces when it declares the per-ABI
> output paths, turning `C:\Users\First Last\…` into `C:\Users\First\ Last\…`
> and failing with *"Cannot create parent directories that are existing as
> file"*. It bites intermittently on `flutter build apk`, and every time on
> `--split-per-abi`.
>
> `flutter clean` clears it for a single build. The durable fix is to give
> Gradle a path with no space in it — a directory junction is enough, and needs
> neither admin rights nor moving any files:
>
> ```cmd
> mklink /J C:\dev\pluh "C:\Users\First Last\path\to\pluh"
> ```
>
> Then build from `C:\dev\pluh`. It is the same directory, so edits made from
> either path are the same files.

---

## 🗂️ Project Layout

```
lib/
  domain/      ClockFace, sealed ClockElement, backgrounds, settings, templates
  data/        JSON codec, validator, SQLite DAO, .clock packages, prefs
  render/      painters, burn-in engine, face views
  core/        design tokens, glass surfaces, the clock ticker
  features/    standby · home · library · editor · settings
assets/faces/  the six built-in designs, as plain design.json
```

---

## 🧪 Tests

377 tests covering the parts where being wrong is expensive:

- codec round-trips, unknown element types, malformed and future-versioned input
- validator caps, NaN geometry, and the size guard tripping *before* the parser runs
- Zip-Slip variants, zip-bomb entry sizes, entry counts, non-ZIP input
- burn-in corner rotation, phase alternation, and wake scheduling at fixed timestamps
- editor selection, layer order, power estimation, and one-undo-per-drag
- time-format resolution across every mode / AM-PM / seconds combination
- gradient fills surviving copy, serialization, and every element kind
- corner-drag scaling per element type, clamped, and one-undo-per-gesture
- burn-in strength scaling, and that a dimming cell is one physical pixel
- custom time patterns passing through untouched, so one element can render only the
  hour and another only the minutes
- ticker boundary math, including a walk proving an hour costs exactly 60 wakeups
- a render pass over all six faces at three sizes, three effects levels, and
  every option variant — plus degenerate input (zero radii, empty text,
  invalid date patterns, a one-pixel canvas)
- media-session playhead extrapolation: a playing track advancing between platform
  updates, a paused one holding still, playback speed, clamping at the end of a
  track, and the anchor's own age being subtracted
- image-store name safety against traversal, drive letters, control characters, and
  disallowed extensions; magic-number sniffing; a valid header over a corrupt body
- an image background surviving codec, validator, sanitizer, and a `.clock` round
  trip into a store that has never seen the picture
- the two aspect-sensitive faces proving they still fit: digits inside their cards
  on three canvases, and four 7-segment cells that never overlap

---

## 📄 License

Clock Phase source code is licensed under the [GNU General Public License, version 3](LICENSE) (`GPL-3.0-only`). Copyright © 2026 Shamelesscodes.

Third-party assets and dependencies retain their own licenses. See the [bundled font notices](assets/fonts/OFL-NOTICES.txt) and [Flutter Material Icons attribution](assets/fonts/MATERIAL-ICONS-NOTICE.txt). The built-in Seven Segment and Bubble Segment face definitions carry their own MIT notices.

The [v1.0.0 release](https://github.com/Shamelesscodes/Clock_Phase/releases/tag/v1.0.0) points to a source snapshot whose README declared MIT. The GPLv3 license applies to the current source. The earlier release and its tag preserve their original licensing information.
