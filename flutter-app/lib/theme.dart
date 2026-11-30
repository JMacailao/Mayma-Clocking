// AvilonX look: bright blue header, orange main buttons, light-blue info boxes
// (the same colours as the website's blue theme).
import 'package:material_ui/material_ui.dart';

class AvColors {
  static const blue = Color(0xFF0A5BD3);
  static const blueDeep = Color(0xFF063A8C);
  static const blueLight = Color(0xFFEAF3FF);
  static const blueLine = Color(0xFFCFE0F7);
  static const ground = Color(0xFFF3F8FF);
  static const ink = Color(0xFF0F1F3D);
  static const muted = Color(0xFF55657A);
  static const line = Color(0xFFDFE8F5);
  static const orange = Color(0xFFFF8A00);
  static const orangeDeep = Color(0xFFFF5E1A);
  static const ok = Color(0xFF166534);
  static const okBg = Color(0xFFE8F8EE);
  static const warn = Color(0xFF8A5A00);
  static const warnBg = Color(0xFFFFF6E0);
  static const bad = Color(0xFFA61B1B);
  static const badBg = Color(0xFFFDECEC);
}

const headerGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF0A4FC4), Color(0xFF1673EA), Color(0xFF4FA3FF)],
);
const orangeGradient = LinearGradient(colors: [AvColors.orange, AvColors.orangeDeep]);

ThemeData avilonxTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AvColors.blue, primary: AvColors.blue, surface: Colors.white);
  OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: c));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: AvColors.ground,
    fontFamily: null,
    textTheme: const TextTheme(
      titleLarge: TextStyle(fontWeight: FontWeight.w800, color: AvColors.ink),
      titleMedium: TextStyle(fontWeight: FontWeight.w700, color: AvColors.ink),
      bodyMedium: TextStyle(color: AvColors.ink),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: Color(0xFFE3ECF8))),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: border(const Color(0xFFD3E0F2)),
      enabledBorder: border(const Color(0xFFD3E0F2)),
      focusedBorder: border(AvColors.blue),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AvColors.blue,
        minimumSize: const Size(48, 50),
        side: const BorderSide(color: AvColors.blueLine, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AvColors.blue, textStyle: const TextStyle(fontWeight: FontWeight.w700))),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: AvColors.blueLight,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontSize: 12,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
            color: s.contains(WidgetState.selected) ? AvColors.blue : AvColors.muted,
          )),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? AvColors.blue : AvColors.muted)),
    ),
  );
}
