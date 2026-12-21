import 'package:flutter/material.dart';

/// Maskot kucing ungu glossy (gaya maskot 3D ala Dot):
/// kepala bulat bergradien, dua mata oval, pipi merona,
/// opsional kaca pembesar putih (motif detektif).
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
    const purpleLight = Color(0xFFC4B5FD);
    const purpleMid = Color(0xFF8B5CF6);
    const purpleDeep = Color(0xFF5B21B6);
    const eyeColor = Color(0xFF1B1030);

    final head = Rect.fromCenter(
        center: Offset(w * 0.5, h * 0.48), width: w * 0.66, height: h * 0.56);

    // Gradien glossy ala maskot 3D: terang kiri-atas, gelap kanan-bawah.
    Paint glossy(Rect r) => Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.45, -0.55),
        radius: 1.05,
        colors: const [purpleLight, purpleMid, purpleDeep],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(r);

    // bayangan lembut di bawah
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(w * 0.5, h * 0.86), width: w * 0.46, height: h * 0.06),
      Paint()
        ..color = const Color(0x55000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.03),
    );

    // telinga membulat
    Path ear(double tipX, double baseL, double baseR) {
      return Path()
        ..moveTo(w * baseL, h * 0.34)
        ..quadraticBezierTo(w * tipX, h * 0.02, w * tipX, h * 0.10)
        ..quadraticBezierTo(w * tipX, h * 0.04, w * baseR, h * 0.26)
        ..close();
    }

    final earL = ear(0.24, 0.20, 0.44);
    final earR = ear(0.76, 0.80, 0.56);
    final earRect = Rect.fromLTWH(0, 0, w, h * 0.5);
    canvas.drawPath(earL, glossy(earRect));
    canvas.drawPath(earR, glossy(earRect));
    final inner = Paint()..color = const Color(0xFFEDE9FE).withOpacity(0.55);
    canvas.drawPath(
        Path()
          ..moveTo(w * 0.25, h * 0.28)
          ..quadraticBezierTo(w * 0.25, h * 0.12, w * 0.37, h * 0.24)
          ..close(),
        inner);
    canvas.drawPath(
        Path()
          ..moveTo(w * 0.75, h * 0.28)
          ..quadraticBezierTo(w * 0.75, h * 0.12, w * 0.63, h * 0.24)
          ..close(),
        inner);

    // kepala
    canvas.drawOval(head, glossy(head));

    // kilau di kiri atas
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(w * 0.36, h * 0.31), width: w * 0.20, height: h * 0.09),
      Paint()
        ..color = Colors.white.withOpacity(0.35)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
    );

    // mata: dua oval vertikal (kanan kedip kalau withMagnifier false? tetap simpel)
    for (final ex in [0.41, 0.59]) {
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * ex, h * 0.47), width: w * 0.065, height: h * 0.10),
        Paint()..color = eyeColor,
      );
      canvas.drawCircle(Offset(w * (ex + 0.012), h * 0.45), w * 0.014,
          Paint()..color = Colors.white.withOpacity(0.9));
    }

    // pipi merona
    final blush = Paint()
      ..color = const Color(0xFFF9A8D4).withOpacity(0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.015);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.31, h * 0.56), width: w * 0.09, height: h * 0.04),
        blush);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(w * 0.69, h * 0.56), width: w * 0.09, height: h * 0.04),
        blush);

    // mulut kecil
    final mouth = Path()
      ..moveTo(w * 0.47, h * 0.555)
      ..quadraticBezierTo(w * 0.485, h * 0.575, w * 0.5, h * 0.555)
      ..quadraticBezierTo(w * 0.515, h * 0.575, w * 0.53, h * 0.555);
    canvas.drawPath(
        mouth,
        Paint()
          ..color = eyeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.014
          ..strokeCap = StrokeCap.round);

    // kumis tipis putih
    final whisker = Paint()
      ..color = Colors.white.withOpacity(0.55)
      ..strokeWidth = w * 0.010
      ..strokeCap = StrokeCap.round;
    for (final dy in [-0.02, 0.015]) {
      canvas.drawLine(Offset(w * 0.30, h * (0.53 + dy)),
          Offset(w * 0.19, h * (0.51 + dy * 1.6)), whisker);
      canvas.drawLine(Offset(w * 0.70, h * (0.53 + dy)),
          Offset(w * 0.81, h * (0.51 + dy * 1.6)), whisker);
    }

    // kaca pembesar putih (motif detektif)
    if (withMagnifier) {
      final cx = w * 0.79, cy = h * 0.72, r = w * 0.12;
      canvas.drawCircle(
          Offset(cx, cy), r, Paint()..color = Colors.white.withOpacity(0.18));
      canvas.drawCircle(
          Offset(cx, cy),
          r,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.028);
      canvas.drawLine(
          Offset(cx + r * 0.72, cy + r * 0.72),
          Offset(cx + r * 1.4, cy + r * 1.4),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.045
            ..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
