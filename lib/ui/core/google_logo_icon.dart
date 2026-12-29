import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Locally painted Google "G" mark so login/settings buttons need no external image request.
class GoogleLogoIcon extends StatelessWidget {
  final double size;

  const GoogleLogoIcon({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleLogoPainter(),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final center = Offset(s / 2, s / 2);
    final stroke = s * 0.2;
    final radius = (s - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    Paint arcPaint(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    // Red top-left to top-right
    canvas.drawArc(rect, -math.pi * 0.85, math.pi * 0.65, false, arcPaint(const Color(0xFFEA4335)));
    // Yellow left
    canvas.drawArc(rect, math.pi * 0.72, math.pi * 0.43, false, arcPaint(const Color(0xFFFBBC05)));
    // Green bottom
    canvas.drawArc(rect, math.pi * 0.18, math.pi * 0.56, false, arcPaint(const Color(0xFF34A853)));
    // Blue right arc + crossbar
    canvas.drawArc(rect, -math.pi * 0.02, math.pi * 0.22, false, arcPaint(const Color(0xFF4285F4)));

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTWH(s * 0.5, s * 0.5 - stroke * 0.45, radius + stroke * 0.48, stroke * 0.9),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
