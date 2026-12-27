import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

class RecipeNote {
  const RecipeNote({
    required this.owner,
    required this.recipeId,
    required this.text,
  });

  final String owner;
  final String recipeId;
  final String text;

  factory RecipeNote.fromMap(Map<String, Object?> row) => RecipeNote(
    owner: row['owner'] as String,
    recipeId: row['recipe_id'] as String,
    text: row['body'] as String,
  );

  Map<String, Object?> toMap() => {
    'owner': owner,
    'recipe_id': recipeId,
    'body': text,
  };
}

/// One local note per recipe, scoped to a Firebase account or the device guest.
class RecipeNoteStore {
  const RecipeNoteStore({required this.uid, required this.recipeId});

  final String? uid;
  final String recipeId;

  static const _table = 'recipe_notes';
  static const _where = 'owner = ? AND recipe_id = ?';

  String get _owner => uid == null ? 'guest' : 'user:$uid';
  List<String> get _whereArgs => [_owner, recipeId];

  Future<Database> _openDatabase() async => openDatabase(
    path.join(await getDatabasesPath(), 'recipe_notes.db'),
    version: 1,
    onCreate: (db, _) => db.execute('''
      CREATE TABLE recipe_notes (
        owner TEXT NOT NULL,
        recipe_id TEXT NOT NULL,
        body TEXT NOT NULL,
        PRIMARY KEY (owner, recipe_id)
      )
    '''),
  );

  Future<RecipeNote?> read() async {
    final db = await _openDatabase();
    final rows = await db.query(
      _table,
      where: _where,
      whereArgs: _whereArgs,
      limit: 1,
    );
    return rows.isEmpty ? null : RecipeNote.fromMap(rows.single);
  }

  Future<RecipeNote> create(String text) async {
    final db = await _openDatabase();
    final note = RecipeNote(owner: _owner, recipeId: recipeId, text: text);
    await db.insert(_table, note.toMap());
    return note;
  }

  Future<RecipeNote> update(String text) async {
    final db = await _openDatabase();
    final note = RecipeNote(owner: _owner, recipeId: recipeId, text: text);
    final count = await db.update(
      _table,
      note.toMap(),
      where: _where,
      whereArgs: _whereArgs,
    );
    if (count == 0) throw StateError('The recipe note no longer exists.');
    return note;
  }

  Future<void> delete() async {
    final db = await _openDatabase();
    await db.delete(_table, where: _where, whereArgs: _whereArgs);
  }
}
