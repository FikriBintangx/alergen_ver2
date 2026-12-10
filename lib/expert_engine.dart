import 'backoffice_ai.dart';
import 'data_loader.dart';
import 'skin_vision_service.dart';

/// Deterministic Forward Chaining + Certainty Factor Expert System Engine
/// dengan dukungan Sensor Fusion (Visual Foto + Gejala/Kuesioner).
class ExpertEngine {
  static Future<IdentificationResult> identify({
    required List<String> symptoms,
    required int age,
    required String gender,
    required String allergyHistory,
    required List<String> triggers,
    String? photoNote,
    List<VisionPrediction>? visionPredictions,
  }) async {
    final data = await AllergenData.load();

    final combinedText = [
      ...symptoms,
      ...triggers,
      allergyHistory,
      photoNote ?? '',
    ].join(' ').toLowerCase();

    // 1. Cek Red Flags Darurat (frasa kritis ketat agar tidak false-positive)
    final hitRedFlags = <String>[];
    const criticalPhrases = [
      'sesak napas',
      'napas mengi',
      'tercekat',
      'lidah membengkak',
      'bengkak tenggorokan',
      'pingsan',
      'syok',
      'demam tinggi',
      'melepuh luas',
      'sariawan parah',
    ];
    final hasCritical = criticalPhrases.any((p) => combinedText.contains(p));
    if (hasCritical) {
      for (final rf in data.redFlags) {
        final teks = (rf['gejala_kritis'] as String? ?? '').toLowerCase();
        final kws = _extractKeywords(teks);
        final matchHits = kws.where((k) => combinedText.contains(k)).length;
        if (matchHits >= 2) {
          hitRedFlags.add(
              '⚠️ ${rf['gejala_kritis']} — ${rf['tindakan_segera']}');
        }
      }
    }

    // 2. Skor setiap penyakit kulit / alergi dari sheet 1_Penyakit_Kulit_Alergi + 5_Rules
    final condMap = {
      for (final c in data.skinConditions) (c['id'] as String): c,
    };
    final indMap = {
      for (final g in data.indicators) (g['id'] as String): g,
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

      double score = 0.0;
      int matchedCount = 0;

      // Cocokkan indikator wajib & pendukung terhadap gejala/trigger/catatan user
      for (final gid in wajibIds) {
        final g = indMap[gid];
        if (g == null) continue;
        final gName = (g['nama_gejala'] as String? ?? '').toLowerCase();
        if (_fuzzyContainsAny(combinedText, _extractKeywords(gName))) {
          score += 0.42;
          matchedCount++;
        }
      }
      for (final gid in pendukungIds) {
        final g = indMap[gid];
        if (g == null) continue;
        final gName = (g['nama_gejala'] as String? ?? '').toLowerCase();
        if (_fuzzyContainsAny(combinedText, _extractKeywords(gName))) {
          score += 0.18;
          matchedCount++;
        }
      }

      // Bonus kecocokan langsung dengan kategori/nama penyakit & trigger user
      final condName = (cond['nama_id'] as String? ?? '').toLowerCase();
      final condCat = (cond['kategori'] as String? ?? '').toLowerCase();
      final condDesc = (cond['deskripsi'] as String? ?? '').toLowerCase();

      for (final t in triggers) {
        final tl = t.toLowerCase();
        if (tl.isEmpty || tl == 'tidak disebutkan') continue;
        if (tl.contains('cuaca') &&
            (condName.contains('dingin') ||
                condName.contains('matahari') ||
                condName.contains('biang keringat') ||
                condName.contains('biduran'))) {
          score += 0.35;
          matchedCount++;
        } else if (tl.contains('makanan') &&
            (condCat.contains('makanan') || condName.contains('biduran'))) {
          score += 0.35;
          matchedCount++;
        } else if (tl.contains('debu') &&
            (condName.contains('debu') || condName.contains('atopik'))) {
          score += 0.35;
          matchedCount++;
        } else if (tl.contains('obat') &&
            (condCat.contains('obat') || condName.contains('stevens'))) {
          score += 0.35;
          matchedCount++;
        } else if (tl.contains('skincare') &&
            (condCat.contains('skincare') || condName.contains('kontak'))) {
          score += 0.35;
          matchedCount++;
        } else if (condDesc.contains(tl) || condName.contains(tl)) {
          score += 0.25;
          matchedCount++;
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
            matchedCount++;
            break;
          }
        }
      }

      if (matchedCount > 0) {
        final symptomProb = (score * cfPakar).clamp(0.0, 1.0);
        final fused = visualBonus > 0
            ? (0.45 * visualBonus) + (0.55 * (symptomProb > 0 ? symptomProb : visualBonus))
            : symptomProb;
        final prob = (fused * 100).clamp(18, 96).round();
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

    // Fallback kalau input user sangat umum
    final topList = scored.take(4).toList();
    if (topList.isEmpty) {
      topList.addAll([
        AllergyProb(
          type: 'Dermatitis Kontak Alergi (DCA)',
          probability: 55,
          reason:
              'Gejala umum kulit tanpa pemicu spesifik; evaluasi paparan produk/benda 1-3 hari terakhir.',
        ),
        AllergyProb(
          type: 'Urtikaria Akut (Biduran)',
          probability: 40,
          reason:
              'Pertimbangkan pemicu cuaca, makanan, atau stres fisik.',
        ),
      ]);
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
    if (hitRedFlags.isNotEmpty || rawSev.contains('kritis') || rawSev.contains('berat')) {
      topSeverity = 'berat';
    } else if (rawSev.contains('sedang')) {
      topSeverity = 'sedang';
    } else {
      topSeverity = 'ringan';
    }

    final adviceParts = <String>[
      if (hitRedFlags.isNotEmpty) hitRedFlags.join('\n'),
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

  static List<String> _extractKeywords(String text) {
    const stop = {
      'yang', 'dan', 'atau', 'pada', 'dari', 'untuk', 'dengan', 'setelah',
      'area', 'kulit', 'muncul', 'terasa', 'lebih', 'saat', 'tidak', 'bisa',
      'hanya', 'sangat', 'seperti', 'dalam', 'hari', 'lama',
    };
    return RegExp(r'[a-z]{4,}')
        .allMatches(text)
        .map((m) => m.group(0)!)
        .where((w) => !stop.contains(w))
        .toSet()
        .toList();
  }

  static bool _fuzzyContainsAny(String haystack, List<String> keywords) {
    int hits = 0;
    for (final k in keywords) {
      if (haystack.contains(k)) hits++;
    }
    return hits >= 1;
  }
}
