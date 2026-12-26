import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// A local illustration for the library. No release artwork is fetched.
class GameArt extends CustomPainter {
  const GameArt();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width - size.height * 1.37, 0);
    canvas.scale(size.height / 440);
    const ink = Color(0xff132335);
    const gold = Color(0xffffdf79);
    const sea = Color(0xff74e2cb);
    const coral = Color(0xffff9072);
    const offWhite = Color(0xffffefd4);
    final paint = Paint();
    void dot(double x, double y, double r, Color color) =>
        canvas.drawCircle(Offset(x, y), r, paint..color = color);
    void box(double x, double y, double w, double h, double r, Color color) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          paint..color = color,
        );
    void line(
      double x,
      double y,
      double x2,
      double y2,
      double width,
      Color color,
    ) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x2, y2),
        Paint()
          ..color = color
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    void spark(double x, double y, double r, Color color) {
      canvas.save();
      canvas.translate(x, y);
      final path = Path()
        ..moveTo(0, -r)
        ..quadraticBezierTo(1, -1, r, 0)
        ..quadraticBezierTo(1, 1, 0, r)
        ..quadraticBezierTo(-1, 1, -r, 0)
        ..quadraticBezierTo(-1, -1, 0, -r);
      canvas.drawPath(path, paint..color = color);
      canvas.restore();
    }

    // Orbital rings and stars.
    for (var i = 0; i < 2; i++) {
      canvas.drawCircle(
        const Offset(330, 220),
        140 + i * 50,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0x296ebeb5)
          ..strokeWidth = 1.5,
      );
    }
    final random = math.Random(12);
    for (var i = 0; i < 56; i++) {
      dot(
        53 + random.nextDouble() * 538,
        20 + random.nextDouble() * 405,
        random.nextDouble() * 1.8,
        const Color(0x866bdac2),
      );
    }
    spark(136, 114, 19, sea);
    spark(524, 112, 24, gold);
    spark(480, 45, 9, offWhite);
    spark(47, 272, 11, gold);
    spark(357, 326, 13, sea);
    spark(275, 376, 22, gold);
    spark(503, 387, 9, offWhite);
    dot(398, 119, 12, coral);
    dot(151, 360, 12, sea);
    dot(542, 334, 18, gold);
    void critter(
      double x,
      double y,
      double turn,
      double scale,
      Color color,
      int kind,
    ) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(turn);
      canvas.scale(scale);
      for (final d in [-1.0, 1.0]) {
        line(d * 43, 13, d * 88, kind == 1 ? -40 : d * 39, 22, ink);
        dot(d * 88, kind == 1 ? -40 : d * 39, 15, offWhite);
        line(d * 22, 47, d * 37, 82, 22, ink);
        box(d * 42 - 22, 70, 44, 26, 13, color);
      }
      if (kind == 0) {
        line(-14, -60, -27, -91, 9, ink);
        dot(-27, -91, 12, color);
      }
      box(-62, -67, 124, 134, kind == 1 ? 30 : 61, ink);
      box(-62, -73, 124, 128, kind == 1 ? 30 : 61, color);
      if (kind == 2) {
        for (final x in [-39.0, 0.0, 39.0]) {
          dot(x, -55, 22, color);
        }
      }
      box(-48, -39, 96, 65, 32, ink);
      for (final d in [-1.0, 1.0]) {
        if (kind == 2) {
          line(d * 19 - 6, -9, d * 19, -16, 7, offWhite);
          line(d * 19 + 6, -9, d * 19, -16, 7, offWhite);
        } else {
          box(d * 18 - 6, -24, 12, 26, 6, offWhite);
        }
      }
      canvas.drawArc(
        const Rect.fromLTWH(-8, 0, 16, 12),
        0,
        math.pi,
        false,
        Paint()
          ..color = offWhite
          ..strokeWidth = 4
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );
      canvas.restore();
    }

    critter(298, 123, -.22, 1.02, gold, 0);
    critter(201, 267, .19, .89, sea, 1);
    critter(430, 245, .28, 1.15, coral, 2);
  }

  @override
  bool shouldRepaint(GameArt oldDelegate) => false;
}
