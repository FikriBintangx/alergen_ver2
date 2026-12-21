import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import 'local_db.dart';

Map<String, dynamic> _decodeJsonMap(String raw) =>
    jsonDecode(raw) as Map<String, dynamic>;

/// Loader dataset utama (Offline-First / Stale-While-Revalidate):
/// 1. Langsung kembalikan assets/data/allergens.json (di-decode di isolate via compute)
///    + overlay snapshot remote terakhir dari SQLite kv_cache jika ada
/// 2. Jika SHEET_API_URL di-set saat build, refresh diam-diam di background & simpan ke SQLite
class AllergenData {
  static const String _sheetApiUrl = String.fromEnvironment(
    'SHEET_API_URL',
    defaultValue: 'https://alergiq-backoffice.vercel.app/api/dataset',
  );
  static const String _remoteCacheKey = 'kb_remote_json';
  static const List<String> _remoteKeys = [
    'skin_conditions',
    'indicators',
    'food_triggers',
    'skincare_inci',
    'rules',
    'red_flags',
  ];

  static AllergenData? _cache;
  static Map<String, Map<String, dynamic>>? _visualPatternsCache;
  static DateTime? _lastAttempt;
  static bool _refreshing = false;
  static Future<AllergenData>? _loading;
  static late Map<String, dynamic> _baseData;

  static bool _complete(Map<String, dynamic> data) => _remoteKeys.every((key) {
    final rows = data[key];
    return rows is List && rows.isNotEmpty &&
        rows.every((row) => row is Map<String, dynamic> && row.isNotEmpty);
  });

  final List<Map<String, dynamic>> allergenTypes;
  final List<Map<String, dynamic>> symptoms;
  final List<Map<String, dynamic>> bpom14Allergens;
  final List<Map<String, dynamic>> skinConditions;
  final List<Map<String, dynamic>> indicators;
  final List<Map<String, dynamic>> foodTriggers;
  final List<Map<String, dynamic>> skincareInci;
  final List<Map<String, dynamic>> rules;
  final List<Map<String, dynamic>> redFlags;
  final String disclaimer;
  final String source;

  AllergenData({
    required this.allergenTypes,
    required this.symptoms,
    this.bpom14Allergens = const [],
    required this.skinConditions,
    required this.indicators,
    required this.foodTriggers,
    required this.skincareInci,
    required this.rules,
    required this.redFlags,
    required this.disclaimer,
    this.source = 'bundled',
  });

  static List<Map<String, dynamic>> _castList(dynamic raw) {
    if (raw is List) {
      return raw.cast<Map<String, dynamic>>();
    }
    return const [];
  }

  static AllergenData _fromMap(Map<String, dynamic> data, String source) {
    return AllergenData(
      allergenTypes: _castList(data['allergen_types']),
      symptoms: _castList(data['symptoms']),
      bpom14Allergens: _castList(data['bpom_14_allergens']),
      skinConditions: _castList(data['skin_conditions']),
      indicators: _castList(data['indicators']),
      foodTriggers: _castList(data['food_triggers']),
      skincareInci: _castList(data['skincare_inci']),
      rules: _castList(data['rules']),
      redFlags: _castList(data['red_flags']),
      disclaimer: data['disclaimer'] as String? ?? '',
      source: source,
    );
  }

  static void _mergeRemote(
      Map<String, dynamic> target, Map<String, dynamic> remote) {
    for (final k in _remoteKeys) {
      if (remote[k] is List && (remote[k] as List).isNotEmpty) {
        target[k] = remote[k];
      }
    }
  }

  static Future<AllergenData> load({bool forceRefresh = false}) async {
    if (_cache == null) {
      await (_loading ??= _loadLocal().whenComplete(() => _loading = null));
    }
    final now = DateTime.now();
    if (_sheetApiUrl.isNotEmpty && !_refreshing &&
        (forceRefresh || _lastAttempt == null ||
         now.difference(_lastAttempt!) >= const Duration(minutes: 1))) {
      _lastAttempt = now;
      _refreshing = true;
      unawaited(_refreshInBackground(Map.of(_baseData))
          .whenComplete(() => _refreshing = false));
    }
    return _cache!;
  }

  static Future<AllergenData> _loadLocal() async {
    final raw = await rootBundle.loadString('assets/data/allergens.json');
    final data = await compute(_decodeJsonMap, raw);
    var source = 'bundled';

    try {
      final cachedRemote = await LocalDb.getMeta(_remoteCacheKey);
      if (cachedRemote != null && cachedRemote.isNotEmpty) {
        final remoteMap = await compute(_decodeJsonMap, cachedRemote);
        if (_complete(remoteMap)) {
          _mergeRemote(data, remoteMap);
          source = 'cached_api';
        }
      }
    } catch (_) {
      // Abaikan jika SQLite belum siap atau cache korup
    }

    _baseData = data;
    return _cache = _fromMap(data, source);
  }

  static Future<void> _refreshInBackground(Map<String, dynamic> baseData) async {
    try {
      final resp = await http
          .get(Uri.parse(_sheetApiUrl))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final bodyStr = utf8.decode(resp.bodyBytes);
        final remote = await compute(_decodeJsonMap, bodyStr);
        if (!_complete(remote)) return;
        _mergeRemote(baseData, remote);
        _cache = _fromMap(baseData, 'live_api');
        try {
          await LocalDb.setMeta(_remoteCacheKey, bodyStr);
        } catch (_) {}
      }
    } catch (_) {
      // Offline / timeout -> tetap pakai dataset lokal yang sudah lengkap
    }
  }

  /// Muat & cache deskriptor visual (`assets/data/visual_patterns.json`) keyed by disease ID (D01..D26).
  /// Mengembalikan `{}` dengan aman bila file belum ada.
  static Future<Map<String, Map<String, dynamic>>> loadVisualPatterns() async {
    if (_visualPatternsCache != null) return _visualPatternsCache!;
    try {
      final raw =
          await rootBundle.loadString('assets/data/visual_patterns.json');
      final decoded = await compute(_decodeJsonMap, raw);
      final out = <String, Map<String, dynamic>>{};
      decoded.forEach((k, v) {
        if (v is Map) {
          out[k] = Map<String, dynamic>.from(v);
        }
      });
      _visualPatternsCache = out;
      return out;
    } catch (_) {
      _visualPatternsCache = const {};
      return _visualPatternsCache!;
    }
  }
}
