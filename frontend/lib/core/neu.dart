import 'package:flutter/material.dart';

// ═══════════════════════════════════════════════════════════════════
// 1. Sombra interna real
// ═══════════════════════════════════════════════════════════════════

/// Pinta sombras internas dentro de um retângulo arredondado.
///
/// O Flutter não tem `inset box-shadow` nativo: desenhamos um "buraco"
/// (retângulo gigante MENOS a forma deslocada) com blur, recortado pela
/// própria forma.
class NeuInnerShadowPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final List<BoxShadow> shadows;

  const NeuInnerShadowPainter({
    required this.borderRadius,
    required this.shadows,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect);

    canvas.saveLayer(rect, Paint());
    canvas.clipRRect(rrect);

    for (final shadow in shadows) {
      final paint = Paint()
        ..color = shadow.color
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          shadow.blurRadius <= 0 ? 0.01 : shadow.blurRadius * 0.57,
        );

      // Retângulo grande com um "furo" na forma deslocada (evenOdd).
      final hole = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect.inflate(size.longestSide))
        ..addRRect(rrect.shift(shadow.offset).deflate(shadow.spreadRadius));

      canvas.drawPath(hole, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(NeuInnerShadowPainter old) =>
      old.borderRadius != borderRadius || old.shadows != shadows;
}

// ═══════════════════════════════════════════════════════════════════
// 2. Bisel / contorno em gradiente
// ═══════════════════════════════════════════════════════════════════

class NeuBevelPainter extends CustomPainter {
  final BorderRadius borderRadius;
  final Gradient gradient;
  final double width;

  const NeuBevelPainter({
    required this.borderRadius,
    required this.gradient,
    this.width = 1.4,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(width / 2);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = gradient.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(NeuBevelPainter old) =>
      old.borderRadius != borderRadius ||
      old.gradient != gradient ||
      old.width != width;
}
