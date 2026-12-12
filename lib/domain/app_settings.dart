import 'package:flutter/foundation.dart';

import '../render/burn_in.dart';
import 'widget_preferences.dart';
import 'standby_options.dart';

/// How much decoration the UI is allowed to spend power on.
///
/// This is the app's main power dial, exposed to the user rather than guessed
/// at. Each step removes a category of cost, not just a bit of polish.
enum EffectsLevel {
  /// Faux-glass surfaces, accent glows, and element bloom.
  full('Full', 'Glass surfaces, ambient glows, and bloom.'),

  /// Flat surfaces and no glows. Element bloom is dropped, which removes
  /// every blur mask filter from the render.
  reduced('Reduced', 'Flat surfaces, no glows. Noticeably lighter.'),

  /// Pure black canvas, hairline borders, no gradients anywhere. On an OLED
  /// panel most of the screen is physically off.
  minimal('Minimal', 'True black, hairlines only. Lowest possible draw.');

  const EffectsLevel(this.title, this.description);

  final String title;
  final String description;

  bool get allowsGlow => this == EffectsLevel.full;
  bool get allowsGradients => this != EffectsLevel.minimal;
  bool get allowsGlass => this == EffectsLevel.full;

  /// Whether a face's declared element animations are allowed to run.
  ///
  /// Motion is the only thing a face can ask for that changes its *rate* of
  /// work rather than the cost of one paint — a single animated element takes
  /// the display from one repaint a minute to sixty a second. Minimal exists
  /// precisely to refuse that; reduced is about surfaces and glows, not
  /// motion, so it still animates.
  bool get allowsAnimation => this != EffectsLevel.minimal;
}

/// Ambient screen arrangement.
///
/// Also the *live* arrangement, not only the one ambient opens on: swiping
/// across the display moves between these and writes the answer back here, so
/// the dock comes back the way it was left.
///
/// Declared in the order they sit along the swipe, which is what lets the
/// gesture step between them by index rather than by a lookup table.
enum StandbyLayout {
  /// A single face across the whole display.
  fullBleed('Full Bleed', 'One face fills the screen. Swipe across to split.'),

  /// StandBy's signature split: clock pane and widget pane, each paging
  /// independently.
  twoPane(
    'Two Pane',
    'Clock and widgets side by side, each swipes on its own.',
  ),

  /// The widget pane with the display to itself, the mirror of [fullBleed].
  ///
  /// Worth having for the tiles that are a whole screen's worth of content on
  /// their own — a month grid, a photograph — and which spend the rest of their
  /// life squeezed into two-fifths of a phone on its side.
  widgetOnly(
    'Widgets',
    'One widget fills the screen, with no clock beside it.',
  );

  const StandbyLayout(this.title, this.description);

  final String title;
  final String description;

  /// Whether the clock pane is on screen in this arrangement.
  bool get showsClock => this != StandbyLayout.widgetOnly;

  /// Whether the widget pane is. Says nothing about there being any tiles to
  /// put in it — [AppSettings.widgets] is the other half of that question.
  bool get showsWidgets => this != StandbyLayout.fullBleed;
}

/// Which way the ambient display is allowed to sit.
enum AmbientOrientation {
  landscape('Landscape', 'Locked sideways — the classic nightstand dock.'),
  portrait('Portrait', 'Locked upright, for a stand or a propped phone.'),
  auto('Auto Rotate', 'Follows the device, however it is resting.');

  const AmbientOrientation(this.title, this.description);

  final String title;
  final String description;
}

/// When the warm night tint applies.
enum NightModeTrigger {
  off('Off', 'Never tint.'),
  scheduled('Scheduled', 'Tint between the hours you choose.'),
  always('Always On', 'Always tint.');

  const NightModeTrigger(this.title, this.description);

  final String title;
  final String description;
}

/// A tile the ambient widget pane can show.
///
enum AmbientWidget {
  calendar('Calendar', 'The date, large, with its weekday and month.'),
  battery('Battery', 'Charge as a ring, coloured by state.'),
  analog('Analog Dial', 'A small companion dial with hands.'),

  /// Costs a 1 Hz tick for the whole ambient screen whenever it is on the
  /// visible page, which is why it says so.
  seconds('Seconds', 'A live seconds readout. Wakes the screen every second.'),
  yearProgress('Year Progress', 'How far through the year and the day it is.'),

  nowPlaying('Now Playing', 'Cover art and controls for whatever is playing.'),

  bigTime('Time', 'The time on its own, set large.'),
  month('Month', 'This month laid out as a grid, with today marked.'),

  /// Draws from the photos chosen further down the settings screen.
  photos('Photos', 'Your own pictures, changing through the night.'),
  weather('Weather', 'Current conditions and temperature for your city.'),
  forecast('Forecast', 'Daily conditions and high and low temperatures.'),
  events('Upcoming Events', 'Events from your visible Android calendars.'),
  tasks('Daily Tasks', 'Daily checklists and due-time reminders in Standby.'),
  worldClock('World Clock', 'Local times in your chosen time zones.'),
  sun('Sunrise & Sunset', 'Today’s daylight times for your weather city.'),
  quote('Daily Quote', 'A short motivational quote that changes daily.');

  const AmbientWidget(this.title, this.description);

  final String title;
  final String description;

  /// Whether showing this tile requires the ambient screen to tick every
  /// second rather than every minute.
  bool get needsSecondTicks => this == AmbientWidget.seconds;

  /// Whether the tile is useless until the user has configured something.
  /// The settings screen uses this to say so next to the checkbox.
  bool get needsPhotos => this == AmbientWidget.photos;

  bool get usesWeather =>
      this == AmbientWidget.weather ||
      this == AmbientWidget.forecast ||
      this == AmbientWidget.sun;
}

@immutable
class AppSettings {
  const AppSettings({
    this.is24Hour = true,
    this.burnInStrength = 0.5,
    this.burnInMode = BurnInMode.hybrid,
    this.ambientBrightness = 0.75,
    this.effectsLevel = EffectsLevel.full,
    this.standbyLayout = StandbyLayout.twoPane,
    this.nightModeTrigger = NightModeTrigger.scheduled,
    this.nightStartHour = 22,
    this.nightEndHour = 7,
    this.nightOverride,
    this.nightTintStrength = 1.0,
    this.activeFaceId,
    this.controlSystemBrightness = true,
    this.refreshRateHz = 60,
    this.orientation = AmbientOrientation.landscape,
    this.faceScale = 1.0,
    this.widgets = defaultWidgets,
    this.dockOnCharge = false,
    this.dockDelayMinutes = 0,
    this.dockStartHour = 21,
    this.dockEndHour = 8,
    this.widgetColor,
    this.faceInkColor,
    this.photos = const [],
    this.photoIntervalMinutes = defaultPhotoIntervalMinutes,
    this.showOverLockscreen = false,
    this.uiAccentColor,
    this.widgetPreferences = const WidgetPreferences(),
    this.standby = const StandbyOptions(),
  });

  final WidgetPreferences widgetPreferences;
  final StandbyOptions standby;
  List<String> get albumPhotos => standby.albums[standby.album] ?? photos;

  /// The app's own accent — tabs, toggles, sliders, selection — as packed
  /// ARGB, or null for the original teal.
  ///
  /// Chrome only. Faces keep the colours their authors gave them; that is what
  /// [faceInkColor] is for.
  final int? uiAccentColor;

  final bool is24Hour;

  /// Burn-in protection intensity, 0–1. Drives both how far the layout
  /// travels and how often, plus the sub-pixel mask opacity.
  final double burnInStrength;

  final BurnInMode burnInMode;

  /// Software luminance floor for ambient, [minAmbientBrightness]–1.0. On OLED
  /// this genuinely reduces draw because a dimmer pixel is a less-driven pixel.
  ///
  /// The same value also sets the backlight when [controlSystemBrightness] is
  /// on, so the two compound: 10% here is roughly 1% of full output. That is
  /// dark, but never zero — the controls to turn it back up stay visible.
  final double ambientBrightness;

  static const double minAmbientBrightness = 0.1;

  final EffectsLevel effectsLevel;
  final StandbyLayout standbyLayout;
  final NightModeTrigger nightModeTrigger;
  final int nightStartHour;
  final int nightEndHour;

  /// Manual override of the night tint, from the ambient control bar.
  ///
  /// Null follows [nightModeTrigger]; true and false force the tint on or off
  /// regardless of what the schedule says.
  ///
  /// This exists because a control-bar toggle has to control what is actually
  /// on screen. Without it the toggle could only move between trigger values,
  /// and switching from "always" back to "scheduled" at eleven at night left
  /// the tint on with the button unlit — the toggle appeared not to work,
  /// because the thing it changed was not the thing being looked at.
  final bool? nightOverride;

  /// How warm the night tint goes, 0–1.
  ///
  /// The tint suppresses the blue and green channels, and how far is a matter
  /// of taste and of how dark the room is — full strength is a deep amber that
  /// some people find too much to read a date through.
  final double nightTintStrength;

  /// Face shown first when ambient opens.
  final String? activeFaceId;

  /// Whether ambient may also lower the OS backlight, which saves far more
  /// than software dimming alone.
  final bool controlSystemBrightness;

  /// Display refresh rate requested while ambient mode is open, in Hz.
  ///
  /// A clock that repaints once a minute has no use for 120 Hz, but the panel
  /// still scans at whatever rate the system picked — and scanning costs power
  /// whether or not anything changed. Asking the compositor for a low rate is
  /// therefore a real saving that owes nothing to the render pipeline.
  ///
  /// Only takes effect on devices that actually expose multiple modes; the
  /// system is free to ignore the request.
  final int refreshRateHz;

  static const int minRefreshRateHz = 30;
  static const int maxRefreshRateHz = 90;

  /// Orientation ambient mode locks to.
  final AmbientOrientation orientation;

  /// Extra multiplier on how large a face is drawn in ambient mode.
  ///
  /// Faces are authored against a portrait phone canvas and the ambient screen
  /// already compensates for a landscape pane, but how far away a nightstand
  /// is varies more than any fixed number can cover.
  final double faceScale;

  /// Widget tiles to show, in the order they page.
  ///
  /// An empty list is meaningful and allowed: it means the clock pane gets the
  /// whole display without having to switch layout to do it.
  ///
  /// Stored as a list rather than a set so the paging order is part of the
  /// setting, and so a tile added in a later version does not appear in the
  /// middle of an arrangement someone had already settled on.
  final List<AmbientWidget> widgets;

  /// Whether plugging in during the window below should open the dock.
  ///
  /// Off by default, and deliberately so: an app that launches itself is a
  /// surprise the first time it happens, and it has to be asked for.
  final bool dockOnCharge;

  /// The window auto-docking applies in, as hours. Wraps past midnight the
  /// same way the night-mode schedule does — plugging in at 11pm and at 1am
  /// are the same intent.
  /// How long the charger has to stay connected before the dock opens.
  ///
  /// Zero means the moment the cable goes in, which is what this always did and
  /// is right for a phone going onto a nightstand stand. It is wrong for a
  /// phone plugged in at a desk to top up for ten minutes, where the app
  /// appearing instantly is an interruption rather than a convenience — so the
  /// wait is the user's to set.
  ///
  /// Enforced natively, by the job's minimum latency, because nothing of this
  /// app is running while the wait elapses.
  final int dockDelayMinutes;

  static const int maxDockDelayMinutes = 120;

  final int dockStartHour;
  final int dockEndHour;

  /// Whether a charger connected at [now] should open the dock.
  bool shouldDockAt(DateTime now) {
    if (!dockOnCharge) return false;
    if (dockStartHour == dockEndHour) return true;
    if (dockStartHour < dockEndHour) {
      return now.hour >= dockStartHour && now.hour < dockEndHour;
    }
    return now.hour >= dockStartHour || now.hour < dockEndHour;
  }

  /// Accent for the widget tiles, as packed ARGB.
  ///
  /// Null means follow the face on screen, which is the original behaviour and
  /// still the default: each tile picks up the hue of the clock beside it, so
  /// the pane reads as part of the same design. Setting a colour pins every
  /// tile to it instead, for people who want the pane to stay put while they
  /// page through faces.
  ///
  /// Only the accent is configurable. Tile text and the charging and low
  /// battery states are not, because those colours carry meaning rather than
  /// taste — a red battery ring that the user had turned green would be worse
  /// than no colour at all.
  final int? widgetColor;

  /// Recolours the type on every face, as packed ARGB, or null to leave each
  /// face the colours its author chose.
  ///
  /// Separate from [widgetColor] on purpose. That one tints panels the app
  /// draws; this one overrides a *design*, which is a stronger thing to do and
  /// belongs to whoever is looking at the display rather than to whoever made
  /// it. Null — the default — means no face is touched.
  ///
  /// Only type is affected. See `FaceRenderOptions.inkOverride` for why the
  /// geometry is left alone.
  final int? faceInkColor;

  /// Ink colours offered on the ambient panel. Whites and near-whites first,
  /// because the usual reason to reach for this is a face whose ink disappears
  /// against a background at night rather than a wish for a different hue.
  static const List<int> inkPalette = [
    0xFFFFFFFF,
    0xFFF2F4F8,
    0xFF111111,
    0xFF4EECD5,
    0xFFFFB877,
    0xFF9BB4FF,
    0xFFF7A8C4,
    0xFF8FE388,
  ];

  /// The palette offered in settings. Deliberately short: these are accents
  /// that hold up dimmed and night-tinted, not a full colour picker.
  static const List<int> widgetPalette = [
    0xFF4EECD5,
    0xFFFFB877,
    0xFF9BB4FF,
    0xFFF7A8C4,
    0xFF8FE388,
    0xFFE8E8E8,
  ];

  /// Names of the pictures the Photos tile cycles through, in the app's own
  /// image store.
  ///
  /// Names rather than paths, and for the same reason a face records a name:
  /// the file is a copy this app made and validated, not a location on the
  /// device that the app was pointed at once and would keep reading forever.
  final List<String> photos;

  /// A slideshow of one is a picture, which is fine; of none is an empty tile.
  bool get hasPhotos => photos.isNotEmpty;

  static const int maxPhotos = 24;

  /// How long one picture stays up, in minutes.
  ///
  /// Minutes rather than seconds, and that is a constraint rather than a
  /// preference: the ambient screen wakes on the minute boundary unless
  /// something visible genuinely needs 1 Hz, and a slideshow that advanced
  /// between those wakeups would either be late or would put the whole display
  /// on a per-second tick to change a photograph. Whole minutes are what this
  /// screen can honour exactly and for free.
  final int photoIntervalMinutes;

  static const int defaultPhotoIntervalMinutes = 2;
  static const int minPhotoIntervalMinutes = 1;

  /// An hour. Past that the slideshow is a picture that occasionally changes,
  /// which is a wallpaper — and there is a background image for that.
  static const int maxPhotoIntervalMinutes = 60;

  /// Whether ambient mode may draw itself in front of the keyguard.
  ///
  /// Off by default and asked for explicitly, because the honest description of
  /// it is "put something on my lock screen": a phone left on a desk shows its
  /// clock, and its now-playing badge, to whoever walks past. The keyguard
  /// itself stays armed underneath — nothing here unlocks anything — but the
  /// display is no longer blank, and that is the user's call to make.
  final bool showOverLockscreen;

  static const double minFaceScale = 0.7;
  static const double maxFaceScale = 1.6;

  /// The three tiles the app has always shown, in their original order.
  static const List<AmbientWidget> defaultWidgets = [
    AmbientWidget.calendar,
    AmbientWidget.battery,
    AmbientWidget.analog,
  ];

  /// Whether the warm tint should be active at [now].
  ///
  /// A manual override outranks the schedule — it is the more recent and more
  /// specific instruction, and it is the one the user can see a button for.
  bool isNightModeActive(DateTime now) =>
      nightOverride ??
      switch (nightModeTrigger) {
        NightModeTrigger.off => false,
        NightModeTrigger.always => true,
        NightModeTrigger.scheduled => _inNightWindow(now.hour),
      };

  /// Whether the tint the schedule alone would apply differs from what is
  /// showing, so the UI can offer to hand control back.
  bool get isNightOverridden => nightOverride != null;

  /// Whether the ambient screen has to wake every second for these widgets.
  bool get widgetsNeedSecondTicks =>
      widgets.any((widget) => widget.needsSecondTicks);

  bool _inNightWindow(int hour) {
    if (nightStartHour == nightEndHour) return false;
    // The window normally wraps past midnight (22 -> 7), so a plain range
    // check is wrong for the common case.
    if (nightStartHour < nightEndHour) {
      return hour >= nightStartHour && hour < nightEndHour;
    }
    return hour >= nightStartHour || hour < nightEndHour;
  }

  AppSettings copyWith({
    bool? is24Hour,
    double? burnInStrength,
    BurnInMode? burnInMode,
    double? ambientBrightness,
    EffectsLevel? effectsLevel,
    StandbyLayout? standbyLayout,
    NightModeTrigger? nightModeTrigger,
    int? nightStartHour,
    int? nightEndHour,
    bool? nightOverride,
    double? nightTintStrength,
    String? activeFaceId,
    bool? controlSystemBrightness,
    int? refreshRateHz,
    AmbientOrientation? orientation,
    double? faceScale,
    List<AmbientWidget>? widgets,
    bool? dockOnCharge,
    int? dockDelayMinutes,
    int? dockStartHour,
    int? dockEndHour,
    int? widgetColor,
    int? faceInkColor,
    int? photoIntervalMinutes,
    bool? showOverLockscreen,
    List<String>? photos,
    int? uiAccentColor,
    WidgetPreferences? widgetPreferences,
    StandbyOptions? standby,
    // Null is the default accent, so it needs a flag like the other colours.
    bool clearUiAccent = false,
    // Nullable, so passing null cannot mean "go back to following the face".
    bool clearWidgetColor = false,
    // Same reasoning as `clearWidgetColor`: null is this field's resting
    // state, so it needs a flag to be set back to it deliberately.
    bool clearFaceInk = false,
    // `activeFaceId` is nullable, so passing null cannot mean "clear it".
    // This flag is how the caller says so explicitly.
    bool clearActiveFace = false,
    // Same for the night override, where null is its resting state rather than
    // an absent value: this is how the schedule is handed back control.
    bool clearNightOverride = false,
  }) => AppSettings(
    is24Hour: is24Hour ?? this.is24Hour,
    burnInStrength: burnInStrength ?? this.burnInStrength,
    burnInMode: burnInMode ?? this.burnInMode,
    ambientBrightness: ambientBrightness ?? this.ambientBrightness,
    effectsLevel: effectsLevel ?? this.effectsLevel,
    standbyLayout: standbyLayout ?? this.standbyLayout,
    nightModeTrigger: nightModeTrigger ?? this.nightModeTrigger,
    nightStartHour: nightStartHour ?? this.nightStartHour,
    nightEndHour: nightEndHour ?? this.nightEndHour,
    nightOverride: clearNightOverride
        ? null
        : (nightOverride ?? this.nightOverride),
    nightTintStrength: nightTintStrength ?? this.nightTintStrength,
    activeFaceId: clearActiveFace ? null : (activeFaceId ?? this.activeFaceId),
    controlSystemBrightness:
        controlSystemBrightness ?? this.controlSystemBrightness,
    refreshRateHz: refreshRateHz ?? this.refreshRateHz,
    orientation: orientation ?? this.orientation,
    faceScale: faceScale ?? this.faceScale,
    widgets: widgets ?? this.widgets,
    dockOnCharge: dockOnCharge ?? this.dockOnCharge,
    dockDelayMinutes: dockDelayMinutes ?? this.dockDelayMinutes,
    dockStartHour: dockStartHour ?? this.dockStartHour,
    dockEndHour: dockEndHour ?? this.dockEndHour,
    widgetColor: clearWidgetColor ? null : (widgetColor ?? this.widgetColor),
    faceInkColor: clearFaceInk ? null : (faceInkColor ?? this.faceInkColor),
    photos: photos ?? this.photos,
    photoIntervalMinutes: photoIntervalMinutes ?? this.photoIntervalMinutes,
    showOverLockscreen: showOverLockscreen ?? this.showOverLockscreen,
    uiAccentColor: clearUiAccent ? null : (uiAccentColor ?? this.uiAccentColor),
    widgetPreferences: widgetPreferences ?? this.widgetPreferences,
    standby: standby ?? this.standby,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.is24Hour == is24Hour &&
      other.burnInStrength == burnInStrength &&
      other.burnInMode == burnInMode &&
      other.ambientBrightness == ambientBrightness &&
      other.effectsLevel == effectsLevel &&
      other.standbyLayout == standbyLayout &&
      other.nightModeTrigger == nightModeTrigger &&
      other.nightStartHour == nightStartHour &&
      other.nightEndHour == nightEndHour &&
      other.nightOverride == nightOverride &&
      other.nightTintStrength == nightTintStrength &&
      other.activeFaceId == activeFaceId &&
      other.controlSystemBrightness == controlSystemBrightness &&
      other.refreshRateHz == refreshRateHz &&
      other.orientation == orientation &&
      other.faceScale == faceScale &&
      other.dockOnCharge == dockOnCharge &&
      other.dockDelayMinutes == dockDelayMinutes &&
      other.dockStartHour == dockStartHour &&
      other.dockEndHour == dockEndHour &&
      other.widgetColor == widgetColor &&
      other.faceInkColor == faceInkColor &&
      other.photoIntervalMinutes == photoIntervalMinutes &&
      other.showOverLockscreen == showOverLockscreen &&
      other.uiAccentColor == uiAccentColor &&
      other.widgetPreferences == widgetPreferences &&
      other.standby == standby &&
      listEquals(other.widgets, widgets) &&
      listEquals(other.photos, photos);

  // `hashAll` rather than `hash`, which takes at most twenty fields — a limit
  // this class has now outgrown.
  @override
  int get hashCode => Object.hashAll([
    is24Hour,
    burnInStrength,
    burnInMode,
    ambientBrightness,
    effectsLevel,
    standbyLayout,
    nightModeTrigger,
    nightStartHour,
    nightEndHour,
    nightOverride,
    nightTintStrength,
    activeFaceId,
    controlSystemBrightness,
    refreshRateHz,
    orientation,
    faceScale,
    Object.hashAll(widgets),
    dockOnCharge,
    dockDelayMinutes,
    dockStartHour,
    dockEndHour,
    widgetColor,
    faceInkColor,
    Object.hashAll(photos),
    photoIntervalMinutes,
    showOverLockscreen,
    uiAccentColor,
    widgetPreferences,
    standby,
  ]);
}
