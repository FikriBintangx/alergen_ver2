import 'backoffice_ai.dart';
import 'local_db.dart';

/// One screening, even if Save and the optional AI response overlap.
class ScreeningRecord {
  ScreeningRecord(this.result, this.symptoms, this.triggers);

  final IdentificationResult result;
  final List<String> symptoms;
  final List<String> triggers;
  String? summary;
  Future<int>? _insert;

  bool _retrySummary = false;
  Future<int> save() async {
    final id = await (_insert ??= _create());
    if (_retrySummary) {
      await LocalDb.updateResultSummary(id, summary!);
      _retrySummary = false;
    }
    return id;
  }

  Future<int> _create() async {
    final top = result.results.firstOrNull;
    try {
      return await LocalDb.saveResult(
        symptoms: symptoms,
        triggers: triggers,
        topType: top?.label ??
            (result.advice.startsWith('⚠')
                ? 'Tanda bahaya'
                : 'Perlu rincian gejala'),
        topProb: top?.probability ?? 0,
        fullJson: {
          'engine': result.engine,
          'results': result.results
              .map((r) => {
                    'type': r.label,
                    'probability': r.probability,
                    'reason': r.reason,
                  })
              .toList(),
          'advice': result.advice,
          'severity': result.severity,
          if (summary != null) 'ai_summary': summary,
        },
      );
    } catch (_) {
      _insert = null;
      rethrow;
    }
  }

  Future<void> attachSummary(String text) async {
    if (text.trim().isEmpty) return;
    summary = text.trim();
    final pending = _insert;
    if (pending != null) {
      final id = await pending;
      try {
        await LocalDb.updateResultSummary(id, summary!);
      } catch (_) {
        _retrySummary = true;
        rethrow;
      }
    }
  }
}
