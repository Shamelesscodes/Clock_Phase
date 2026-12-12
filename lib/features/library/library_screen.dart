import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/providers.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../data/local/face_dao.dart';
import '../../data/package/clock_package.dart';
import '../../domain/clock_face.dart';
import '../../domain/face_templates.dart';
import '../../render/face_painter.dart';
import '../../render/face_view.dart';
import '../editor/editor_screen.dart';

/// The user's own faces, plus import/export.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  late Future<List<StoredFace>> _future = _load();

  Future<List<StoredFace>> _load() =>
      ref.read(faceRepositoryProvider).listUserFaces();

  void _reload() {
    setState(() => _future = _load());
    ref.read(faceLibraryProvider.notifier).refresh();
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: Tokens.body),
        backgroundColor: error ? Tokens.danger.withValues(alpha: 0.2) : null,
      ),
    );
  }

  Future<void> _import() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        withData: false,
      );
      final path = result?.files.single.path;
      if (path == null) return;

      if (!path.toLowerCase().endsWith('.${ClockPackage.extension}') &&
          !path.toLowerCase().endsWith('.zip')) {
        _toast('Pick a .clock package file.', error: true);
        return;
      }

      final face = await ref
          .read(faceRepositoryProvider)
          .importPackage(File(path));
      _reload();
      _toast('Imported "${face.name}".');
    } on PackageException catch (e) {
      _toast(e.message, error: true);
    } on Object catch (e) {
      _toast('Import failed: $e', error: true);
    }
  }

  Future<void> _export(ClockFace face) async {
    try {
      // Written to a temp dir first: the share sheet needs a real file, and
      // this never touches the user's own storage without them choosing to.
      final dir = await getTemporaryDirectory();
      final file = await ref
          .read(faceRepositoryProvider)
          .exportPackage(face, dir);
      await Share.shareXFiles([
        XFile(file.path, mimeType: 'application/zip'),
      ], text: '${face.name} — Clock Phase face');
    } on Object catch (e) {
      _toast('Export failed: $e', error: true);
    }
  }

  Future<void> _delete(ClockFace face) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Tokens.surfaceRaised,
        title: Text('Delete "${face.name}"?', style: Tokens.title),
        content: Text('This cannot be undone.', style: Tokens.secondary),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete', style: TextStyle(color: Tokens.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await ref.read(faceLibraryProvider.notifier).delete(face.id);
    _reload();
    _toast('Deleted "${face.name}".');
  }

  @override
  Widget build(BuildContext context) {
    return AmbientBackdrop(
      alignment: const Alignment(0.7, -0.85),
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Tokens.spaceLg,
                Tokens.spaceLg,
                Tokens.spaceLg,
                Tokens.spaceMd,
              ),
              child: Row(
                children: [
                  Expanded(child: Text('Library', style: Tokens.display)),
                  _RoundAction(
                    icon: Icons.file_download_outlined,
                    onTap: _import,
                  ),
                  const SizedBox(width: Tokens.spaceSm),
                  _RoundAction(
                    icon: Icons.add,
                    filled: true,
                    onTap: () async {
                      await openEditor(
                        context,
                        ref,
                        blankFace(seed: DateTime.now().millisecondsSinceEpoch),
                      );
                      _reload();
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<StoredFace>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Tokens.inkTertiary,
                        ),
                      ),
                    );
                  }
                  final faces = snapshot.data ?? const <StoredFace>[];
                  if (faces.isEmpty) return const _EmptyLibrary();

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(
                      Tokens.spaceLg,
                      0,
                      Tokens.spaceLg,
                      120,
                    ),
                    itemCount: faces.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: Tokens.spaceMd),
                    itemBuilder: (context, index) {
                      final stored = faces[index];
                      return _LibraryRow(
                        stored: stored,
                        onEdit: () async {
                          await openEditor(context, ref, stored.face);
                          _reload();
                        },
                        onDuplicate: () async {
                          await ref
                              .read(faceLibraryProvider.notifier)
                              .duplicate(stored.face);
                          _reload();
                        },
                        onExport: () => _export(stored.face),
                        onDelete: () => _delete(stored.face),
                      );
                    },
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

class _LibraryRow extends ConsumerWidget {
  const _LibraryRow({
    required this.stored,
    required this.onEdit,
    required this.onDuplicate,
    required this.onExport,
    required this.onDelete,
  });

  final StoredFace stored;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final face = stored.face;
    final settings = ref.watch(settingsProvider);

    return GlassSurface(
      tint: Color(face.background.accentColor),
      onTap: onEdit,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 108,
              height: 68,
              child: FaceThumbnail(
                face: face,
                options: FaceRenderOptions(
                  is24Hour: settings.is24Hour,
                  effects: settings.effectsLevel,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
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
                const SizedBox(height: 3),
                Text(
                  '${face.elements.length} elements · ${face.category}',
                  style: Tokens.secondary.copyWith(fontSize: 12),
                ),
                if (face.isForked)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      'Based on ${face.originalCreator ?? "another face"}',
                      style: Tokens.secondary.copyWith(
                        fontSize: 11,
                        color: Tokens.inkTertiary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(
              Icons.more_vert,
              size: 19,
              color: Tokens.inkTertiary,
            ),
            color: Tokens.surfaceRaised,
            onSelected: (value) => switch (value) {
              'edit' => onEdit(),
              'duplicate' => onDuplicate(),
              'export' => onExport(),
              'delete' => onDelete(),
              _ => null,
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'edit', child: Text('Edit')),
              const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              const PopupMenuItem(
                value: 'export',
                child: Text('Export .clock'),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: Text('Delete', style: TextStyle(color: Tokens.danger)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tokens.spaceXl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Nothing here yet',
              style: const TextStyle(
                fontFamily: Tokens.fontSerif,
                fontSize: 34,
                height: 1.1,
                color: Tokens.inkPrimary,
              ),
            ),
            const SizedBox(height: Tokens.spaceSm),
            Text(
              'Faces you create or import will live here.\n'
              'Long-press any face on the Faces tab to start from it.',
              textAlign: TextAlign.center,
              style: Tokens.secondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: Tokens.accent,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.add, size: 20, color: Color(0xFF04120F)),
        ),
      );
    }
    return GlassSurface(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      elevated: true,
      child: SizedBox(
        width: 42,
        height: 42,
        child: Icon(icon, size: 19, color: Tokens.inkPrimary),
      ),
    );
  }
}
