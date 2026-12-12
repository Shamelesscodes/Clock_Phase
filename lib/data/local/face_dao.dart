import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/clock_face.dart';
import '../face_codec.dart';

/// A stored face plus the bookkeeping columns that are not part of the
/// portable design payload.
class StoredFace {
  const StoredFace({
    required this.face,
    required this.createdAt,
    required this.updatedAt,
    this.isFavorite = false,
  });

  final ClockFace face;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isFavorite;
}

/// SQLite persistence for user-owned clock faces.
///
/// The design itself is stored as its serialized `design.json` in a single
/// column rather than being shredded across relational tables. The schema is
/// a document format with a nested, polymorphic element list; normalizing it
/// would mean a migration every time an element gains a property, and the app
/// never queries *inside* a design — only ever by id or by list.
class FaceDao {
  FaceDao._(this._db);

  final Database _db;

  static const String databaseName = 'openclock.db';
  static const int schemaVersion = 2;
  static const String _table = 'clock_faces';

  static Future<FaceDao> open({String? directory}) async {
    final dir = directory ?? await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, databaseName),
      version: schemaVersion,
      onCreate: (db, version) => _createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) async {
        // v1 predates the favorite column. Designs themselves are versioned
        // inside their JSON, so no payload migration is needed here.
        if (oldVersion < 2) {
          await db.execute(
            'ALTER TABLE $_table ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0',
          );
        }
      },
    );
    return FaceDao._(db);
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE $_table (
        id            TEXT    PRIMARY KEY,
        name          TEXT    NOT NULL,
        author_name   TEXT    NOT NULL DEFAULT '',
        category      TEXT    NOT NULL DEFAULT 'Minimal',
        design_json   TEXT    NOT NULL,
        created_at    INTEGER NOT NULL,
        updated_at    INTEGER NOT NULL,
        is_favorite   INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_faces_updated ON $_table (updated_at DESC)',
    );
  }

  Future<List<StoredFace>> getAll() async {
    final rows = await _db.query(_table, orderBy: 'updated_at DESC');
    return rows.map(_fromRow).nonNulls.toList();
  }

  Future<StoredFace?> getById(String id) async {
    final rows = await _db.query(
      _table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _fromRow(rows.first);
  }

  /// Inserts or replaces. `created_at` is preserved across updates via
  /// COALESCE against the existing row rather than being recomputed.
  Future<void> upsert(ClockFace face, {bool? isFavorite}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await getById(face.id);

    await _db.insert(_table, {
      'id': face.id,
      'name': face.name,
      'author_name': face.author.name,
      'category': face.category,
      'design_json': FaceCodec.encode(face, pretty: false),
      'created_at': existing?.createdAt.millisecondsSinceEpoch ?? now,
      'updated_at': now,
      'is_favorite': (isFavorite ?? existing?.isFavorite ?? false) ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String id) async {
    await _db.delete(_table, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> setFavorite(String id, bool value) async {
    await _db.update(
      _table,
      {'is_favorite': value ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<bool> exists(String id) async {
    final rows = await _db.query(
      _table,
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> close() => _db.close();

  /// A row whose payload fails to parse is skipped rather than thrown from.
  /// One corrupted design must not make the whole library unopenable.
  StoredFace? _fromRow(Map<String, Object?> row) {
    try {
      return StoredFace(
        face: FaceCodec.decode(row['design_json']! as String),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row['created_at']! as int,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          row['updated_at']! as int,
        ),
        isFavorite: (row['is_favorite'] as int? ?? 0) == 1,
      );
    } on Object {
      return null;
    }
  }
}
