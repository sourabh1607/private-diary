import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Plain sqflite storage. The PIN locks the app UI and settings/secrets live
/// in flutter_secure_storage, but the diary database file itself is NOT
/// SQLCipher-encrypted in v1 (see README "Known limits").
class DiaryDb {
  DiaryDb._(this._db);
  final Database _db;

  static Future<DiaryDb> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final db = await openDatabase(
      p.join(dir.path, 'private_diary.db'),
      version: 1,
      onCreate: (db, _) => db.execute('''
        CREATE TABLE entries(
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          entry_date INTEGER NOT NULL,
          blocks_json TEXT NOT NULL,
          plain_text TEXT NOT NULL,
          mood TEXT NOT NULL DEFAULT '',
          tags_json TEXT NOT NULL DEFAULT '[]',
          favourite INTEGER NOT NULL DEFAULT 0,
          pinned INTEGER NOT NULL DEFAULT 0,
          archived INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted_at INTEGER
        )'''),
    );
    return DiaryDb._(db);
  }

  Map<String, dynamic> _row(Entry e) => {
    'id': e.id,
    'title': e.title,
    'entry_date': e.date.millisecondsSinceEpoch,
    'blocks_json': jsonEncode(e.blocks.map((b) => b.toJson()).toList()),
    'plain_text': e.plainText,
    'mood': e.mood,
    'tags_json': jsonEncode(e.tags),
    'favourite': e.favourite ? 1 : 0,
    'pinned': e.pinned ? 1 : 0,
    'archived': e.archived ? 1 : 0,
    'created_at': e.createdAt.millisecondsSinceEpoch,
    'updated_at': e.updatedAt.millisecondsSinceEpoch,
    'deleted_at': e.deletedAt?.millisecondsSinceEpoch,
  };

  Entry _fromRow(Map<String, dynamic> r) => Entry(
    id: r['id'] as String,
    title: r['title'] as String,
    date: DateTime.fromMillisecondsSinceEpoch(r['entry_date'] as int),
    blocks: (jsonDecode(r['blocks_json'] as String) as List)
        .map((b) => Block.fromJson(Map<String, dynamic>.from(b as Map)))
        .toList(),
    mood: r['mood'] as String? ?? '',
    tags: (jsonDecode(r['tags_json'] as String) as List)
        .map((t) => '$t')
        .toList(),
    favourite: (r['favourite'] as int) == 1,
    pinned: (r['pinned'] as int) == 1,
    archived: (r['archived'] as int) == 1,
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(r['updated_at'] as int),
    deletedAt: r['deleted_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(r['deleted_at'] as int),
  );

  Future<List<Entry>> all({bool includeDeleted = false}) async {
    final rows = await _db.query(
      'entries',
      where: includeDeleted ? null : 'deleted_at IS NULL',
      orderBy: 'pinned DESC, entry_date DESC',
    );
    return rows.map(_fromRow).toList();
  }

  Future<List<Entry>> trash() async {
    final rows = await _db.query(
      'entries',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map(_fromRow).toList();
  }

  Future<void> upsert(Entry e) => _db.insert(
    'entries',
    _row(e),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteForever(String id) =>
      _db.delete('entries', where: 'id = ?', whereArgs: [id]);
}
