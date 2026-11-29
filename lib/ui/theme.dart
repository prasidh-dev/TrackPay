import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/app_colors.dart';

/// One look for the whole app: calm surfaces, one strong accent, money in bold numerals.
class AppTheme {
  static const seed = Color(0xFF0E9F6E); // emerald

  static ThemeData build(Brightness b) {
    final dark = b == Brightness.dark;
    final cs = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: b,
      surface: dark ? const Color(0xFF0F1513) : const Color(0xFFF6F8F7),
    ).copyWith(
      surfaceContainerLowest: dark ? const Color(0xFF0B100F) : Colors.white,
      surfaceContainerLow: dark ? const Color(0xFF161D1B) : Colors.white,
      surfaceContainer: dark ? const Color(0xFF1B2321) : const Color(0xFFEEF2F0),
      surfaceContainerHigh: dark ? const Color(0xFF222B29) : const Color(0xFFE6ECE9),
    );
    final text = GoogleFonts.manropeTextTheme(ThemeData(brightness: b).textTheme);

    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      brightness: b,
      textTheme: text,
      scaffoldBackgroundColor: cs.surface,
      extensions: [
        dark
            ? const AppColors(income: Color(0xFF34D399), expense: Color(0xFFFB7185), muted: Color(0xFF94A3B8))
            : const AppColors(income: Color(0xFF059669), expense: Color(0xFFE11D48), muted: Color(0xFF64748B)),
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: cs.onSurface),
      ),
      cardTheme: CardThemeData(
        color: cs.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: dark ? .25 : .45)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: cs.surfaceContainer,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: cs.primary, width: 1.4),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: BorderSide.none,
        backgroundColor: cs.surfaceContainer,
        selectedColor: cs.primaryContainer,
        labelStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        showCheckmark: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 54),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        extendedTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cs.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
      dividerTheme: DividerThemeData(color: cs.outlineVariant.withValues(alpha: .35), space: 1),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
      }),
    );
  }
}
