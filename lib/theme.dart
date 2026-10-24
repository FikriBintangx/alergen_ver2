import 'package:flutter/material.dart';

/// Tema AlergiQ — dark violet/lavender sesuai design board.
class AppTheme {
  static const Color bg = Color(0xFF1A1721); // screen bg (charcoal-violet)
  static const Color surface = Color(0xFF242030); // card/input
  static const Color surface2 = Color(0xFF2A2633);
  static const Color accent = Color(0xFFA78BFA); // lavender CTA
  static const Color accentDeep = Color(0xFF8B5CF6); // violet badge
  static const Color bubble = Color(0xFF4C3D78); // chat bubble
  static const Color text = Color(0xFFFFFFFF);
  static const Color muted = Color(0xFF9CA3AF);

  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: bg,
        colorScheme: ColorScheme.dark(
          primary: accent,
          secondary: accentDeep,
          surface: surface,
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: bg,
          elevation: 0,
          centerTitle: false,
          iconTheme: IconThemeData(color: text),
          titleTextStyle: TextStyle(
              color: text, fontSize: 17, fontWeight: FontWeight.w600),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: const Color(0xFF17131F),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            textStyle:
                const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: accent,
            side: const BorderSide(color: accent),
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          hintStyle: const TextStyle(color: muted),
          labelStyle: const TextStyle(color: muted),
          prefixIconColor: muted,
        ),
        cardTheme: CardThemeData(
          color: surface,
          elevation: 0,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      );
}

/// Progress bar tersegmen ala design (2/5, 3/5, dst)
class StepProgress extends StatelessWidget {
  final int step; // 1..5
  final int total;
  const StepProgress({super.key, required this.step, this.total = 5});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: List.generate(total, (i) {
        final active = i < step;
        return Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            height: 5,
            decoration: BoxDecoration(
              color: active ? AppTheme.accent : AppTheme.surface,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        );
      }),
    );
  }
}
