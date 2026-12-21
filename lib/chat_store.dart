import 'dart:convert';

import 'package:sqflite/sqflite.dart';

class ChatSource {
  final String title;
  final String? url;
  final String? subtitle;
  const ChatSource({required this.title, this.url, this.subtitle});

  Map<String, Object?> toJson() =>
      {'title': title, 'url': url, 'subtitle': subtitle};
}

class ChatMessage {
  final bool user;
  final String text;
  final DateTime time;
  final List<ChatSource> sources;
  final String? engine;
  final bool animate;

  ChatMessage({
    required this.user,
    required this.text,
    DateTime? time,
    this.sources = const [],
    this.engine,
    this.animate = false,
  }) : time = time ?? DateTime.now();

  factory ChatMessage.fromRow(Map<String, Object?> row) {
    final sources = jsonDecode(row['sources'] as String? ?? '[]') as List;
    return ChatMessage(
      user: row['role'] == 'user',
      text: row['text'] as String,
      time: DateTime.parse(row['created_at'] as String).toLocal(),
      engine: row['engine'] as String?,
      sources: [
        for (final s in sources)
          ChatSource(title: s['title'], subtitle: s['subtitle'], url: s['url']),
      ],
    );
  }
}

class ChatThread {
  final int id;
  final String title;
  final String preview;
  final DateTime updated;
  final bool pinned;
  final int count;

  const ChatThread({
    required this.id,
    required this.title,
    required this.preview,
    required this.updated,
    required this.pinned,
    required this.count,
  });
}

/// Semua operasi satu percakapan memakai ID yang sama, termasuk balasan tertunda.
class ChatStore {
  const ChatStore(this._open);
  final Future<Database> Function() _open;

  static Future<void> migrate(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE chat_threads (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT NOT NULL,
        pinned INTEGER NOT NULL DEFAULT 0
      )
    ''');
    // Versi 3 menyimpan satu aliran pesan tanpa batas percakapan.
    await db.execute(
        'ALTER TABLE chat_messages ADD COLUMN thread_id INTEGER NOT NULL DEFAULT 1');
    await db.execute('ALTER TABLE chat_messages ADD COLUMN engine TEXT');
    await db.execute('ALTER TABLE chat_messages ADD COLUMN sources TEXT');
    await db
        .execute('CREATE INDEX chat_by_thread ON chat_messages(thread_id, id)');
    await db.execute('''
      INSERT INTO chat_threads(id, title)
      SELECT 1, 'Percakapan sebelumnya'
      WHERE EXISTS (SELECT 1 FROM chat_messages)
    ''');
  }

  Future<int?> latest() async {
    final db = await _open();
    final rows = await db.query('chat_messages',
        columns: ['thread_id'], orderBy: 'id DESC', limit: 1);
    return rows.isEmpty ? null : rows.first['thread_id'] as int;
  }

  Future<List<ChatThread>> search(String query) async {
    final db = await _open();
    final q = query.trim().toLowerCase();
    final rows = await db.rawQuery('''
      SELECT t.id, t.title, t.pinned, last.created_at, last.text, s.total
      FROM chat_threads t
      JOIN (SELECT thread_id, MAX(id) AS latest, COUNT(*) AS total
            FROM chat_messages GROUP BY thread_id) s ON s.thread_id=t.id
      JOIN chat_messages last ON last.id=s.latest
      WHERE ?='' OR instr(lower(t.title), ?) > 0
         OR EXISTS (SELECT 1 FROM chat_messages m
                    WHERE m.thread_id=t.id AND instr(lower(m.text), ?) > 0)
      ORDER BY t.pinned DESC, last.id DESC
    ''', [q, q, q]);
    return rows
        .map((row) => ChatThread(
              id: row['id'] as int,
              title: row['title'] as String,
              preview: (row['text'] as String)
                  .replaceAll(RegExp(r'[*#`]+'), '')
                  .replaceAll(RegExp(r'\s+'), ' ')
                  .trim(),
              updated: DateTime.parse(row['created_at'] as String).toLocal(),
              pinned: row['pinned'] == 1,
              count: row['total'] as int,
            ))
        .toList();
  }

  Future<List<ChatMessage>> messages(int id) async {
    final db = await _open();
    final rows = await db.query('chat_messages',
        where: 'thread_id = ?', whereArgs: [id], orderBy: 'id');
    return rows.map(ChatMessage.fromRow).toList();
  }

  /// Jangan buat percakapan kosong atau menghidupkan lagi chat yang dihapus.
  Future<int?> append(int? id, ChatMessage message) async {
    final db = await _open();
    return db.transaction((txn) async {
      final int thread;
      if (id == null) {
        final title = message.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        thread = await txn.insert('chat_threads',
            {'title': String.fromCharCodes(title.runes.take(80))});
      } else {
        final exists = await txn.query('chat_threads',
            columns: ['id'], where: 'id = ?', whereArgs: [id]);
        if (exists.isEmpty) return null;
        thread = id;
      }
      await txn.insert('chat_messages', {
        'thread_id': thread,
        'role': message.user ? 'user' : 'assistant',
        'text': message.text,
        'created_at': message.time.toIso8601String(),
        'engine': message.engine,
        'sources': message.sources.isEmpty ? null : jsonEncode(message.sources),
      });
      return thread;
    });
  }

  Future<void> edit(int id, {String? title, bool? pinned}) async {
    final db = await _open();
    await db.update(
        'chat_threads',
        {
          if (title != null) 'title': title,
          if (pinned != null) 'pinned': pinned ? 1 : 0,
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<void> delete(int id) async {
    final db = await _open();
    await db.transaction((txn) async {
      await txn
          .delete('chat_messages', where: 'thread_id = ?', whereArgs: [id]);
      await txn.delete('chat_threads', where: 'id = ?', whereArgs: [id]);
    });
  }
}
