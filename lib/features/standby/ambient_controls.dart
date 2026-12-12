import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../domain/app_settings.dart';

/// Transient control bar revealed by tapping the ambient screen.
///
/// Hidden by default and removed from the tree entirely when hidden — not
/// merely faded to zero opacity — so nothing here costs anything while the
/// display is just sitting there being a clock.
class AmbientControls extends StatefulWidget {
  const AmbientControls({
    super.key,
    required this.visible,
    required this.settings,
    required this.now,
    required this.faceName,
    required this.hasWidgets,
    required this.onExit,
    this.onLock,
    required this.onSettingsChanged,
    required this.onKeepAlive,
  });

  final bool visible;
  final AppSettings settings;

  /// The current time, needed because whether night mode is *on* depends on
  /// it — the chip reports the tint actually being applied, not a stored enum.
  final DateTime now;

  final String faceName;

  /// Whether there is a widget pane to arrange at all. With no tiles chosen the
  /// layout control has nothing to switch between, so it is left out.
  final bool hasWidgets;

  final VoidCallback onExit;
  final VoidCallback? onLock;
  final void Function(AppSettings Function(AppSettings)) onSettingsChanged;

  /// Restarts the auto-hide countdown.
  ///
  /// Called on every touch inside the panel, so reading through the options
  /// does not make the bar vanish mid-thought.
  final VoidCallback onKeepAlive;

  @override
  State<AmbientControls> createState() => _AmbientControlsState();
}

class _AmbientControlsState extends State<AmbientControls> {
  /// Whether the settings panel is open.
  ///
  /// Local, and dropped along with the bar: this is a glance at a few options,
  /// not a mode the screen can be left sitting in all night.
  bool _panelOpen = false;

  @override
  void didUpdateWidget(AmbientControls old) {
    super.didUpdateWidget(old);
    // The bar timed out or was tapped away; the panel goes with it.
    if (!widget.visible && _panelOpen) _panelOpen = false;
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final onSettingsChanged = widget.onSettingsChanged;

    // What the screen is doing right now, which is the only thing a toggle in
    // front of that screen can honestly report.
    final nightOn = settings.isNightModeActive(widget.now);

    return AnimatedSwitcher(
      duration: Tokens.motionBase,
      switchInCurve: Tokens.motionCurve,
      child: !widget.visible
          ? const SizedBox.shrink()
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(Tokens.spaceMd),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _ControlChip(
                          icon: Icons.arrow_back_rounded,
                          label: 'Exit',
                          onTap: widget.onExit,
                        ),
                        const Spacer(),
                        _FaceBadge(name: widget.faceName),
                        const Spacer(),
                        // Reports and sets the tint itself rather than the
                        // trigger behind it. Toggling used to swap "always"
                        // for "scheduled", which at night is still on — so
                        // the button unlit while the screen stayed amber.
                        //
                        // The override it writes is deliberately temporary:
                        // it is not persisted, and the settings screen offers
                        // to hand the schedule back, so a manual answer at
                        // 11 pm never quietly becomes a permanent one.
                        _ControlChip(
                          icon: nightOn
                              ? Icons.nightlight_round
                              : Icons.nightlight_outlined,
                          label: 'Night',
                          active: nightOn,
                          onTap: () => onSettingsChanged(
                            (s) => s.copyWith(nightOverride: !nightOn),
                          ),
                        ),
                      ],
                    ),

                    const Spacer(),

                    // Above the button that opened it and aligned to the same
                    // edge, so the panel reads as belonging to that button
                    // rather than as a dialog that took over the screen.
                    if (_panelOpen)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            bottom: Tokens.spaceSm,
                          ),
                          child: _SettingsPanel(
                            settings: settings,
                            hasWidgets: widget.hasWidgets,
                            onChanged: onSettingsChanged,
                            onKeepAlive: widget.onKeepAlive,
                          ),
                        ),
                      ),

                    Row(
                      children: [
                        Expanded(
                          child: _BrightnessBar(
                            value: settings.ambientBrightness,
                            onChanged: (v) => onSettingsChanged(
                              (s) => s.copyWith(ambientBrightness: v),
                            ),
                          ),
                        ),
                        const SizedBox(width: Tokens.spaceSm),
                        if (widget.onLock != null)
                          IconButton(
                            tooltip: 'Lock layout (hold screen to unlock)',
                            icon: const Icon(Icons.lock_outline),
                            onPressed: widget.onLock,
                          ),
                        // Bottom right, on the same timer as everything else
                        // here: it exists for the few seconds after a tap and
                        // then the screen goes back to being a clock.
                        _RoundButton(
                          icon: _panelOpen
                              ? Icons.close_rounded
                              : Icons.tune_rounded,
                          active: _panelOpen,
                          onTap: () {
                            setState(() => _panelOpen = !_panelOpen);
                            widget.onKeepAlive();
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The handful of settings worth changing while looking at the clock.
///
/// Deliberately not the settings screen in miniature. What belongs here is what
/// you would want to change *because of what is in front of you right now* —
/// the face is too small, the pane is in the way, the glow is too much at
/// 3am — and nothing that needs reading or deciding. Everything else stays
/// where it is.
class _SettingsPanel extends StatelessWidget {
  const _SettingsPanel({
    required this.settings,
    required this.hasWidgets,
    required this.onChanged,
    required this.onKeepAlive,
  });

  final AppSettings settings;
  final bool hasWidgets;
  final void Function(AppSettings Function(AppSettings)) onChanged;
  final VoidCallback onKeepAlive;

  @override
  Widget build(BuildContext context) {
    // Any touch counts as someone still being here, including a drag on the
    // slider that never becomes a tap.
    return Listener(
      onPointerDown: (_) => onKeepAlive(),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: GlassSurface(
          elevated: true,
          // Sits directly on a clock face, so it cannot be see-through.
          opaque: true,
          padding: const EdgeInsets.all(Tokens.spaceMd),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasWidgets) ...[
                _PanelSegments<StandbyLayout>(
                  label: 'Layout',
                  value: settings.standbyLayout,
                  options: const [
                    (StandbyLayout.fullBleed, 'Clock'),
                    (StandbyLayout.twoPane, 'Both'),
                    (StandbyLayout.widgetOnly, 'Widgets'),
                  ],
                  onChanged: (v) =>
                      onChanged((s) => s.copyWith(standbyLayout: v)),
                ),
                const SizedBox(height: Tokens.spaceMd),
              ],

              _PanelSegments<EffectsLevel>(
                label: 'Effects',
                value: settings.effectsLevel,
                options: [
                  for (final level in EffectsLevel.values) (level, level.title),
                ],
                onChanged: (v) => onChanged((s) => s.copyWith(effectsLevel: v)),
              ),
              const SizedBox(height: Tokens.spaceMd),

              _PanelSegments<bool>(
                label: 'Time',
                value: settings.is24Hour,
                options: const [(true, '24-hour'), (false, '12-hour')],
                onChanged: (v) => onChanged((s) => s.copyWith(is24Hour: v)),
              ),
              const SizedBox(height: Tokens.spaceSm),

              _PanelSlider(
                label: 'Face size',
                value: settings.faceScale,
                min: AppSettings.minFaceScale,
                max: AppSettings.maxFaceScale,
                format: (v) => '${(v * 100).round()}%',
                onChanged: (v) => onChanged((s) => s.copyWith(faceScale: v)),
              ),
              const SizedBox(height: Tokens.spaceSm),

              // Belongs here rather than in the settings list because the
              // reason to reach for it is always something on screen: a face
              // whose ink vanishes into its own background once the display is
              // dimmed, or one whose colour is wrong for the room at 3am.
              _InkPicker(
                value: settings.faceInkColor,
                onChanged: (v) => onChanged(
                  (s) => v == null
                      ? s.copyWith(clearFaceInk: true)
                      : s.copyWith(faceInkColor: v),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Swatches for the colour every face draws its type in.
///
/// The first option hands the choice back: faces are designed objects and their
/// author picked those colours, so "as designed" has to be reachable in one tap
/// rather than by hunting for whichever swatch happens to match.
class _InkPicker extends StatelessWidget {
  const _InkPicker({required this.value, required this.onChanged});

  /// Packed ARGB, or null while every face keeps its own colours.
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('TEXT COLOUR', style: Tokens.overline),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Swatch(
              selected: value == null,
              // Struck through rather than left blank: an empty circle beside
              // seven filled ones reads as a colour that failed to load.
              child: const Icon(
                Icons.format_color_reset_rounded,
                size: 15,
                color: Tokens.inkSecondary,
              ),
              onTap: () => onChanged(null),
            ),
            for (final argb in AppSettings.inkPalette)
              _Swatch(
                selected: value == argb,
                color: Color(argb),
                onTap: () => onChanged(argb),
              ),
          ],
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.selected,
    required this.onTap,
    this.color,
    this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Color? color;
  final Widget? child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        border: Border.all(
          // The ring is the whole selection cue, so it has to survive against
          // a white swatch and a near-black one alike.
          color: selected ? Tokens.accentWarm : Tokens.hairlineStrong,
          width: selected ? 2 : 1,
        ),
      ),
      child: child,
    ),
  );
}

/// A compact one-of-N picker, sized for the ambient panel rather than a form.
class _PanelSegments<T> extends StatelessWidget {
  const _PanelSegments({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: Tokens.overline),
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            color: Tokens.hairline,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            children: [
              for (final (option, text) in options)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(option),
                    child: AnimatedContainer(
                      duration: Tokens.motionFast,
                      curve: Tokens.motionCurve,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        color: option == value
                            ? Tokens.inkPrimary.withValues(alpha: 0.14)
                            : null,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        text,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tokens.secondary.copyWith(
                          fontSize: 12.5,
                          color: option == value
                              ? Tokens.inkPrimary
                              : Tokens.inkTertiary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PanelSlider extends StatelessWidget {
  const _PanelSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label.toUpperCase(), style: Tokens.overline)),
            Text(
              format(value),
              style: Tokens.mono.copyWith(
                fontSize: 12,
                color: Tokens.inkPrimary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 3,
            activeTrackColor: Tokens.inkSecondary,
            inactiveTrackColor: Tokens.hairlineStrong,
            thumbColor: Tokens.inkPrimary,
            overlayShape: SliderComponentShape.noOverlay,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// A round icon button sized for a thumb, in the ambient chrome's idiom.
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) => GlassSurface(
    borderRadius: BorderRadius.circular(999),
    padding: const EdgeInsets.all(12),
    onTap: onTap,
    tint: active ? Tokens.accentWarm : null,
    child: Icon(
      icon,
      size: 20,
      color: active ? Tokens.accentWarm : Tokens.inkSecondary,
    ),
  );
}

class _FaceBadge extends StatelessWidget {
  const _FaceBadge({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Text(
        name,
        style: Tokens.secondary.copyWith(color: Tokens.inkPrimary),
      ),
    );
  }
}

class _ControlChip extends StatelessWidget {
  const _ControlChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? Tokens.accentWarm : Tokens.inkSecondary;
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      onTap: onTap,
      tint: active ? Tokens.accentWarm : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 7),
          Text(label, style: Tokens.secondary.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Brightness slider, floored at [AppSettings.minAmbientBrightness].
///
/// The floor is deliberate: this control can dim the backlight, and a value
/// that reaches zero would leave the user staring at a black screen with no
/// visible way to undo it.
class _BrightnessBar extends StatelessWidget {
  const _BrightnessBar({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      child: Row(
        children: [
          const Icon(
            Icons.brightness_low_rounded,
            size: 18,
            color: Tokens.inkTertiary,
          ),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                activeTrackColor: Tokens.inkSecondary,
                inactiveTrackColor: Tokens.hairlineStrong,
                thumbColor: Tokens.inkPrimary,
                overlayShape: SliderComponentShape.noOverlay,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              ),
              child: Slider(
                value: value.clamp(AppSettings.minAmbientBrightness, 1.0),
                min: AppSettings.minAmbientBrightness,
                onChanged: onChanged,
              ),
            ),
          ),
          const Icon(
            Icons.brightness_high_rounded,
            size: 18,
            color: Tokens.inkSecondary,
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 42,
            child: Text(
              '${(value * 100).round()}%',
              textAlign: TextAlign.right,
              style: Tokens.mono.copyWith(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
