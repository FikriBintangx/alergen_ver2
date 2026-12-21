import 'package:alergiq/backoffice_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BackofficeAi', () {
    test('stripReasoning removes think blocks and code fences', () {
      const raw = '<think>mikir dulu</think>```json\n{"a":1}\n```';
      expect(BackofficeAi.stripReasoning(raw), '{"a":1}');
    });

    test('stripReasoning handles orphan closing think tag', () {
      expect(BackofficeAi.stripReasoning('reasoning</think>jawaban'),
          'jawaban');
    });

    test('extractJsonObject finds the first valid object', () {
      final obj = BackofficeAi.extractJsonObject(
          'Berikut hasil:\n```json\n{"summary":"ok","predictions":[]}\n```');
      expect(obj, isNotNull);
      expect(obj!['summary'], 'ok');
    });

    test('baseUrl defaults to the AlergiQ backoffice', () {
      expect(BackofficeAi.baseUrl, startsWith('https://'));
    });
  });

  group('IdentificationResult', () {
    test('fromJson sorts by probability and defaults engine to ai', () {
      final r = IdentificationResult.fromJson({
        'results': [
          {'type': 'makanan', 'probability': 30, 'reason': 'x'},
          {'type': 'kontak', 'probability': 90, 'reason': 'y'},
        ],
        'advice': 'Hindari pemicu.',
        'severity': 'sedang',
      });
      expect(r.results.first.type, 'kontak');
      expect(r.results.first.label, 'Alergi Kontak');
      expect(r.engine, 'ai');
      expect(r.severity, 'sedang');
    });

    test('AllergyProb.fromJson clamps probability', () {
      expect(AllergyProb.fromJson({'type': 'debu', 'probability': 250})
          .probability, 100);
    });
  });
}
