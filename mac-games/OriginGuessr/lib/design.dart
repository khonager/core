import 'dart:math' as math;

import 'material.dart';

import 'game.dart';

const pine = Color(0xff103f3d),
    ink = Color(0xff173633),
    muted = Color(0xff536763),
    clay = Color(0xffad421e),
    papaya = Color(0xffed7136),
    gold = Color(0xffffc363),
    mist = Color(0xffe1f1e9),
    cream = Color(0xfff8f4eb),
    paper = Color(0xfffffdf7),
    line = Color(0xffd9dbcc),
    blush = Color(0xfffce4d0);
const heading = TextStyle(
  fontSize: 26,
  fontWeight: FontWeight.w900,
  letterSpacing: -.9,
  height: 1.13,
  color: pine,
);
const body = TextStyle(color: ink, fontSize: 16, height: 1.4);
const detail = TextStyle(
  color: muted,
  fontSize: 14,
  height: 1.4,
  fontWeight: FontWeight.w500,
);
const label = TextStyle(
  color: clay,
  fontWeight: FontWeight.w800,
  fontSize: 12,
  letterSpacing: 1.6,
);
const strong = TextStyle(
  fontSize: 18,
  fontWeight: FontWeight.w800,
  color: ink,
  letterSpacing: -.3,
);
const corners = BorderRadius.all(Radius.circular(20));
const small = BorderRadius.all(Radius.circular(14));
const gap = SizedBox(height: 14);
const space = SizedBox(height: 24);

ThemeData gameTheme() {
  final colors = ColorScheme.fromSeed(seedColor: pine).copyWith(
    primary: pine,
    onPrimary: paper,
    secondary: clay,
    secondaryContainer: mist,
    onSecondaryContainer: pine,
    surface: cream,
    onSurface: ink,
    outline: muted,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: cream,
    splashFactory: InkRipple.splashFactory,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 54),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        shape: const RoundedRectangleBorder(borderRadius: small),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        shape: const RoundedRectangleBorder(borderRadius: small),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: paper,
      border: OutlineInputBorder(borderRadius: small),
      enabledBorder: OutlineInputBorder(
        borderRadius: small,
        borderSide: BorderSide(color: muted),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: cream,
      scrolledUnderElevation: 0,
      foregroundColor: pine,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: pine,
        fontSize: 21,
        fontWeight: FontWeight.w800,
      ),
    ),
    dividerTheme: const DividerThemeData(color: line),
    dialogTheme: const DialogThemeData(backgroundColor: paper),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: paper,
      indicatorColor: mist,
      iconTheme: WidgetStateProperty.all(const IconThemeData(color: pine)),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pine),
      ),
    ),
  );
}

class PageBody extends StatelessWidget {
  final List<Widget> children;
  final ScrollController? controller;
  const PageBody(this.children, {super.key, this.controller});
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: SingleChildScrollView(
          controller: controller,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(19, 8, 19, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}

class Panel extends StatelessWidget {
  final Widget child;
  final Color color;
  final VoidCallback? tap;
  final double padding;
  const Panel(
    this.child, {
    super.key,
    this.color = paper,
    this.tap,
    this.padding = 18,
  });
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: corners,
      side: BorderSide(color: color == paper ? line : color),
    ),
    child: InkWell(
      onTap: tap,
      child: Padding(padding: EdgeInsets.all(padding), child: child),
    ),
  );
}

class RouteTile extends StatelessWidget {
  final String title, subtitle;
  final IconData icon;
  final VoidCallback onTap;
  final bool orange;
  const RouteTile(
    this.title,
    this.subtitle,
    this.icon,
    this.onTap, {
    super.key,
    this.orange = false,
  });
  @override
  Widget build(BuildContext context) => Panel(
    padding: 13,
    tap: onTap,
    Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: small,
            color: orange ? blush : mist,
          ),
          child: Icon(icon, color: orange ? clay : pine, size: 26),
        ),
        const SizedBox(width: 13),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: strong),
              Text(subtitle, style: detail),
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded, color: muted),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

void notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class CountryField extends StatefulWidget {
  final Atlas atlas;
  final TextEditingController input;
  final ValueChanged<Place>? submit;
  final String title;
  const CountryField(
    this.atlas,
    this.input, {
    super.key,
    this.submit,
    this.title = 'Country',
  });
  @override
  State<CountryField> createState() => _FieldState();
}

class _FieldState extends State<CountryField> {
  bool open = false;
  String? error;
  void check() {
    final place = widget.atlas.resolve(widget.input.text);
    if (place == null) {
      setState(() => error = 'Choose a country from the list.');
      return;
    }
    widget.submit?.call(place);
  }

  @override
  Widget build(BuildContext context) {
    final list = open
        ? widget.atlas.search(widget.input.text)
        : const <Place>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: widget.input,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {
            open = true;
            error = null;
          }),
          scrollPadding: const EdgeInsets.only(bottom: 145),
          onSubmitted: (_) => check(),
          decoration: InputDecoration(
            labelText: widget.title,
            prefixIcon: const Icon(Icons.search_rounded),
            errorText: error,
          ),
        ),
        if (list.isNotEmpty)
          Wrap(
            spacing: 8,
            children: [
              for (final p in list)
                ActionChip(
                  backgroundColor: paper,
                  label: Text(p.name),
                  onPressed: () {
                    widget.input.text = p.name;
                    setState(() {
                      open = false;
                      error = null;
                    });
                    FocusScope.of(context).unfocus();
                  },
                ),
            ],
          ),
        if (widget.submit != null) ...[
          gap,
          FilledButton(onPressed: check, child: const Text('Lock in guess')),
        ],
      ],
    );
  }
}

class OutlineView extends StatelessWidget {
  final Place place;
  const OutlineView(this.place, {super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Simplified country outline, north up. Use a hint for text clues.',
    child: CustomPaint(
      size: const Size(double.infinity, 164),
      painter: _OutlinePainter(place),
    ),
  );
}

class _OutlinePainter extends CustomPainter {
  final Place place;
  _OutlinePainter(this.place);
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = paper.withValues(alpha: .09)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final path = Path();
    for (final ring in place.paths) {
      path.moveTo(ring[0].toDouble(), ring[1].toDouble());
      for (int i = 2; i < ring.length; i += 2) {
        path.lineTo(ring[i].toDouble(), ring[i + 1].toDouble());
      }
      path.close();
    }
    final bounds = path.getBounds();
    final scale = math.min(
      (size.width - 36) / bounds.width,
      (size.height - 14) / bounds.height,
    );
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-bounds.center.dx, -bounds.center.dy);
    canvas.drawPath(path, Paint()..color = gold);
    canvas.drawPath(
      path,
      Paint()
        ..color = paper
        ..strokeWidth = 1.5 / scale
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OutlinePainter old) => old.place != place;
}
