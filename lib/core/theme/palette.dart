import 'package:flutter/material.dart';

Color tint(Color c, double opacity) {
  final o = opacity < 0 ? 0.0 : (opacity > 1 ? 1.0 : opacity);
  return c.withAlpha((o * 255).round());
}

class Palette {
  const Palette({
    required this.brightness,
    required this.bg,
    required this.bgTop,
    required this.card,
    required this.cardAlt,
    required this.border,
    required this.text,
    required this.textDim,
    required this.primary,
    required this.success,
    required this.danger,
    required this.warning,
    required this.sideA,
    required this.sideB,
    required this.gold,
  });

  final Brightness brightness;
  final Color bg, bgTop, card, cardAlt, border, text, textDim;
  final Color primary, success, danger, warning, sideA, sideB, gold;

  bool get isDark => brightness == Brightness.dark;

  /// Colour of side [i] (blue, red, green, orange, purple, teal).
  Color sideColor(int i) {
    final list = <Color>[
      sideA,
      sideB,
      success,
      warning,
      const Color(0xFF9B6BFF),
      const Color(0xFF14B8A6),
    ];
    return list[i % list.length];
  }

  static const dark = Palette(
    brightness: Brightness.dark,
    bg: Color(0xFF070E1F),
    bgTop: Color(0xFF12347A),
    card: Color(0xFF111B33),
    cardAlt: Color(0xFF182744),
    border: Color(0xFF22314F),
    text: Color(0xFFF2F5FF),
    textDim: Color(0xFF93A0BE),
    primary: Color(0xFF2F7BFF),
    success: Color(0xFF2ECC71),
    danger: Color(0xFFFF4D5E),
    warning: Color(0xFFFFB020),
    sideA: Color(0xFF2F7BFF),
    sideB: Color(0xFFFF4D5E),
    gold: Color(0xFFFFC53D),
  );

  static const light = Palette(
    brightness: Brightness.light,
    bg: Color(0xFFEFF3FC),
    bgTop: Color(0xFFD6E3FF),
    card: Color(0xFFFFFFFF),
    cardAlt: Color(0xFFF1F5FD),
    border: Color(0xFFDCE4F4),
    text: Color(0xFF0E1A33),
    textDim: Color(0xFF65718F),
    primary: Color(0xFF1F63F0),
    success: Color(0xFF1FA85A),
    danger: Color(0xFFE5384A),
    warning: Color(0xFFE08A00),
    sideA: Color(0xFF1F63F0),
    sideB: Color(0xFFE5384A),
    gold: Color(0xFFE8A800),
  );
}

extension PaletteContext on BuildContext {
  Palette get pal => Theme.of(this).brightness == Brightness.dark
      ? Palette.dark
      : Palette.light;
}

ThemeData buildTheme(Palette p) {
  final base = p.isDark ? const ColorScheme.dark() : const ColorScheme.light();
  final scheme = base.copyWith(
    primary: p.primary,
    onPrimary: Colors.white,
    secondary: p.primary,
    surface: p.card,
    onSurface: p.text,
    error: p.danger,
  );
  final t = ThemeData(
    useMaterial3: true,
    fontFamily: 'Vazirmatn',
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.card,
    dividerColor: p.border,
  );
  return t.copyWith(
    textTheme: t.textTheme.apply(bodyColor: p.text, displayColor: p.text),
  );
}
