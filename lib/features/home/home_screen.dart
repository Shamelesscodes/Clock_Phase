import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../domain/clock_face.dart';
import '../../domain/face_templates.dart';
import '../../render/face_painter.dart';
import '../../render/face_view.dart';
import '../editor/editor_screen.dart';
import '../standby/standby_screen.dart';

/// The face gallery and the entry point into ambient mode.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  /// Category filter, or null for everything.
  ///
  /// Local to the screen rather than stored in settings: it is a way of
  /// looking through a list, not a preference — coming back to the app and
  /// finding most of the library apparently missing would be alarming.
  String? _category;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(faceLibraryProvider);
    final settings = ref.watch(settingsProvider);

    final faces = library.valueOrNull ?? const <ClockFace>[];
    final active = faces.isEmpty
        ? null
        : faces.firstWhere(
            (f) => f.id == settings.activeFaceId,
            orElse: () => faces.first,
          );

    return AmbientBackdrop(
      tint: active == null ? null : Color(active.background.accentColor),
      child: SafeArea(
        bottom: false,
        child: library.when(
          loading: () => const Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Tokens.inkTertiary,
              ),
            ),
          ),
          error: (error, _) => _ErrorState(message: '$error'),
          data: (faces) => CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    Tokens.spaceLg,
                    Tokens.spaceLg,
                    Tokens.spaceLg,
                    Tokens.spaceMd,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Clock Phase', style: Tokens.display),
                      const SizedBox(height: 4),
                      Text(
                        '${faces.length} faces · tap to preview, hold to edit',
                        style: Tokens.secondary,
                      ),
                    ],
                  ),
                ),
              ),

              if (active != null)
                SliverToBoxAdapter(child: _StandbyHero(face: active)),

              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.spaceLg,
                  Tokens.spaceLg,
                  Tokens.spaceLg,
                  Tokens.spaceSm,
                ),
                sliver: SliverToBoxAdapter(
                  child: SectionLabel(
                    _category == null ? 'All faces' : _category!,
                  ),
                ),
              ),

              SliverToBoxAdapter(
                child: _CategoryBar(
                  categories: _categoriesOf(faces),
                  selected: _category,
                  total: faces.length,
                  onSelected: (value) => setState(() => _category = value),
                ),
              ),

              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Tokens.spaceLg,
                  Tokens.spaceMd,
                  Tokens.spaceLg,
                  120,
                ),
                sliver: Builder(
                  builder: (context) {
                    final shown = [
                      for (final face in faces)
                        if (_category == null || face.category == _category)
                          face,
                    ];
                    return SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 260,
                            mainAxisSpacing: Tokens.spaceMd,
                            crossAxisSpacing: Tokens.spaceMd,
                            childAspectRatio: 0.78,
                          ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _FaceCard(
                          face: shown[index],
                          isActive: shown[index].id == active?.id,
                        ),
                        childCount: shown.length,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Categories present in the library, in the order the faces appear.
  ///
  /// Derived from the faces rather than a fixed list, so a category that only
  /// exists on an imported face still gets a chip and one nothing uses does
  /// not get an empty one.
  static List<String> _categoriesOf(List<ClockFace> faces) {
    final seen = <String>[];
    for (final face in faces) {
      if (!seen.contains(face.category)) seen.add(face.category);
    }
    return seen;
  }
}

/// Horizontal row of category filters.
class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.categories,
    required this.selected,
    required this.total,
    required this.onSelected,
  });

  final List<String> categories;
  final String? selected;
  final int total;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    // One category means the filter can only ever say "all of them".
    if (categories.length < 2) return const SizedBox.shrink();

    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceLg),
        children: [
          _CategoryChip(
            label: 'All',
            count: total,
            active: selected == null,
            onTap: () => onSelected(null),
          ),
          for (final category in categories) ...[
            const SizedBox(width: Tokens.spaceSm),
            _CategoryChip(
              label: category,
              active: selected == category,
              // Tapping the active chip clears it, so the filter can be
              // undone without hunting for the "All" chip off to the left.
              onTap: () => onSelected(selected == category ? null : category),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.count,
  });

  final String label;
  final int? count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      padding: const EdgeInsets.symmetric(horizontal: 15),
      onTap: onTap,
      tint: active ? Tokens.accent : null,
      elevated: active,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: Tokens.secondary.copyWith(
              fontSize: 13,
              color: active ? Tokens.accent : Tokens.inkSecondary,
            ),
          ),
          if (count != null) ...[
            const SizedBox(width: 6),
            Text(
              '$count',
              style: Tokens.mono.copyWith(
                fontSize: 11,
                color: active ? Tokens.accent : Tokens.inkTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Large preview of the currently selected face with the primary action.
class _StandbyHero extends ConsumerWidget {
  const _StandbyHero({required this.face});

  final ClockFace face;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final battery = ref.watch(batteryProvider);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Tokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: Tokens.cardRadius,
            child: AspectRatio(
              // Landscape, to preview the shape ambient mode actually uses.
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LiveFaceView(
                    face: face,
                    batteryPercent: battery.percent,
                    isCharging: battery.isCharging,
                    options: FaceRenderOptions(
                      sizeScale: 1.1,
                      is24Hour: settings.is24Hour,
                      effects: settings.effectsLevel,
                    ),
                  ),
                  Positioned(
                    left: 14,
                    top: 12,
                    child: _Pill(
                      text: face.name,
                      tint: Color(face.background.accentColor),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Tokens.spaceMd),
          Row(
            children: [
              Expanded(
                child: _PrimaryButton(
                  icon: Icons.nightlight_round,
                  label: 'Start StandBy',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => StandbyScreen(initialFaceId: face.id),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: Tokens.spaceSm),
              _IconButton(
                icon: Icons.edit_outlined,
                onTap: () => openEditor(context, ref, face),
              ),
              const SizedBox(width: Tokens.spaceSm),
              _IconButton(
                icon: Icons.add,
                onTap: () => openEditor(
                  context,
                  ref,
                  blankFace(seed: DateTime.now().millisecondsSinceEpoch),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FaceCard extends ConsumerWidget {
  const _FaceCard({required this.face, required this.isActive});

  final ClockFace face;
  final bool isActive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final tint = Color(face.background.accentColor);

    return GestureDetector(
      onLongPress: () => openEditor(context, ref, face),
      child: GlassSurface(
        tint: tint,
        elevated: isActive,
        onTap: () => ref
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(activeFaceId: face.id)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: ClipRRect(
                  borderRadius: Tokens.tileRadius,
                  child: FaceThumbnail(
                    face: face,
                    options: FaceRenderOptions(
                      is24Hour: settings.is24Hour,
                      effects: settings.effectsLevel,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          face.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.body.weighted(FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          face.isBuiltIn
                              ? face.category
                              : 'Yours · ${face.category}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tokens.secondary.copyWith(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (isActive)
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: tint,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.tint});

  final String text;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: Tokens.ambientBlack.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: Tokens.secondary.copyWith(
          fontSize: 11.5,
          color: Tokens.inkPrimary,
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 50,
        decoration: BoxDecoration(
          color: Tokens.accent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: const Color(0xFF04120F)),
            const SizedBox(width: 9),
            Text(
              label,
              style: Tokens.body
                  .weighted(FontWeight.w700)
                  .copyWith(color: const Color(0xFF04120F)),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      elevated: true,
      child: SizedBox(
        width: 50,
        height: 50,
        child: Icon(icon, size: 19, color: Tokens.inkPrimary),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tokens.spaceXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Tokens.danger, size: 28),
            const SizedBox(height: Tokens.spaceMd),
            Text('Could not load faces', style: Tokens.title),
            const SizedBox(height: Tokens.spaceSm),
            Text(message, textAlign: TextAlign.center, style: Tokens.secondary),
          ],
        ),
      ),
    );
  }
}
