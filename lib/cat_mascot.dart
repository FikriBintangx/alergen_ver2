import 'package:flutter/material.dart';

/// Maskot kucing putih kawaii ala design board:
/// badan bulat, kedip satu mata, telinga ungu, kalung ungu,
/// pegang kaca pembesar (motif detektif).
class CatMascot extends StatelessWidget {
  final double size;
  final bool withMagnifier;
  const CatMascot({super.key, this.size = 120, this.withMagnifier = true});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _CatPainter(withMagnifier: withMagnifier)),
      ),
    );
  }
}

class _CatPainter extends CustomPainter {
  final bool withMagnifier;
  _CatPainter({required this.withMagnifier});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final white = Paint()..color = const Color(0xFFF7F5FC);
    final outline = Paint()
      ..color = const Color(0xFF3B3350)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.022;
    final purple = Paint()..color = const Color(0xFF8B5CF6);
    final lavender = Paint()..color = const Color(0xFFA78BFA);
    final darkEye = Paint()..color = const Color(0xFF2B2536);

    // telinga (dengan inner ungu)
    final ears = Path()
      ..moveTo(w * 0.20, h * 0.34)
      ..lineTo(w * 0.27, h * 0.12)
      ..lineTo(w * 0.43, h * 0.24)
      ..close()
      ..moveTo(w * 0.80, h * 0.34)
      ..lineTo(w * 0.73, h * 0.12)
      ..lineTo(w * 0.57, h * 0.24)
      ..close();
    canvas.drawPath(ears, white);
    canvas.drawPath(ears, outline);
    final innerEars = Path()
      ..moveTo(w * 0.245, h * 0.30)
      ..lineTo(w * 0.285, h * 0.175)
      ..lineTo(w * 0.385, h * 0.245)
      ..close()
      ..moveTo(w * 0.755, h * 0.30)
      ..lineTo(w * 0.715, h * 0.175)
      ..lineTo(w * 0.615, h * 0.245)
      ..close();
    canvas.drawPath(innerEars, purple);

    // kepala
    final head = Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.44), width: w * 0.60, height: h * 0.52);
    canvas.drawOval(head, white);
    canvas.drawOval(head, outline);

    // mata: kanan besar (terbuka) + highlight, kiri kedip (garis lengkung)
    canvas.drawCircle(Offset(w * 0.60, h * 0.43), w * 0.055, darkEye);
    canvas.drawCircle(
        Offset(w * 0.62, h * 0.405), w * 0.018, white); // highlight
    final blink = Path()
      ..moveTo(w * 0.33, h * 0.43)
      ..quadraticBezierTo(w * 0.40, h * 0.485, w * 0.47, h * 0.43);
    canvas.drawPath(
        blink,
        Paint()
          ..color = const Color(0xFF2B2536)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.028
          ..strokeCap = StrokeCap.round);

    // hidung + mulut kecil
    canvas.drawCircle(Offset(w * 0.5, h * 0.52), w * 0.018, purple);
    final mouth = Path()
      ..moveTo(w * 0.5, h * 0.545)
      ..quadraticBezierTo(w * 0.47, h * 0.575, w * 0.45, h * 0.545)
      ..moveTo(w * 0.5, h * 0.545)
      ..quadraticBezierTo(w * 0.53, h * 0.575, w * 0.55, h * 0.545);
    canvas.drawPath(
        mouth,
        Paint()
          ..color = const Color(0xFF3B3350)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.015);

    // kalung/bandana ungu
    final collar = Rect.fromLTWH(w * 0.30, h * 0.635, w * 0.40, h * 0.05);
    canvas.drawRRect(
        RRect.fromRectAndRadius(collar, Radius.circular(w * 0.03)), purple);

    // kumis
    final whisker = Paint()
      ..color = const Color(0xFF8A8499)
      ..strokeWidth = w * 0.012
      ..strokeCap = StrokeCap.round;
    for (final dy in [-0.03, 0.0, 0.03]) {
      canvas.drawLine(Offset(w * 0.38, h * 0.53 + dy * h),
          Offset(w * 0.24, h * 0.50 + dy * h), whisker);
      canvas.drawLine(Offset(w * 0.62, h * 0.53 + dy * h),
          Offset(w * 0.76, h * 0.50 + dy * h), whisker);
    }

    // kaca pembesar (kanan bawah)
    if (withMagnifier) {
      final cx = w * 0.76, cy = h * 0.70, r = w * 0.14;
      final lensPaint = Paint()..color = const Color(0xFFEDE9FF).withOpacity(.25);
      canvas.drawCircle(Offset(cx, cy), r, lensPaint);
      final lensStroke = Paint()
        ..color = const Color(0xFFA78BFA)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.03;
      canvas.drawCircle(Offset(cx, cy), r, lensStroke);
      final handle = Paint()
        ..color = const Color(0xFFA78BFA)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.045
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(cx + r * 0.72, cy + r * 0.72),
          Offset(cx + r * 1.35, cy + r * 1.35), handle);
    }

    // sparkle bintang kecil ungu
    void sparkle(double x, double y, double s) {
      final p = Path()
        ..moveTo(x, y - s)
        ..quadraticBezierTo(x, y, x + s, y)
        ..quadraticBezierTo(x, y, x, y + s)
        ..quadraticBezierTo(x, y, x - s, y)
        ..quadraticBezierTo(x, y, x, y - s);
      canvas.drawPath(p, lavender);
    }

    sparkle(w * 0.14, h * 0.22, w * 0.045);
    sparkle(w * 0.88, h * 0.18, w * 0.035);
    sparkle(w * 0.12, h * 0.62, w * 0.03);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
