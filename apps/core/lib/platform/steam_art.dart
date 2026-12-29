import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

// Fixed crops from released game captures only. No account files, remote
// downloads, arbitrary assets or reading from a game's writable directory.
class SteamArt {
  static const sizes = {
    'p': (600, 900),
    '': (920, 430),
    '_hero': (1920, 620),
    '_logo': (800, 240),
    '_icon': (256, 256),
  };

  static const _images = {
    // EOS 0.47 forest loading scene, excluding progress and captions.
    'elemental': (
      'steam-forest',
      ui.Rect.fromLTWH(0, 0, 1280, 550),
      0xff12333a,
    ),
    // ShadowStrikeArena 0.5.6 arena, excluding the results panel.
    'shadow-strike-arena': (
      'steam-arena',
      ui.Rect.fromLTWH(1124, 823, 658, 272),
      0xff191627,
    ),
    // One court from the Odd Shift 1.6 Custard showcase.
    'odd-shift': (
      'steam-custard',
      ui.Rect.fromLTWH(151, 886, 676, 219),
      0xff211338,
    ),
    'glowferry': (
      'steam-night',
      ui.Rect.fromLTWH(288, 198, 714, 424),
      0xff181936,
    ),
    'gram': ('gram', null, 0xff232529),
    'riverfold-currents': ('riverfold', null, 0xff032625),
  };

  static bool supports(String project) => _images.containsKey(project);

  static Future<void> render(
    String project,
    String title,
    Iterable<String> slots,
    void Function(String, Uint8List) save,
  ) async {
    final source = _images[project]!;
    final data = await rootBundle.load('assets/icons/${source.$1}.png');
    final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
    try {
      final frame = await codec.getNextFrame();
      try {
        for (final slot in slots) {
          final (w, h) = sizes[slot]!;
          final picture = _draw(
            frame.image,
            source.$2,
            ui.Color(source.$3),
            title,
            slot,
            w.toDouble(),
            h.toDouble(),
          );
          try {
            final image = await picture.toImage(w, h);
            try {
              final png = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              if (png == null) {
                throw StateError('Could not encode Steam artwork.');
              }
              save(slot, Uint8List.sublistView(png));
            } finally {
              image.dispose();
            }
          } finally {
            picture.dispose();
          }
        }
      } finally {
        frame.image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  static ui.Picture _draw(
    ui.Image image,
    ui.Rect? crop,
    ui.Color color,
    String title,
    String slot,
    double width,
    double height,
  ) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final bounds = ui.Rect.fromLTWH(0, 0, width, height);
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    final portrait = slot == 'p',
        hero = slot == '_hero',
        icon = slot == '_icon';
    if (slot != '_logo') {
      canvas.drawColor(color, ui.BlendMode.src);
      if (crop != null) {
        final h =
            height *
            (portrait
                ? .78
                : icon || hero
                ? 1.0
                : .83);
        final scale = (width / h) / (crop.width / crop.height);
        final region = ui.Rect.fromCenter(
          center: crop.center,
          width: scale < 1 ? crop.width * scale : crop.width,
          height: scale > 1 ? crop.height / scale : crop.height,
        );
        canvas.drawImageRect(
          image,
          region,
          ui.Rect.fromLTWH(0, 0, width, h),
          paint,
        );
        if (!icon && !hero) {
          canvas.drawRect(
            bounds,
            ui.Paint()
              ..shader = ui.Gradient.linear(
                ui.Offset(0, h * .64),
                ui.Offset(0, h),
                [color.withAlpha(0), color.withAlpha(235), color],
                const [0, .8, 1],
              ),
          );
        }
      } else {
        final side = icon
            ? width
            : hero
            ? height * .8
            : portrait
            ? width * .64
            : height * .55;
        final center = ui.Offset(
          width * (hero ? .7 : .5),
          height * (icon || hero ? .5 : .34),
        );
        canvas.drawImageRect(
          image,
          ui.Rect.fromLTWH(
            0,
            0,
            image.width.toDouble(),
            image.height.toDouble(),
          ),
          ui.Rect.fromCenter(center: center, width: side, height: side),
          paint,
        );
      }
    }
    if (!hero && !icon) {
      final label = title == 'ShadowStrikeArena'
          ? (portrait ? 'ShadowStrike\nArena' : 'ShadowStrike Arena')
          : portrait
          ? title
                .replaceFirst(' · ', '\n')
                .replaceFirst('Elements of ', 'Elements\nof ')
          : title;
      final builder =
          ui.ParagraphBuilder(ui.ParagraphStyle(textAlign: ui.TextAlign.center))
            ..pushStyle(
              ui.TextStyle(
                fontFamily: 'Noto Sans',
                fontFamilyFallback: const ['DejaVu Sans', 'sans-serif'],
                color: const ui.Color(0xffffffff),
                fontWeight: ui.FontWeight.w800,
                fontSize: portrait
                    ? (label.length > 20
                          ? 52
                          : label.length > 13
                          ? 56
                          : 62)
                    : label.length > 20
                    ? 42
                    : 56,
                shadows: const [
                  ui.Shadow(
                    color: ui.Color(0xcc000000),
                    offset: ui.Offset(0, 3),
                    blurRadius: 8,
                  ),
                ],
              ),
            )
            ..addText(label);
      final paragraph = builder.build()
        ..layout(ui.ParagraphConstraints(width: width * .92));
      canvas.drawParagraph(
        paragraph,
        ui.Offset(
          width * .04,
          slot == '_logo'
              ? (height - paragraph.height) / 2
              : height * .9 - paragraph.height,
        ),
      );
      paragraph.dispose();
    }
    return recorder.endRecording();
  }
}
