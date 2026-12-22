import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const _buttonSize = Size(64, 48);
const forest = Color(0xff145745);
const ink = Color(0xff193d34);
const cream = Color(0xfffaf8f1);
const mint = Color(0xffe3f2e8);
const line = Color(0xffdce4db);
const apricot = Color(0xffffbc62);
const muted = Color(0xff546961);

ThemeData diaryTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: forest).copyWith(
    primary: forest,
    onPrimary: Colors.white,
    primaryContainer: mint,
    onPrimaryContainer: ink,
    surface: Colors.white,
    onSurface: ink,
    onSurfaceVariant: muted,
    surfaceContainerLow: const Color(0xffedf4eb),
    outlineVariant: line,
  );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamilyFallback: const ['DiaryHangul'],
  );
  final type = base.textTheme;
  const corners = BorderRadius.all(Radius.circular(15));
  const button = RoundedRectangleBorder(borderRadius: corners);
  return base.copyWith(
    scaffoldBackgroundColor: cream,
    textTheme: type.copyWith(
      headlineSmall: type.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -.9,
      ),
      titleLarge: type.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -.6,
      ),
      titleMedium: type.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.35,
      ),
      labelLarge: type.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    ),
    appBarTheme: const AppBarThemeData(
      backgroundColor: cream,
      foregroundColor: ink,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamilyFallback: ['DiaryHangul'],
        fontSize: 20,
        fontWeight: FontWeight.w800,
        letterSpacing: -.7,
        color: ink,
      ),
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(22)),
        side: BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: corners),
      enabledBorder: OutlineInputBorder(
        borderRadius: corners,
        borderSide: BorderSide(color: Color(0xffb8cbbf)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: corners,
        borderSide: BorderSide(color: forest, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: button,
        minimumSize: _buttonSize,
        textStyle: type.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: 16,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: button,
        minimumSize: _buttonSize,
        side: const BorderSide(color: Color(0xffadc6b5)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: ink,
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: const DividerThemeData(color: line),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: mint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: forest, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleLarge),
        ),
      ],
    ),
  );
}

class MealArt extends StatelessWidget {
  const MealArt(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _MealPainter());
}

// An overhead rice bowl, with toppings clipped to the inner rim.
class _MealPainter extends CustomPainter {
  const _MealPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final c = canvas;
    c.scale(size.width / 240);
    final paint = Paint();
    void disk(double x, double y, double r, Color color) =>
        c.drawCircle(Offset(x, y), r, paint..color = color);
    void stroke(
      double x,
      double y,
      double a,
      double b,
      double width,
      Color color,
    ) => c.drawLine(
      Offset(x, y),
      Offset(a, b),
      paint
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    const ivory = Color(0xfffff8df),
        rice = Color(0xfff6e2b2),
        green = Color(0xff519455);
    c.save();
    c.translate(109, 126);
    c.rotate(-.27);
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-89, -89, 178, 178),
        const Radius.circular(19),
      ),
      paint..color = const Color(0xffeb9860),
    );
    for (int i = -3; i <= 3; i++) {
      final t = i * 22.0;
      stroke(t, -86, t, 86, 4, const Color(0x44fff9df));
      stroke(-86, t, 86, t, 4, const Color(0x44fff9df));
    }
    c.restore();
    disk(114, 128, 91, const Color(0x360e3329));
    disk(109, 118, 91, ivory);
    disk(109, 118, 84, const Color(0xffd4bd90));
    disk(109, 118, 81, rice);
    c.save();
    c.clipPath(Path()..addOval(const Rect.fromLTWH(28, 37, 162, 162)));
    final rng = math.Random(42);
    for (int i = 0; i < 210; i++) {
      final x = rng.nextDouble() * 160 + 28, y = rng.nextDouble() * 160 + 37;
      stroke(x, y, x + 3, y - 2, 3, ivory);
    }
    for (int i = 0; i < 13; i++) {
      final x = rng.nextDouble() * 60 + 44, y = rng.nextDouble() * 52 + 56;
      disk(x, y, 17, green);
      disk(x - 3, y - 4, 11, const Color(0xff78b65e));
      stroke(x - 5, y + 6, x + 4, y - 7, 2, const Color(0xffc7da7b));
    }
    for (int i = 0; i < 11; i++) {
      final x = 106 + i * 7.5;
      stroke(
        x,
        43 + i % 3 * 5,
        x + 23,
        97 + i % 4 * 4,
        9,
        const Color(0xffdb602a),
      );
      stroke(
        x,
        43 + i % 3 * 5,
        x + 21,
        96 + i % 4 * 4,
        5,
        const Color(0xffff9743),
      );
    }
    for (int i = 0; i < 8; i++) {
      final x = 30 + i % 3 * 22.0, y = 135 + i ~/ 3 * 21.0;
      disk(x, y, 15, forest);
      disk(x, y, 12, const Color(0xffa9cb67));
      disk(x, y, 7, const Color(0xffd9df85));
    }
    for (int i = 0; i < 3; i++) {
      final x = 144 + i * 19.0, y = 165 - i * 15.0;
      disk(x, y, 20, const Color(0xffbf4332));
      disk(x, y, 17, const Color(0xfff26442));
      disk(x - 4, y - 5, 6, const Color(0xffffa565));
      disk(x + 6, y + 4, 5, apricot);
    }
    c.restore();
    disk(111, 121, 41, const Color(0x22663219));
    disk(100, 111, 32, Colors.white);
    disk(128, 117, 25, Colors.white);
    disk(107, 135, 29, Colors.white);
    disk(110, 118, 22, const Color(0xffee8e17));
    disk(110, 116, 21, const Color(0xffffbb29));
    disk(104, 109, 5, const Color(0xffffe491));
    for (int i = 0; i < 11; i++) {
      final x = 83 + rng.nextDouble() * 55, y = 78 + rng.nextDouble() * 80;
      if ((x - 110) * (x - 110) + (y - 118) * (y - 118) > 540)
        stroke(x, y, x + 2, y + 1, 2.5, ink);
    }
    for (final dx in [0.0, 11.0]) {
      stroke(220 + dx, 31, 177 + dx, 217, 6, const Color(0xff6b392b));
      stroke(220 + dx, 31, 214 + dx, 58, 6, apricot);
    }
  }

  @override
  bool shouldRepaint(_MealPainter old) => false;
}
