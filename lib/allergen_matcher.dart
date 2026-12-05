import 'data_loader.dart';

enum ScanMode { food, skincare }

/// Dual-Mode Matcher (Makanan BPOM + Skincare INCI) — dipakai fitur Scan Label.
class AllergenMatcher {
  List<Map<String, dynamic>> _bpomAllergens = [];
  List<Map<String, dynamic>> _foodTriggers = [];
  List<Map<String, dynamic>> _skincareInci = [];

  Future<void> load() async {
    if (_bpomAllergens.isNotEmpty || _skincareInci.isNotEmpty) return;
    final data = await AllergenData.load();
    _bpomAllergens = data.bpom14Allergens;
    _foodTriggers = data.foodTriggers;
    _skincareInci = data.skincareInci;
  }

  List<String> get labels =>
      _bpomAllergens.map((a) => a['label'] as String).toList();

  /// Match teks label produk sesuai mode (Makanan BPOM atau Skincare INCI).
  /// Fuzzy: substring + Levenshtein distance <= 1 untuk kata 6+ char.
  List<AllergenHit> match(String labelText, {ScanMode mode = ScanMode.food}) {
    final lower = labelText.toLowerCase();
    final words = RegExp(r"[a-z0-9à-ÿ\u00C0-\u024F-]+")
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .toList();

    if (mode == ScanMode.skincare) {
      return _matchSkincare(lower, words);
    }
    return _matchFood(lower, words);
  }

  List<AllergenHit> _matchFood(String lower, List<String> words) {
    final hits = <AllergenHit>[];
    final seen = <String>{};

    // 1. Prioritaskan 14 Alergen Wajib BPOM
    for (final a in _bpomAllergens) {
      final syns = ((a['synonyms'] as List?) ?? []).cast<String>();
      final matched = _findMatch(lower, words, syns);
      if (matched != null) {
        final id = a['id'] as String;
        seen.add(id.toLowerCase());
        hits.add(AllergenHit(
          id: id,
          label: a['label'] as String,
          evidence: matched,
          category: 'Alergen Wajib BPOM',
          riskScore: 4,
        ));
      }
    }

    // 2. Tambahan dari dataset food_triggers (histamin, aditif, cross-reactivity)
    for (final f in _foodTriggers) {
      final rawSyns = (f['sinonim_label_ocr'] as String? ?? '')
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      final matched = _findMatch(lower, words, rawSyns);
      if (matched != null) {
        final name = f['nama_makanan'] as String;
        if (seen.any((s) => name.toLowerCase().contains(s))) continue;
        final riskText = (f['risiko_anafilaksis'] as String? ?? '').toLowerCase();
        final score = riskText.contains('sangat')
            ? 5
            : riskText.contains('tinggi')
                ? 4
                : riskText.contains('sedang')
                    ? 3
                    : 2;
        hits.add(AllergenHit(
          id: f['id'] as String,
          label: name,
          evidence: matched,
          category: f['kelompok_bpom'] as String? ?? 'Pemicu Makanan',
          riskScore: score,
          alternative: f['alternatif_aman'] as String?,
        ));
      }
    }

    hits.sort((a, b) => b.riskScore.compareTo(a.riskScore));
    return hits;
  }

  List<AllergenHit> _matchSkincare(String lower, List<String> words) {
    final hits = <AllergenHit>[];
    for (final s in _skincareInci) {
      final aliases = (s['alias_label_ocr'] as String? ?? '')
          .split(',')
          .map((x) => x.trim())
          .where((x) => x.isNotEmpty)
          .toList();
      final matched = _findMatch(lower, words, aliases);
      if (matched != null) {
        hits.add(AllergenHit(
          id: s['id'] as String,
          label: s['nama_bahan_inci'] as String,
          evidence: matched,
          category: s['kategori_risiko'] as String? ?? 'Bahan Berisiko',
          riskScore: (s['skor_risiko'] as num?)?.toInt() ?? 3,
          alternative: s['alternatif_aman'] as String?,
        ));
      }
    }
    hits.sort((a, b) => b.riskScore.compareTo(a.riskScore));
    return hits;
  }

  String? _findMatch(String lower, List<String> words, List<String> syns) {
    for (final syn in syns) {
      final synLower = syn.toLowerCase();
      if (synLower.length < 2) continue;
      if (lower.contains(synLower)) {
        return syn;
      }
      if (synLower.length >= 6 && !synLower.contains(' ')) {
        for (final w in words) {
          if (w.length >= 6 &&
              (w.length - synLower.length).abs() <= 2 &&
              _levenshtein(w, synLower) <= 1) {
            return '$syn ~$w';
          }
        }
      }
    }
    return null;
  }

  static int _levenshtein(String a, String b) {
    final m = a.length, n = b.length;
    final dp = List.generate(m + 1, (_) => List.filled(n + 1, 0));
    for (var i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (var j = 0; j <= n; j++) {
      dp[0][j] = j;
    }
    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        dp[i][j] = [
          dp[i - 1][j] + 1,
          dp[i][j - 1] + 1,
          dp[i - 1][j - 1] + cost
        ].reduce((x, y) => x < y ? x : y);
      }
    }
    return dp[m][n];
  }
}

class AllergenHit {
  final String id;
  final String label;
  final String evidence;
  final String category;
  final int riskScore;
  final String? alternative;

  AllergenHit({
    required this.id,
    required this.label,
    required this.evidence,
    this.category = '',
    this.riskScore = 3,
    this.alternative,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'evidence': evidence,
        'category': category,
        'riskScore': riskScore,
        if (alternative != null) 'alternative': alternative,
      };

  factory AllergenHit.fromJson(Map<String, dynamic> j) => AllergenHit(
        id: j['id'] as String,
        label: j['label'] as String,
        evidence: j['evidence'] as String? ?? '',
        category: j['category'] as String? ?? '',
        riskScore: (j['riskScore'] as num?)?.toInt() ?? 3,
        alternative: j['alternative'] as String?,
      );
}
