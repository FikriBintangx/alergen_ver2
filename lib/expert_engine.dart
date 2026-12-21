import 'backoffice_ai.dart';
import 'data_loader.dart';
import 'skin_vision_service.dart';

/// Deterministic Forward Chaining + Certainty Factor Expert System Engine
/// dengan dukungan Sensor Fusion (Visual Foto + Gejala/Kuesioner).
class ExpertEngine {
  // Check current symptoms before any network, photo or SQLite work.
  static IdentificationResult? urgent(Iterable<String> symptoms) {
    final signs = RegExp(
      r'\b(sesak na[pf]as|(sulit|susah|kesulitan) berna[pf]as|na[pf]as mengi|tercekat|'
      r'(lidah|tenggorokan|bibir|mulut) (membengkak|bengkak)|'
      r'(bengkak|pembengkakan) (pada |di )?(lidah|tenggorokan|bibir|mulut)|'
      r'pingsan|syok|melepuh luas|sariawan parah|demam tinggi)\b',
    );
    for (final symptom in symptoms) {
      final text = symptom.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      for (final hit in signs.allMatches(text)) {
        if (RegExp(
                r'\b(tidak|tanpa|bukan|ga|gak|nggak|tak) (ada |merasa |mengalami )?$')
            .hasMatch(text.substring(0, hit.start))) {
          continue;
        }
        return emergency();
      }
    }
    return null;
  }

  static IdentificationResult emergency() => IdentificationResult(
        results: const [],
        severity: 'berat',
        engine: 'offline_expert',
        advice:
            '⚠️ Ada tanda bahaya. Segera hubungi layanan darurat atau ke IGD terdekat. Jangan menunggu jawaban AI.',
      );

  static Future<IdentificationResult> identify({
    required List<String> symptoms,
    required String allergyHistory,
    required List<String> triggers,
    String? photoNote,
    List<VisionPrediction>? visionPredictions,
  }) async {
    final alert = urgent([...symptoms, if (photoNote != null) photoNote]);
    if (alert != null) return alert;
    final data = await AllergenData.load().timeout(const Duration(seconds: 4));
    return evaluate(data,
        symptoms: symptoms,
        triggers: triggers,
        allergyHistory: allergyHistory,
        visionPredictions: visionPredictions);
  }

  static IdentificationResult evaluate(
    AllergenData data, {
    required List<String> symptoms,
    required List<String> triggers,
    required String allergyHistory,
    List<VisionPrediction>? visionPredictions,
  }) {
    // A generic word such as 'gatal' cannot confirm several specific signs.
    final selected = symptoms.map((s) => s.trim().toLowerCase()).toSet();
    final matched = <String>{};
    for (final indicator in data.indicators) {
      final label =
          (indicator['nama_gejala'] ?? '').toString().trim().toLowerCase();
      if (label.isEmpty || !selected.contains(label)) continue;
      if (['ya', 'true', '1']
          .contains(indicator['is_red_flag'].toString().toLowerCase())) {
        return emergency();
      }
      matched.add(indicator['id'].toString());
    }

    // 2. Skor setiap penyakit kulit / alergi dari sheet 1_Penyakit_Kulit_Alergi + 5_Rules
    final condMap = {
      for (final c in data.skinConditions) (c['id'] as String): c,
    };
    final scored = <AllergyProb>[];
    String topMitigation = '';
    String topDoctorWhen = '';
    String topSeverity = 'ringan';

    for (final rule in data.rules) {
      final targetId = rule['target_penyakit_id'] as String? ?? '';
      final cond = condMap[targetId];
      if (cond == null) continue;

      final wajibIds = _splitIds(rule['indikator_wajib'] as String?);
      final pendukungIds = _splitIds(rule['indikator_pendukung'] as String?);
      final cfPakar = (rule['cf_pakar'] is num)
          ? (rule['cf_pakar'] as num).toDouble()
          : double.tryParse('${rule['cf_pakar']}') ?? 0.8;

      if (wajibIds.isEmpty || !wajibIds.every(matched.contains)) continue;
      double score = 0.42 * wajibIds.length +
          0.18 * pendukungIds.where(matched.contains).length;

      // Bonus kecocokan langsung dengan kategori/nama penyakit & trigger user
      final condName = (cond['nama_id'] as String? ?? '').toLowerCase();
      final condCat = (cond['kategori'] as String? ?? '').toLowerCase();
      final condDesc = (cond['deskripsi'] as String? ?? '').toLowerCase();

      for (final t in triggers) {
        final tl = t.toLowerCase();
        if (tl.isEmpty || tl == 'tidak disebutkan' || tl == 'lainnya') continue;
        if (tl.contains('cuaca') &&
            (condName.contains('dingin') ||
                condName.contains('matahari') ||
                condName.contains('biang keringat') ||
                condName.contains('biduran'))) {
          score += 0.35;
        } else if (tl.contains('makanan') &&
            (condCat.contains('makanan') || condName.contains('biduran'))) {
          score += 0.35;
        } else if (tl.contains('debu') &&
            (condName.contains('debu') || condName.contains('atopik'))) {
          score += 0.35;
        } else if (tl.contains('obat') &&
            (condCat.contains('obat') || condName.contains('stevens'))) {
          score += 0.35;
        } else if (tl.contains('skincare') &&
            (condCat.contains('skincare') || condName.contains('kontak'))) {
          score += 0.35;
        } else if (condDesc.contains(tl) || condName.contains(tl)) {
          score += 0.25;
        }
      }

      if (allergyHistory.toLowerCase().startsWith('ya') &&
          (condCat.contains('alergi') || condName.contains('atopik'))) {
        score += 0.12;
      }

      // Sensor Fusion: gabungkan skor visual foto (bobot hingga 45%) + skor gejala (55%)
      // Terapkan confidence filtering >= 0.35 agar prediksi visual lemah tidak membiaskan diagnosis
      double visualBonus = 0.0;
      String visualNote = '';
      if (visionPredictions != null && visionPredictions.isNotEmpty) {
        for (final vp in visionPredictions) {
          if (vp.diseaseId == targetId && vp.confidence >= 0.35) {
            visualBonus = vp.confidence;
            visualNote = vp.visualNotes;
            break;
          }
        }
      }

      if (cfPakar.isFinite && cfPakar > 0 && cfPakar <= 1) {
        final symptomProb = (score * cfPakar).clamp(0.0, 1.0);
        final fused = visualBonus > 0
            ? (0.45 * visualBonus) +
                (0.55 * (symptomProb > 0 ? symptomProb : visualBonus))
            : symptomProb;
        final prob = (fused * 100).clamp(0, 100).round();
        final reasonText = visualNote.isNotEmpty
            ? '${rule['penjelasan_hasil'] ?? ''} • Visual: $visualNote'
            : '${rule['penjelasan_hasil'] ?? ''} (${cond['kategori'] ?? ''})';
        scored.add(AllergyProb(
          type: cond['nama_id'] as String? ?? targetId,
          probability: prob,
          reason: reasonText,
        ));
      }
    }

    scored.sort((a, b) => b.probability.compareTo(a.probability));

    final seen = <String>{};
    final topList =
        scored.where((item) => seen.add(item.type)).take(4).toList();
    if (topList.isEmpty) {
      return IdentificationResult(
        results: const [],
        severity: 'belum dinilai',
        engine: 'offline_expert',
        advice: 'Gejala belum cukup spesifik untuk dicocokkan dengan aturan. '
            'Tambahkan rincian gejala atau konsultasikan dengan tenaga kesehatan.',
      );
    }

    // Ambil mitigasi dari kandidat teratas
    final bestCond = data.skinConditions.firstWhere(
      (c) => c['nama_id'] == topList.first.type,
      orElse: () => <String, dynamic>{},
    );
    topMitigation = bestCond['mitigasi'] as String? ??
        'Hindari pemicu yang dicurigai, jaga kelembapan kulit, dan konsultasi ke dokter kulit.';
    topDoctorWhen = bestCond['kapan_ke_dokter'] as String? ?? '';
    final rawSev =
        (bestCond['tingkat_keparahan'] as String? ?? '').toLowerCase();
    if (rawSev.contains('kritis') || rawSev.contains('berat')) {
      topSeverity = 'berat';
    } else if (rawSev.contains('sedang')) {
      topSeverity = 'sedang';
    } else {
      topSeverity = 'ringan';
    }

    final adviceParts = <String>[
      'Saran penanganan awal: $topMitigation',
      if (topDoctorWhen.isNotEmpty) 'Segera ke dokter jika: $topDoctorWhen',
    ];

    return IdentificationResult(
      results: topList,
      advice: adviceParts.join('\n\n'),
      severity: topSeverity,
      engine: 'offline_expert',
    );
  }

  static List<String> _splitIds(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }
}
