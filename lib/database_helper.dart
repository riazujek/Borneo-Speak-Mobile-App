import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('iban_dictionary_MASTER.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    final exist = await databaseExists(path);

    if (!exist) {
      // Copy from assets to device storage on first launch
      try {
        await Directory(dirname(path)).create(recursive: true);
        ByteData data = await rootBundle.load('assets/iban_dictionary.db');
        List<int> bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        await File(path).writeAsBytes(bytes, flush: true);
      } catch (e) {
        throw Exception("Error copying database: $e");
      }
    }

    return await openDatabase(path);
  }

  // Search: exact match first, then words that start with the query,
  // then anything that contains it. Shorter words come before longer ones.
  Future<List<Map<String, dynamic>>> searchWord(String query) async {
    final db = await instance.database;
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];

    return await db.rawQuery(
      '''
      SELECT * FROM dictionary
      WHERE LOWER(iban_word) LIKE ?
      ORDER BY
        CASE
          WHEN LOWER(iban_word) = ? THEN 0
          WHEN LOWER(iban_word) LIKE ? THEN 1
          ELSE 2
        END,
        LENGTH(iban_word)
      LIMIT 20
      ''',
      ['%$q%', q, '$q%'],
    );
  }

  Future<String?> exactDefinition(String word) async {
    final db = await instance.database;
    final rows = await db.query(
      'dictionary',
      where: 'LOWER(iban_word) = ?',
      whereArgs: [word.toLowerCase()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['english_definition'] as String?;
  }
}
