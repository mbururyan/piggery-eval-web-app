import 'package:flutter/material.dart';

/// Piggery Evaluator web palette: Ranch Evaluator's layout language,
/// turned light, with FCL red where RE uses green.
///
/// Brand red/redDark/redTint are the SAME values as the phone app; when
/// marketing sends the real hex, change it in BOTH apps.
///
/// The one rule that matters: brand red is NEVER a status colour. It marks
/// "you are here" (active nav item), actions (buttons) and identity (role
/// pill). Problems are [alert] (burnt orange) and always carry a word.
class AppColors {
  AppColors._();

  // ── Brand ────────────────────────────────────────────────────────────────
  static const red = Color(0xFFC8102E); // placeholder until FCL's hex
  static const redDark = Color(0xFF9E0B23);
  static const redTint = Color(0xFFFCEBEE);
  static const redBorder = Color(0xFFE8B4BE); // outline of the role pill

  // ── Surfaces ─────────────────────────────────────────────────────────────
  static const white = Color(0xFFFFFFFF); // sidebar, cards
  static const page = Color(0xFFF6F4F1); // warm off-white behind cards
  static const line = Color(0xFFE6E1DB); // card borders, dividers
  static const inputFill = Color(0xFFFAF8F6);
  static const inputBorder = Color(0xFFDCD6CF);

  // ── Text ─────────────────────────────────────────────────────────────────
  static const ink = Color(0xFF1E1E1E);
  static const inkSoft = Color(0xFF4A4A4A); // form labels, nav text
  static const muted = Color(0xFF6B6B6B); // subtitles, captions
  static const faint = Color(0xFF9A948D); // section labels, placeholders

  // ── Status: tint (fill) + border + text, as on RE's number cards ────────
  static const green = Color(0xFF1F7A3D);
  static const greenTint = Color(0xFFEFF7F1);
  static const greenBorder = Color(0xFFA9D3B5);

  static const amber = Color(0xFFD98A12);
  static const amberText = Color(0xFF8A560A);
  static const amberTint = Color(0xFFFDF3E2);
  static const amberBorder = Color(0xFFE9C88C);

  static const alert = Color(0xFFC2410C);
  static const alertTint = Color(0xFFFDEEE6);
  static const alertBorder = Color(0xFFF0B998);
}

// Font family names, as declared in pubspec.yaml.
const kSans = 'IBMPlexSans';
const kMono = 'IBMPlexMono';
const kCondensed = 'IBMPlexSansCondensed';

/// The handful of text styles that give the RE look. Use these instead of
/// writing font sizes on each screen, so every page title, card title and
/// eyebrow label stays identical across the app.
class AppText {
  AppText._();

  /// "Overview" at the top of each page.
  static const pageTitle = TextStyle(
    fontFamily: kCondensed,
    fontSize: 30,
    height: 1.1,
    fontWeight: FontWeight.w600,
    color: AppColors.ink,
  );

  /// The line under the page title ("Pig procurement · department-wide").
  static const pageSubtitle = TextStyle(fontSize: 15, color: AppColors.muted);

  /// "Visits by EO" at the top of a card.
  static const cardTitle = TextStyle(
    fontFamily: kCondensed,
    fontSize: 20,
    fontWeight: FontWeight.w600,
    color: AppColors.ink,
  );

  /// The muted sentence under a card title.
  static const cardSubtitle =
      TextStyle(fontSize: 14.5, height: 1.45, color: AppColors.muted);

  /// Small spaced-out mono label: "TOTAL PIGS", "ADMIN", "Records".
  /// Callers pass the case they want; RE uses capitals on cards and pills
  /// but mixed case for sidebar headings.
  static const eyebrow = TextStyle(
    fontFamily: kMono,
    fontSize: 12,
    letterSpacing: 1.8,
    color: AppColors.muted,
  );

  /// Big numbers on cards (mono, so columns of digits line up).
  static const bigNumber = TextStyle(
    fontFamily: kMono,
    fontSize: 32,
    fontWeight: FontWeight.w500,
    color: AppColors.ink,
  );
}

ThemeData buildAppTheme() {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );

  // Spelled out by hand, not ColorScheme.fromSeed(): fromSeed shifts the
  // red to a "tonal" shade, and the brand red must come out exact.
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: AppColors.red,
    onPrimary: AppColors.white,
    primaryContainer: AppColors.redTint,
    onPrimaryContainer: AppColors.redDark,
    secondary: AppColors.ink,
    onSecondary: AppColors.white,
    error: AppColors.alert,
    onError: AppColors.white,
    surface: AppColors.white,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.muted,
    outline: AppColors.inputBorder,
    outlineVariant: AppColors.line,
  );

  return ThemeData(
    useMaterial3: true,
    fontFamily: kSans,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.page,
    dividerTheme: const DividerThemeData(
        color: AppColors.line, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.inputFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: const TextStyle(color: AppColors.faint, fontSize: 15.5),
      errorStyle: const TextStyle(color: AppColors.alert, fontSize: 12.5),
      enabledBorder: border(AppColors.inputBorder),
      disabledBorder: border(AppColors.line),
      focusedBorder: border(AppColors.red, 1.5),
      errorBorder: border(AppColors.alert),
      focusedErrorBorder: border(AppColors.alert, 1.5),
      suffixIconColor: AppColors.faint,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.red,
        foregroundColor: AppColors.white,
        disabledBackgroundColor: AppColors.red.withValues(alpha: 0.6),
        disabledForegroundColor: AppColors.white,
        elevation: 0,
        // NOT Size.fromHeight like the phone. fromHeight means "at least
        // infinitely wide", fine in a phone's full-width column but a
        // layout crash the moment a button sits in a Row (toolbars,
        // dialogs, Export buttons), and the web is full of those.
        // Full-width buttons stretch via their parent instead.
        minimumSize: const Size(96, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(
            fontFamily: kCondensed, fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.white,
        minimumSize: const Size(64, 44),
        side: const BorderSide(color: AppColors.inputBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontFamily: kSans, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: AppColors.red),
    ),
    checkboxTheme: CheckboxThemeData(
      side: const BorderSide(color: AppColors.inputBorder, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle:
          const TextStyle(fontFamily: kSans, fontSize: 12.5, color: AppColors.white),
      waitDuration: const Duration(milliseconds: 400),
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: AppColors.red),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      width: 440, // a full-width snackbar on a 1920px screen looks broken
    ),
  );
}