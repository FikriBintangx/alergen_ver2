import 'dart:convert';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'chat_store.dart';

/// SQLite lokal — auth user/session, riwayat hasil identifikasi & scan label.
class LocalDb {
  static Database? _db;

  static Future<Database> get instance async {
    _db ??= await _open();
    return _db!;
  }

  static Future<void> _createAuthTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        identifier TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        password_hash TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS session (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        user_id INTEGER NOT NULL,
        identifier TEXT NOT NULL,
        name TEXT NOT NULL,
        logged_in_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS kv_cache (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS chat_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        role TEXT NOT NULL,
        text TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  static Future<Database> _open() async {
    final dir = await getDatabasesPath();
    return openDatabase(
      p.join(dir, 'alergiq.db'),
      version: 4,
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
        await _createAuthTables(db);
        await _createV3Tables(db);
        await ChatStore.migrate(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createAuthTables(db);
        }
        if (oldVersion < 3) {
          await _createV3Tables(db);
        }
        if (oldVersion < 4) await ChatStore.migrate(db);
      },
    );
  }

  /// Hash deterministik lokal (tanpa dependency eksternal tambahan).
  static String _hashPassword(String identifier, String password) {
    final raw = utf8.encode('alergiq::${identifier.trim().toLowerCase()}::$password');
    var h1 = 0x811c9dc5;
    var h2 = 0x9e3779b9;
    for (final b in raw) {
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (b + ((h1 >> 3) & 0xff));
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}${h2.toRadixString(16).padLeft(8, '0')}';
  }

  // ── auth (SQLite lokal) ──
  static Future<({bool ok, String message, Map<String, dynamic>? user})>
      registerUser({
    required String identifier,
    required String password,
    String? name,
  }) async {
    final cleanId = identifier.trim().toLowerCase();
    final cleanPass = password.trim();
    if (cleanId.isEmpty || cleanPass.length < 4) {
      return (
        ok: false,
        message: 'Email/No. HP wajib diisi & password minimal 4 karakter.',
        user: null,
      );
    }
    final db = await instance;
    final existing = await db.query(
      'users',
      where: 'identifier = ?',
      whereArgs: [cleanId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      return (
        ok: false,
        message: 'Akun sudah terdaftar. Silakan masuk.',
        user: null,
      );
    }
    final displayName = (name != null && name.trim().isNotEmpty)
        ? name.trim()
        : cleanId.split('@').first;
    final now = DateTime.now().toIso8601String();
    final userId = await db.insert('users', {
      'identifier': cleanId,
      'name': displayName,
      'password_hash': _hashPassword(cleanId, cleanPass),
      'created_at': now,
    });
    final user = {'id': userId, 'identifier': cleanId, 'name': displayName};
    await _saveSession(db, user);
    return (ok: true, message: 'Akun berhasil dibuat!', user: user);
  }

  static Future<({bool ok, String message, Map<String, dynamic>? user})>
      loginUser({
    required String identifier,
    required String password,
  }) async {
    final cleanId = identifier.trim().toLowerCase();
    final cleanPass = password.trim();
    if (cleanId.isEmpty || cleanPass.isEmpty) {
      return (
        ok: false,
        message: 'Email/No. HP dan password wajib diisi.',
        user: null,
      );
    }
    final db = await instance;
    final rows = await db.query(
      'users',
      where: 'identifier = ?',
      whereArgs: [cleanId],
      limit: 1,
    );
    if (rows.isEmpty) {
      return (
        ok: false,
        message: 'Akun belum terdaftar. Klik Daftar untuk buat akun lokal.',
        user: null,
      );
    }
    final row = rows.first;
    if (row['password_hash'] != _hashPassword(cleanId, cleanPass)) {
      return (
        ok: false,
        message: 'Password salah.',
        user: null,
      );
    }
    final user = {
      'id': row['id'],
      'identifier': row['identifier'],
      'name': row['name'],
    };
    await _saveSession(db, user);
    return (ok: true, message: 'Berhasil masuk!', user: user);
  }

  static Future<void> _saveSession(
      Database db, Map<String, dynamic> user) async {
    await db.insert(
      'session',
      {
        'id': 1,
        'user_id': user['id'],
        'identifier': user['identifier'],
        'name': user['name'],
        'logged_in_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<Map<String, dynamic>?> currentUser() async {
    final db = await instance;
    final rows = await db.query('session', where: 'id = 1', limit: 1);
    return rows.isNotEmpty ? rows.first : null;
  }

  static Future<void> logout() async {
    final db = await instance;
    await db.delete('session', where: 'id = 1');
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

  static final summaryChanged = ValueNotifier<({int id, String text})?>(null);

  static Future<void> updateResultSummary(int id, String text) async {
    final db = await instance;
    final changed = await db.transaction((txn) async {
      final rows = await txn.query('results', columns: ['full_json'],
          where: 'id = ?', whereArgs: [id]);
      if (rows.isEmpty) return false; // Deleted while AI was working.
      final full = jsonDecode(rows.single['full_json'] as String) as Map<String, dynamic>;
      full['ai_summary'] = text;
      await txn.update('results', {'full_json': jsonEncode(full)},
          where: 'id = ?', whereArgs: [id]);
      return true;
    });
    if (changed) summaryChanged.value = (id: id, text: text);
  }

  static Future<List<Map<String, dynamic>>> listResults() async {
    final db = await instance;
    return db.query('results', orderBy: 'id DESC', limit: 200);
  }

  static Future<void> deleteResult(int id) async {
    if (summaryChanged.value?.id == id) summaryChanged.value = null;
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

  // ── kv_cache (meta / offline cache) ──
  static Future<String?> getMeta(String key) async {
    final db = await instance;
    final rows = await db.query(
      'kv_cache',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  static Future<void> setMeta(String key, String value) async {
    final db = await instance;
    await db.insert(
      'kv_cache',
      {
        'key': key,
        'value': value,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static final chats = ChatStore(() => instance);
}
