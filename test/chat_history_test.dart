import 'dart:async';

import 'package:alergiq/chat_controller.dart';
import 'package:alergiq/chat_history.dart';
import 'package:alergiq/chat_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late ChatStore store;
  late ChatController chats;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await db.execute('''CREATE TABLE chat_messages (
      id INTEGER PRIMARY KEY AUTOINCREMENT, role TEXT NOT NULL,
      text TEXT NOT NULL, created_at TEXT NOT NULL)''');
    store = ChatStore(() async => db);
    chats = ChatController(store);
  });
  tearDown(() async {
    chats.dispose();
    await db.close();
  });

  test('only the latest six messages in the active thread are sent', () async {
    await ChatStore.migrate(db);
    for (var i = 0; i < 4; i++) {
      await chats.send(
          'Q$i', () async => ChatMessage(user: false, text: 'A$i'));
    }
    final previous = chats.id;
    final snapshot = chats.recentHistory;
    expect(snapshot.map((m) => m['content']),
        ['Q1', 'A1', 'Q2', 'A2', 'Q3', 'A3']);
    expect(snapshot.first['role'], 'user');
    expect(snapshot.last['role'], 'assistant');
    await chats.open(null);
    expect(chats.recentHistory, isEmpty);
    await chats.send(
        'B', () async => ChatMessage(user: false, text: '🐱' * 310));
    expect(chats.recentHistory.length, 2);
    expect(chats.recentHistory.last['content']!.runes.length, 300);
    await chats.open(previous);
    expect(chats.recentHistory, snapshot);
  });

  test('v3 retains the entire conversation including messages older than 100',
      () async {
    final batch = db.batch();
    for (var i = 0; i < 124; i++) {
      batch.insert('chat_messages', {
        'role': i.isEven ? 'user' : 'assistant',
        'text': 'Pesan $i',
        'created_at': DateTime(2025, 1, 1, 0, i).toIso8601String(),
      });
    }
    await batch.commit(noResult: true);
    await ChatStore.migrate(db);
    await chats.restore();
    expect(chats.messages.length, 124);
    expect(chats.messages.first.text, 'Pesan 0');
    expect(chats.messages.last.text, 'Pesan 123');
    expect(chats.messages.last.engine, isNull);
    expect((await store.search('')).single.count, 124);
    await chats.send(
        'Lanjut', () async => ChatMessage(user: false, text: 'Baik'));
    expect((await store.search('')).single.count, 126);
  });

  test(
      'empty drafts, search, rename, pin, reopen, reply and delete independently',
      () async {
    await ChatStore.migrate(db);
    await chats.restore();
    await chats.open(null);
    expect(await store.search(''), isEmpty);
    await chats.send(
        '  Pertanyaan   pertama ',
        () async => ChatMessage(
                user: false,
                text: 'Label 50% aman?',
                engine: 'ai',
                sources: const [
                  ChatSource(title: 'Sumber A', url: 'https://example.org/a')
                ]));
    final first = chats.id!;
    expect((await store.search('')).single.title, 'Pertanyaan pertama');
    await chats.open(null);
    await chats.send(
        'Kedua', () async => ChatMessage(user: false, text: 'Dua'));
    final second = chats.id!;
    expect((await store.search('')).first.id, second);
    await chats.edit(first, title: 'Baru', pinned: true);
    expect((await store.search('')).first.id, first);
    expect((await store.search('baru')).single.id, first);
    expect((await store.search('LABEL 50%')).single.id, first);
    expect((await store.search('%')).single.id, first);
    await chats.open(first);
    expect(chats.messages.last.sources.single.url, 'https://example.org/a');
    expect(chats.messages.last.engine, 'ai');
    await chats.send(
        'Lanjut', () async => ChatMessage(user: false, text: 'Tiga'));
    expect((await store.messages(first)).length, 4);
    expect((await store.messages(second)).length, 2);
    await chats.delete(first);
    expect(chats.id, isNull);
    expect(chats.messages, isEmpty);
    expect(await store.messages(first), isEmpty);
    expect((await store.search('')).single.id, second);
  });

  for (final remove in [false, true]) {
    test('late answer stays in the original chat, deleted=$remove', () async {
      await ChatStore.migrate(db);
      final started = Completer<void>();
      final response = Completer<ChatMessage>();
      final pending = chats.send('A', () {
        started.complete();
        return response.future;
      });
      await started.future;
      final first = chats.id!;
      await chats.open(null);
      if (remove) await chats.delete(first);
      await chats.send(
          'B', () async => ChatMessage(user: false, text: 'Jawaban B'));
      response.complete(ChatMessage(user: false, text: 'Jawaban A'));
      await pending;
      expect(chats.messages.map((m) => m.text), ['B', 'Jawaban B']);
      expect((await store.messages(first)).length, remove ? 0 : 2);
      expect((await store.search('')).length, remove ? 1 : 2);
    });
  }

  test('date groups use calendar days across year boundaries', () {
    final now = DateTime(2026, 1, 1);
    expect(chatDate(now, now), 'Hari ini');
    expect(chatDate(DateTime(2025, 12, 31, 20), now), 'Kemarin');
    expect(chatDate(DateTime(2025, 12, 30), now), '30 Des 2025');
  });

  testWidgets(
      'compact list opens a chat and refreshes after pin, rename and delete',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    await ChatStore.migrate(db);
    await chats.send(
        'Pesan pertama', () async => ChatMessage(user: false, text: 'Balasan'));
    final id = chats.id!;
    int? selected;
    await tester.pumpWidget(LiquidGlassWidgets.wrap(
      theme: const GlassThemeData.ios27(),
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: ChatHistoryList(
                chats: chats, query: '', onOpen: (value) => selected = value),
          )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pesan pertama'));
    expect(selected, id);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sematkan'));
    await tester.pumpAndSettle();
    expect(find.text('Disematkan'), findsOneWidget);
    await chats.edit(id, title: 'Judul baru');
    await tester.pumpAndSettle();
    expect(find.text('Judul baru'), findsOneWidget);
    await chats.delete(id);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Belum ada percakapan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
