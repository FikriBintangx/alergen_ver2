import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

/// Loader dataset sederhana dari assets/data/allergens.json
class AllergenData {
  final List<Map<String, dynamic>> allergenTypes;
  final List<Map<String, dynamic>> symptoms;
  final String disclaimer;

  AllergenData({
    required this.allergenTypes,
    required this.symptoms,
    required this.disclaimer,
  });

  static Future<AllergenData> load() async {
    final raw = await rootBundle.loadString('assets/data/allergens.json');
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return AllergenData(
      allergenTypes:
          (data['allergen_types'] as List).cast<Map<String, dynamic>>(),
      symptoms: (data['symptoms'] as List).cast<Map<String, dynamic>>(),
      disclaimer: data['disclaimer'] as String? ?? '',
    );
  }
}
