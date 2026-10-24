import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// Alergen matcher BPOM 14 — dipakai fitur Scan Label.
class AllergenMatcher {
  List<Map<String, dynamic>> _allergens = [];

  Future<void> load() async {
    if (_allergens.isNotEmpty) return;
    final raw = await rootBundle.loadString('assets/data/allergens.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;
    _allergens =
        (data['bpom_14_allergens'] as List).cast<Map<String, dynamic>>();
  }

  List<String> get labels => _allergens.map((a) => a['label'] as String).toList();

  /// Match teks label produk ke 14 alergen BPOM.
  /// Fuzzy: substring + Levenshtein distance <= 1 untuk kata 6+ char.
  List<AllergenHit> match(String labelText) {
    final lower = labelText.toLowerCase();
    final words = RegExp(r"[a-zà-ÿ\u00C0-\u024F]+")
        .allMatches(lower)
        .map((m) => m.group(0)!)
        .toList();
    final hits = <AllergenHit>[];
    for (final a in _allergens) {
      final syns = (a['synonyms'] as List).cast<String>();
      String? matched;
      for (final syn in syns) {
        if (lower.contains(syn.toLowerCase())) {
          matched = syn;
          break;
        }
        // fuzzy utk sinonim panjang (typo OCR)
        for (final w in words) {
          if (w.length >= 6 &&
              (w.length - syn.length).abs() <= 2 &&
              _levenshtein(w, syn.toLowerCase()) <= 1) {
            matched = '$syn ~$w';
            break;
          }
        }
        if (matched != null) break;
      }
      if (matched != null) {
        hits.add(AllergenHit(
          id: a['id'] as String,
          label: a['label'] as String,
          evidence: matched,
        ));
      }
    }
    return hits;
  }

  static int _levenshtein(String a, String b) {
    final m = a.length, n = b.length;
    final dp = List.generate(m + 1, (_) => List.filled(n + 1, 0));
    for (var i = 0; i <= m; i++) dp[i][0] = i;
    for (var j = 0; j <= n; j++) dp[0][j] = j;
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
  final String evidence; // sinonim / kata yang cocok
  AllergenHit({required this.id, required this.label, required this.evidence});

  Map<String, dynamic> toJson() =>
      {'id': id, 'label': label, 'evidence': evidence};

  factory AllergenHit.fromJson(Map<String, dynamic> j) => AllergenHit(
      id: j['id'], label: j['label'], evidence: j['evidence'] ?? '');
}
