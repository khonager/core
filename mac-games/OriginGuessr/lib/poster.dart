import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Original postcard artwork, painted at 600 × 240 and cropped to fill.
class TravelPoster extends StatelessWidget {
  const TravelPoster({super.key});

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: CustomPaint(painter: _Poster(), size: Size(600, 240)),
  );
}

class _Poster extends CustomPainter {
  const _Poster();

  @override
  bool shouldRepaint(_Poster oldDelegate) => false;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.max(size.width / 600, size.height / 240);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      (size.width - 600 * scale) / 2,
      (size.height - 240 * scale) / 2,
    );
    canvas.scale(scale);
    _Print(canvas).draw();
    canvas.restore();
  }
}

class _Print {
  _Print(this.canvas);
  final Canvas canvas;
  final random = math.Random(201);
  static const snow = Color(0xfffff9ed);
  static const sun = Color(0xfff7bb54);
  static const orange = Color(0xffd95928);
  static const shadow = Color(0xff255d61);
  static const pine = Color(0xff113f3d);
  static const deep = Color(0xff092e32);
  static const blue = Color(0xff458a8e);
  static const sea = Color(0xff71b2aa);

  void fill(Path path, Color color) =>
      canvas.drawPath(path, Paint()..color = color);

  void cut(Color color, List<double> points) {
    final path = Path()..moveTo(points[0], points[1]);
    for (var i = 2; i < points.length; i += 2) {
      path.lineTo(points[i], points[i + 1]);
    }
    fill(path..close(), color);
  }

  void disc(Color color, double x, double y, double radius) =>
      canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);

  void cloud(double x, double y, double scale) {
    canvas.save();
    canvas.translate(x, y);
    canvas.scale(scale);
    fill(
      Path()
        ..moveTo(0, 0)
        ..quadraticBezierTo(3, -7, 14, -6)
        ..cubicTo(16, -14, 22, -18, 31, -16)
        ..cubicTo(38, -35, 65, -32, 68, -11)
        ..quadraticBezierTo(80, -15, 84, -5)
        ..quadraticBezierTo(97, -6, 102, 0)
        ..close(),
      const Color(0xffffecc4),
    );
    // dart format off
    cut(const Color(0xffffdaa0), const [
      20,0, 49,-2, 56,-7, 63,-4, 69,-4, 77,0,
    ]);
    // dart format on
    canvas.restore();
  }

  void sky() {
    const rect = Rect.fromLTWH(0, 0, 600, 158);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff5eb9bc), Color(0xfff0dda0), Color(0xffffad57)],
          stops: [0, .55, 1],
        ).createShader(rect),
    );
    disc(snow, 128, 69, 40);
    cloud(-15, 54, .82);
    cloud(54, 83, .68);
    cloud(233, 64, .75);
    cloud(446, 95, 1.1);
    cloud(521, 53, .69);
    for (final (x, y, w) in [
      (300.0, 33.0, 12.0),
      (316.0, 23.0, 8.0),
      (328.0, 36.0, 7.0),
    ]) {
      fill(
        Path()
          ..moveTo(x - w, y - 4)
          ..quadraticBezierTo(x - 3, y - 4, x, y)
          ..quadraticBezierTo(x + 3, y - 5, x + w, y - 4)
          ..quadraticBezierTo(x + 4, y - 2, x, y + 4)
          ..quadraticBezierTo(x - 3, y - 1, x - w, y - 4),
        pine,
      );
    }
  }

  void mountains() {
    // dart format off
    cut(const Color(0xffaeac89), const [
      0,102, 41,77, 78,92, 102,80, 148,115, 214,119, 269,82,
      289,96, 330,68, 367,92, 381,85, 421,106, 461,86, 493,106,
      537,77, 600,102, 600,160, 0,160,
    ]);
    cut(const Color(0xffffd089), const [
      275,112, 330,68, 320,91, 307,111, 312,91,
    ]);
    cut(blue, const [
      249,142, 310,106, 326,109, 366,82, 402,111, 424,106, 445,114,
      480,80, 494,87, 509,71, 514,73, 544,49, 559,66, 568,62,
      600,89, 600,159, 249,159,
    ]);
    cut(const Color(0xff96c2ad), const [
      450,110, 480,80, 477,97, 509,71, 514,73, 544,49, 525,92,
      532,79, 512,109, 517,88, 494,108, 500,90, 462,119,
    ]);
    cut(snow, const [
      495,86, 509,71, 514,73, 544,49, 559,66, 568,62, 589,81,
      568,69, 559,77, 547,60, 546,74, 540,65, 521,83, 526,71,
      513,81, 508,78,
    ]);
    cut(shadow, const [
      0,115, 71,75, 105,98, 118,92, 130,94, 152,69, 161,75,
      183,50, 189,51, 207,24, 219,43, 229,50, 239,67, 252,58,
      277,88, 288,85, 330,122, 365,136, 380,157, 0,157,
    ]);
    cut(const Color(0xffe8904b), const [
      72,115, 118,92, 130,94, 152,69, 161,75, 183,50, 189,51,
      207,24, 196,75, 172,99, 159,121, 164,99, 151,108, 157,86,
      130,116,
    ]);
    cut(sun, const [
      119,116, 170,75, 159,90, 176,77, 212,51, 171,104, 181,85,
      166,99, 170,89,
    ]);
    cut(blue, const [
      208,30, 218,65, 246,95, 228,86, 236,104, 208,74, 184,100,
      203,62,
    ]);
    cut(blue, const [
      235,80, 252,58, 250,77, 275,111, 256,99,
    ]);
    cut(snow, const [
      124,101, 152,69, 161,75, 183,50, 189,51, 207,24, 219,43,
      229,50, 239,67, 252,58, 277,88, 255,73, 252,67, 246,77,
      240,76, 250,90, 225,68, 222,58, 215,56, 208,38, 206,54,
      211,66, 200,58, 191,73, 192,60, 176,80, 181,64, 163,87,
      153,77, 146,91, 145,85,
    ]);
    cut(const Color(0xffffe0a4), const [
      181,54, 191,54, 207,24, 194,55, 188,57, 183,62, 184,57,
      171,71,
    ]);
    cut(sea, const [
      96,150, 129,117, 166,114, 188,96, 205,89, 217,96, 240,108,
      259,104, 294,123, 340,122, 372,104, 386,107, 418,119, 463,111,
      531,152, 531,160, 96,160,
    ]);
    cut(const Color(0xff81a384), const [
      150,138, 196,98, 205,89, 199,112, 222,99, 214,119,
    ]);
    cut(blue, const [
      0,114, 95,92, 130,105, 150,126, 180,120, 199,122, 239,131,
      269,130, 317,151, 359,138, 380,138, 456,110, 508,130, 600,107,
      600,164, 0,164,
    ]);
    // dart format on
  }

  void lake() {
    const rect = Rect.fromLTWH(0, 151, 600, 89);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xff9ad4b9), Color(0xff298b92), Color(0xff125c6a)],
        ).createShader(rect),
    );
    for (var i = 0; i < 95; i++) {
      final x = 138 + random.nextDouble() * 340;
      final y = 151 + random.nextDouble() * 89;
      final w = random.nextDouble() * 24;
      cut(i.isOdd ? const Color(0x8879dfca) : const Color(0x99319793), [
        x - w,
        y,
        x + w,
        y - .6,
        x + w / 3,
        y + 1.3,
      ]);
    }
    for (var i = 0; i < 29; i++) {
      final x = 270 + (random.nextDouble() - .5) * 58 - i * .8;
      final y = 151 + 3.0 * i;
      final w = 3 + random.nextDouble() * (34 - i);
      cut(i.isOdd ? snow : const Color(0xffffd888), [
        x - w,
        y,
        x + w,
        y - 1,
        x + w * .7,
        y + 1.1,
        x - w * .4,
        y + 1.2,
      ]);
    }
    // A little sail at the bend in the water.
    // dart format off
    cut(snow, const [
      326,155, 326,181, 306,181,
    ]);
    cut(sun, const [
      329,163, 338,181, 329,181,
    ]);
    cut(deep, const [
      304,183, 341,183, 334,188, 312,188,
    ]);
    cut(const Color(0x9953bdb3), const [
      306,190, 337,190, 315,199,
    ]);
    cut(snow, const [
      310,189, 365,187, 344,189,
    ]);
    // dart format on
  }

  void spruce(double x, double y, double h, Color tone) {
    final path = Path()..moveTo(x, y - h);
    final w = h * .21;
    for (final sign in [1, -1]) {
      final side = w * sign;
      path.lineTo(x + side * .41, y - h * .64);
      path.lineTo(x + side * .18, y - h * .68);
      path.lineTo(x + side * .71, y - h * .42);
      path.lineTo(x + side * .36, y - h * .48);
      path.lineTo(x + side, y - h * .14);
      path.lineTo(x + side * .08, y - h * .24);
      path.lineTo(x + side * .08, y);
      path.lineTo(x, y);
      path.close();
      path.moveTo(x, y - h);
    }
    fill(path, tone);
  }

  void forest(Color tone, List<double> ridge, double height) {
    cut(tone, ridge);
    for (var i = 0; i < ridge.length - 4; i += 2) {
      final x = ridge[i], y = ridge[i + 1];
      final dx = ridge[i + 2] - x;
      final dy = ridge[i + 3] - y;
      for (var step = 0.0; step < dx; step += height * .15) {
        spruce(
          x + step,
          y + step / dx * dy + height * .14,
          (.3 + random.nextDouble() * .7) * height,
          tone,
        );
      }
    }
  }

  void hills() {
    forest(shadow, [
      0,
      101,
      39,
      103,
      114,
      126,
      150,
      129,
      211,
      148,
      259,
      155,
      180,
      158,
      0,
      158,
    ], 12);
    forest(shadow, [
      362,
      156,
      421,
      140,
      445,
      134,
      504,
      128,
      600,
      76,
      600,
      160,
      441,
      159,
    ], 11);
    forest(pine, [
      0,
      105,
      73,
      125,
      124,
      145,
      163,
      161,
      205,
      172,
      226,
      176,
      99,
      178,
      0,
      179,
    ], 21);
    forest(pine, [
      369,
      177,
      428,
      160,
      475,
      149,
      531,
      125,
      600,
      106,
      600,
      179,
      423,
      179,
    ], 20);
    // dart format off
    cut(const Color(0xff6a986d), const [
      0,126, 112,166, 191,187, 234,198, 75,195, 0,167,
    ]);
    cut(const Color(0xff6a986d), const [
      365,215, 412,187, 481,179, 600,139, 600,240, 336,240,
    ]);
    cut(sun, const [
      390,194, 449,178, 500,165, 458,180,
    ]);
    cut(sun, const [
      114,167, 168,177, 231,197, 173,184,
    ]);
    // dart format on
    forest(deep, [
      0,
      137,
      62,
      165,
      104,
      181,
      143,
      190,
      184,
      199,
      210,
      203,
      87,
      212,
      0,
      217,
    ], 28);
    forest(deep, [
      315,
      240,
      384,
      213,
      433,
      197,
      495,
      184,
      543,
      168,
      600,
      151,
      600,
      240,
      315,
      240,
    ], 31);
    for (final (x, y, h) in [
      (0.0, 198.0, 138.0),
      (30.0, 211.0, 137.0),
      (55.0, 211.0, 100.0),
      (76.0, 229.0, 92.0),
      (116.0, 219.0, 51.0),
      (466.0, 222.0, 56.0),
      (499.0, 211.0, 77.0),
      (536.0, 232.0, 133.0),
      (563.0, 180.0, 107.0),
      (590.0, 208.0, 174.0),
    ]) {
      spruce(x, y, h, deep);
    }
    // dart format off
    cut(deep, const [
      0,186, 97,202, 183,228, 226,240, 0,240,
    ]);
    // dart format on
    for (final mirror in [false, true]) {
      canvas.save();
      if (mirror) {
        canvas.translate(600, 0);
        canvas.scale(-1, 1);
      }
      for (var i = 0; i < 27; i++) {
        final x = random.nextDouble() * 162;
        final y = 213 + x * .14 + random.nextDouble() * 15;
        final h = random.nextDouble() * 32;
        cut(i % 3 == 0 ? sea : shadow, [
          x,
          244,
          x - 10,
          y - h * .42,
          x + 3,
          235,
          x + 11,
          y - h,
          x + 8,
          244,
        ]);
        if (i % 2 == 0)
          disc(
            i % 4 == 0 ? sun : orange,
            x + 11,
            y - h,
            1 + random.nextDouble() * 2.9,
          );
      }
      canvas.restore();
    }
  }

  void balloon() {
    canvas.save();
    canvas.translate(406, 15);
    // dart format off
    cut(deep, const [
      -11,92, -8,92, -5,108, -7,108,
    ]);
    cut(deep, const [
      11,92, 8,92, 5,108, 7,108,
    ]);
    cut(deep, const [
      -8,106, 8,106, 6,117, -6,117,
    ]);
    cut(const Color(0xffac4826), const [
      -6,108, 0,108, 0,115, -5,115,
    ]);
    // dart format on
    const rust = Color(0xffb13a24);
    const light = Color(0xffff7430);
    // Each narrower panel follows a more vertical meridian.
    for (final (width, color) in [
      (1.0, orange),
      (.83, snow),
      (.61, orange),
      (.255, snow),
    ]) {
      canvas.save();
      canvas.scale(width, 1);
      final panel = Path()
        ..moveTo(-12, 96)
        ..cubicTo(-17, 82, -45, 72, -45, 44)
        ..cubicTo(-45, 18, -26, 0, 0, 0)
        ..cubicTo(26, 0, 45, 18, 45, 44)
        ..cubicTo(45, 72, 17, 82, 12, 96)
        ..close();
      fill(panel, color);
      canvas.clipPath(panel);
      fill(
        Path()
          ..moveTo(0, 0)
          ..cubicTo(30, 8, 40, 44, 21, 68)
          ..lineTo(0, 96)
          ..lineTo(50, 96)
          ..lineTo(50, 0)
          ..close(),
        color == orange ? rust : const Color(0xffedd294),
      );
      if (color == orange) {
        fill(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(-22, 8, -33, 34, -23, 54)
            ..lineTo(-52, 64)
            ..lineTo(-52, 0)
            ..close(),
          light,
        );
      }
      canvas.restore();
    }
    // dart format off
    cut(const Color(0x5082271c), const [
      -43,58, -32,67, -15,72, 6,72, 29,67, 43,57, 36,68,
      17,87, 12,96, -12,96, -18,86, -35,69,
    ]);
    cut(rust, const [
      -14,91, 14,91, 12,98, -12,98,
    ]);
    cut(sun, const [
      -8,105, 8,105, 8,108, -8,108,
    ]);
    // dart format on
    canvas.restore();
  }

  void draw() {
    sky();
    mountains();
    lake();
    hills();
    balloon();
  }
}
