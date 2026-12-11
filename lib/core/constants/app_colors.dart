import 'package:flutter/material.dart';

/// All color tokens for the SpotSafe design system.
/// Uses background shifts (not 1px borders) to define section boundaries.
abstract final class AppColors {
  // ── Surfaces ──────────────────────────────────────────────────────────────
  static const Color primaryBackground = Color(0xFF00132E);
  static const Color containerBackground = Color(0xFF001B3C);
  static const Color containerHighest = Color(0xFF1A355B);
  static const Color dividerSubtle = Color(0xFF0A2040);

  // ── Brand ─────────────────────────────────────────────────────────────────
  static const Color primaryBlue = Color(0xFF002045);
  static const Color primaryLight = Color(0xFFAEC7F5);

  // ── Status colors ─────────────────────────────────────────────────────────
  static const Color safeGreen = Color(0xFF4EDEA3);
  static const Color dangerRed = Color(0xFFFFB2B7);
  static const Color riskyAmber = Color(0xFFFFB300);

  // ── Text ──────────────────────────────────────────────────────────────────
  static const Color textPrimary = Color(0xFFD6E3FF);
  static const Color textSecondary = Color(0xFF7B9CC4);
  static const Color textOnDark = Color(0xFF00132E);

  // ── Glass / translucency ──────────────────────────────────────────────────
  static const Color glassOverlay = Color(0x1AFFFFFF);   // 10% white
  static const Color glassBorder = Color(0x33FFFFFF);    // 20% white shimmer

  // ── Gradients ─────────────────────────────────────────────────────────────
  static const List<Color> primaryGradient = [
    Color(0xFF4EDEA3),
    Color(0xFF26C6DA),
  ];

  static const List<Color> dangerGradient = [
    Color(0xFFFFB2B7),
    Color(0xFFFF6B81),
  ];

  // ── Score color helper ────────────────────────────────────────────────────
  /// A green/amber/red band for a bare score. Never the headline: an average
  /// can hide the one finding that matters, so every screen colours what it
  /// shows from the verdict (VerdictCopy.color) and draws a score without a
  /// verdict in a neutral tone. The band words that used to go with it
  /// ("Safe", "Risky", "Dangerous") were removed for the same reason.
  static Color scoreColor(int score) {
    if (score > 70) return safeGreen;
    if (score > 40) return riskyAmber;
    return dangerRed;
  }
}
