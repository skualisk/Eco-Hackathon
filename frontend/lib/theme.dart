import 'package:flutter/material.dart';

// Shared LeakWatch palette — aligned with the login screen.
const background = Color(0xFFF3F1EA);
const surface = Color(0xFFFFFFFF);
const surfaceHigh = Color(0xFFFAFAF8);
const outline = Color(0xFFD9DEE5);
const muted = Color(0xFF667085);
const accent = Color(0xFF17649A);
const red = Color(0xFFB42318);
const amber = Color(0xFFB54708);
const green = Color(0xFF067647);
const paper = Color(0xFFF3F1EA);
const ink = Color(0xFF101725);

final appTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.light,
  scaffoldBackgroundColor: background,
  colorScheme: ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.light,
  ).copyWith(
    primary: const Color(0xFF103B63),
    onPrimary: Colors.white,
    surface: surface,
    onSurface: ink,
    secondary: accent,
    error: red,
  ),
  textTheme: ThemeData.light().textTheme.apply(
    bodyColor: ink,
    displayColor: ink,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: background,
    foregroundColor: ink,
    elevation: 0,
    centerTitle: false,
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: surface,
    indicatorColor: accent.withAlpha(24),
    labelTextStyle: WidgetStateProperty.all(
      const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    ),
  ),
  cardTheme: CardThemeData(
    color: surface,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: outline),
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: surfaceHigh,
    hintStyle: const TextStyle(color: muted),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: outline),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(9),
      borderSide: const BorderSide(color: accent, width: 1.4),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFF103B63),
      foregroundColor: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
    ),
  ),
);
