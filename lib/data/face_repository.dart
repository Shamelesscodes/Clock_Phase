import 'dart:io';

import '../domain/clock_face.dart';
import 'local/builtin_faces.dart';
import 'local/face_dao.dart';
import 'package/clock_package.dart';

/// Single source of truth for the faces the app can show.
///
/// Merges the read-only bundled faces with the user's saved library. A user
/// face with the same id as a built-in shadows it, which is what makes
/// "customize a built-in" work: the fork keeps the original's identity in
/// [ClockFace.parentClockId] while taking over its slot.
class FaceRepository {
  FaceRepository(this._dao);

  final FaceDao _dao;

  Future<List<ClockFace>> listAll() async {
    final builtIns = await BuiltInFaces.load();
    final stored = await _dao.getAll();
    final userFaces = stored.map((s) => s.face).toList();
    final shadowed = userFaces.map((f) => f.id).toSet();

    return [...builtIns.where((f) => !shadowed.contains(f.id)), ...userFaces];
  }

  /// User-created faces only — what the Library screen manages.
  Future<List<StoredFace>> listUserFaces() => _dao.getAll();

  Future<ClockFace?> findById(String id) async {
    final stored = await _dao.getById(id);
    if (stored != null) return stored.face;
    return BuiltInFaces.byId(id);
  }

  Future<void> save(ClockFace face) => _dao.upsert(face);

  Future<void> delete(String id) => _dao.delete(id);

  Future<void> setFavorite(String id, bool value) =>
      _dao.setFavorite(id, value);

  /// Copies a face into the user's library under a fresh id.
  ///
  /// Built-ins live in the bundle and cannot be written to, so editing one
  /// has to produce a copy — this is that operation, and it also handles the
  /// plain "duplicate" action from the library.
  Future<ClockFace> duplicate(ClockFace source, {String? newName}) async {
    final copy = source.duplicate(
      nowMillis: DateTime.now().millisecondsSinceEpoch,
      newName: newName,
    );
    await _dao.upsert(copy);
    return copy;
  }

  // ── packages ────────────────────────────────────────────────────────────

  /// Imports a `.clock` file into the library.
  ///
  /// The incoming id is honored unless it would collide with something the
  /// user already has; overwriting an existing face because a stranger's
  /// package happened to reuse its id would be data loss.
  Future<ClockFace> importPackage(File file) async {
    final imported = await ClockPackage.readFile(file);

    var face = imported;
    if (await _dao.exists(face.id) || BuiltInFaces.ids.contains(face.id)) {
      face = face.copyWith(
        id: '${face.id}_${DateTime.now().millisecondsSinceEpoch}',
      );
    }

    await _dao.upsert(face);
    return face;
  }

  Future<File> exportPackage(ClockFace face, Directory directory) =>
      ClockPackage.writeTo(face, directory);
}
