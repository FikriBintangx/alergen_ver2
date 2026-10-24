import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import 'dart:convert';

/// SQLite lokal — riwayat hasil identifikasi & scan label.
class LocalDb {
  static Database? _db;

  static Future<Database> get instance async {
    _db ??= await _open();
    return _db!;
  }

  static Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'alergiq.db'),
      version: 1,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE results (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            created_at TEXT NOT NULL,
            symptoms TEXT NOT NULL,
            triggers TEXT NOT NULL,
            top_type TEXT NOT NULL,
            top_prob INTEGER NOT NULL,
            full_json TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE scans (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            created_at TEXT NOT NULL,
            product_guess TEXT,
            detected_allergens TEXT NOT NULL,
            raw_text TEXT
          )
        ''');
      },
    );
  }

  // ── results ──
  static Future<int> saveResult({
    required List<String> symptoms,
    required List<String> triggers,
    required String topType,
    required int topProb,
    required Map<String, dynamic> fullJson,
  }) async {
    final db = await instance;
    return db.insert('results', {
      'created_at': DateTime.now().toIso8601String(),
      'symptoms': jsonEncode(symptoms),
      'triggers': jsonEncode(triggers),
      'top_type': topType,
      'top_prob': topProb,
      'full_json': jsonEncode(fullJson),
    });
  }

  static Future<List<Map<String, dynamic>>> listResults() async {
    final db = await instance;
    return db.query('results', orderBy: 'id DESC', limit: 200);
  }

  static Future<void> deleteResult(int id) async {
    final db = await instance;
    await db.delete('results', where: 'id = ?', whereArgs: [id]);
  }

  // ── scans ──
  static Future<int> saveScan({
    String? productGuess,
    required List<String> detectedAllergens,
    required String rawText,
  }) async {
    final db = await instance;
    return db.insert('scans', {
      'created_at': DateTime.now().toIso8601String(),
      'product_guess': productGuess,
      'detected_allergens': jsonEncode(detectedAllergens),
      'raw_text': rawText,
    });
  }

  static Future<List<Map<String, dynamic>>> listScans() async {
    final db = await instance;
    return db.query('scans', orderBy: 'id DESC', limit: 200);
  }
}
