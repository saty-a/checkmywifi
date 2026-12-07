// Flutter 3.47 moved CupertinoPageTransitionsBuilder out of the material
// library's exports; it now lives in cupertino/route.dart only.
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';

/// Provides the single dark [ThemeData] for the SpotSafe app.
abstract final class AppTheme {
  static ThemeData dark() {
    final colorScheme = const ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.primaryLight,
      onPrimary: AppColors.primaryBackground,
      primaryContainer: AppColors.primaryBlue,
      onPrimaryContainer: AppColors.primaryLight,
      secondary: AppColors.safeGreen,
      onSecondary: AppColors.textOnDark,
      secondaryContainer: Color(0xFF005238),
      onSecondaryContainer: AppColors.safeGreen,
      tertiary: AppColors.dangerRed,
      onTertiary: AppColors.textOnDark,
      tertiaryContainer: Color(0xFF4B0001),
      onTertiaryContainer: AppColors.dangerRed,
      error: AppColors.dangerRed,
      onError: AppColors.textOnDark,
      surface: AppColors.containerBackground,
      onSurface: AppColors.textPrimary,
      surfaceContainerHighest: AppColors.containerHighest,
      onSurfaceVariant: AppColors.textSecondary,
      outline: AppColors.dividerSubtle,
      outlineVariant: AppColors.dividerSubtle,
    );

    final textTheme = _buildTextTheme();

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: AppColors.primaryBackground,
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: AppColors.containerBackground,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: GoogleFonts.manrope(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: AppColors.textPrimary,
        ),
        iconTheme: const IconThemeData(color: AppColors.textPrimary),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor: AppColors.safeGreen,
        unselectedItemColor: AppColors.textSecondary,
        type: BottomNavigationBarType.fixed,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.dividerSubtle,
        thickness: 1,
        space: 0,
      ),
      iconTheme: const IconThemeData(
        color: AppColors.textSecondary,
        size: 24,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.safeGreen,
          foregroundColor: AppColors.textOnDark,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.dividerSubtle),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.containerBackground,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  static TextTheme _buildTextTheme() {
    // Manrope for display / headline / title
    final manrope = GoogleFonts.manropeTextTheme(ThemeData.dark().textTheme);
    // Inter for body / label
    final inter = GoogleFonts.interTextTheme(ThemeData.dark().textTheme);

    return manrope.copyWith(
      bodyLarge: inter.bodyLarge?.copyWith(color: AppColors.textPrimary),
      bodyMedium: inter.bodyMedium?.copyWith(color: AppColors.textPrimary),
      bodySmall: inter.bodySmall?.copyWith(color: AppColors.textSecondary),
      labelLarge: inter.labelLarge?.copyWith(color: AppColors.textPrimary),
      labelMedium: inter.labelMedium?.copyWith(
        color: AppColors.textSecondary,
        letterSpacing: 0.8,
      ),
      labelSmall: inter.labelSmall?.copyWith(
        color: AppColors.textSecondary,
        letterSpacing: 1.2,
      ),
      displayLarge: manrope.displayLarge?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w800,
        letterSpacing: -2.0,
      ),
      displayMedium: manrope.displayMedium?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.5,
      ),
      headlineLarge: manrope.headlineLarge?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineMedium: manrope.headlineMedium?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: manrope.titleLarge?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      titleMedium: manrope.titleMedium?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}
