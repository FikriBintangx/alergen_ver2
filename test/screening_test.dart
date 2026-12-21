import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alergiq/backoffice_ai.dart';
import 'package:alergiq/data_loader.dart';
import 'package:alergiq/expert_engine.dart';
import 'package:alergiq/history_screen.dart';
import 'package:alergiq/local_db.dart';
import 'package:alergiq/main.dart';
import 'package:alergiq/screening_record.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temporary;
  late AllergenData data;
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    temporary = await Directory.systemTemp.createTemp('alergiq-test-');
    await databaseFactory.setDatabasesPath(temporary.path);
    data = await AllergenData.load();
  });
  tearDownAll(() async {
    await (await LocalDb.instance).close();
    await temporary.delete(recursive: true);
  });
  IdentificationResult evaluate(List<String> symptoms) =>
      ExpertEngine.evaluate(data,
          symptoms: symptoms,
          triggers: ['Skincare'],
          allergyHistory: 'Tidak ada');
  String indicator(String id) =>
      data.indicators.firstWhere((i) => i['id'] == id)['nama_gejala'] as String;

  test('critical symptoms return before local lookup or online calls',
      () async {
    for (final item in [
      'Sesak napas',
      'sesak nafas',
      'pingsan',
      'bibir membengkak'
    ]) {
      final result = await ExpertEngine.identify(
          symptoms: [item], triggers: [], allergyHistory: '');
      expect(result.results, isEmpty);
      expect(result.advice, contains('IGD'));
    }
    expect(ExpertEngine.urgent(['tidak sesak napas']), isNull);
    expect(evaluate([indicator('G35')]).severity, 'berat');
  });

  test('generic symptoms and a trigger cannot substitute required indicators',
      () {
    expect(evaluate(['Gatal', 'Ruam kulit']).results, isEmpty);
    expect(evaluate([indicator('G01')]).results, isEmpty);
    final match = evaluate([indicator('G01'), indicator('G10')]);
    expect(match.results.first.label, data.skinConditions.first['nama_id']);
    expect(
        match.results.map((e) => e.label).toSet().length, match.results.length);
  });

  ScreeningRecord record() =>
      ScreeningRecord(evaluate(['Gatal']), ['Gatal'], []);
  Future<Map<String, dynamic>> saved(int id) async {
    final row = (await LocalDb.listResults()).firstWhere((r) => r['id'] == id);
    return jsonDecode(row['full_json'] as String);
  }

  test('save before, during and after Ask AI updates only the original row',
      () async {
    final first = record(), second = record(), third = record();
    final id = await first.save();
    expect(await saved(id), isNot(contains('ai_summary')));
    await second.attachSummary('B');
    final b = await second.save();
    final future = third.save();
    await third.attachSummary('C');
    final c = await future;
    await first.attachSummary('A');
    expect(await first.save(), id);
    expect((await saved(id))['ai_summary'], 'A');
    expect((await saved(b))['ai_summary'], 'B');
    expect((await saved(c))['ai_summary'], 'C');
    expect((await saved(id))['advice'], first.result.advice);
    expect(await LocalDb.listResults(), hasLength(3));
  });

  test('a late response cannot restore a deleted result', () async {
    final entry = record();
    final id = await entry.save();
    await LocalDb.deleteResult(id);
    await entry.attachSummary('late');
    expect((await LocalDb.listResults()).any((e) => e['id'] == id), isFalse);
  });

  testWidgets('Ask AI times out after 15s, then retry accepts a valid response',
      (tester) async {
    final paths = <String>[];
    final stalled = Completer<http.Response>();
    await http.runWithClient(() async {
      final waiting = BackofficeAi.explainScreening('contoh');
      await tester.pump(const Duration(seconds: 15));
      expect(await waiting, isNull);
      stalled.complete(http.Response('{"ok":true,"answer":"late"}', 200));
      await tester.pump();
      final answer = await BackofficeAi.explainScreening('contoh');
      expect(answer, 'Uji berhasil');
    },
        () => MockClient((request) async {
              paths.add(request.url.path);
              if (paths.length == 1) return stalled.future;
              return http.Response(
                  '{"ok":true,"answer":"<think>x</think>Uji berhasil"}', 200);
            }));
    expect(paths, ['/api/chat', '/api/chat']);
  });

  testWidgets(
      'questionnaire displays local result without sending a screening request',
      (tester) async {
    final requests = <Uri>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(MaterialApp(
          home: QuestionnaireScreen(
        symptoms: [indicator('G02')],
      )));
      await tester.pump();
      await tester.ensureVisible(find.text('Lihat Hasil'));
      await tester.tap(find.text('Lihat Hasil'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Ringkasan Skrining'), findsOneWidget);
      expect(find.text('Menganalisis gejala...'), findsNothing);
      expect(find.text('Skor kecocokan tertinggi'), findsOneWidget);
    },
        () => MockClient((request) async {
              requests.add(request.url);
              return http.Response('unavailable', 503);
            }));
    expect(requests.where((uri) => uri.path == '/api/chat'), isEmpty);
  });

  testWidgets('saved details support both old and new results', (tester) async {
    for (final hasAI in [false, true]) {
      await tester.pumpWidget(MaterialApp(
          home: SavedResultScreen(full: {
        'advice': 'Catatan lokal',
        'results': [],
        if (hasAI) 'ai_summary': 'Balasan contoh',
      })));
      await tester.pump();
      expect(find.textContaining('Catatan lokal'), findsOneWidget);
      expect(
          find.text('Balasan contoh'), hasAI ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('local result renders on a narrow screen without waiting for AI',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 700);
    addTearDown(tester.view.reset);
    for (final r in [
      evaluate(['Gatal']),
      evaluate([indicator('G02')]),
      ExpertEngine.emergency()
    ]) {
      await tester.pumpWidget(MaterialApp(
          home: ResultScreen(
              key: UniqueKey(),
              result: r,
              symptoms: const ['Gatal'],
              disclaimer: 'Skrining')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Ringkasan Skrining'), findsOneWidget);
      expect(find.text('Tanya AI'),
          r.advice.contains('⚠') ? findsNothing : findsOneWidget);
    }
  });
}
