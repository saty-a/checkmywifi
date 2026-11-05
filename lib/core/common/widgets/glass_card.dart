import 'dart:ui';

import 'package:flutter/material.dart';

import '../../constants/app_colors.dart';

/// A glassmorphic card using BackdropFilter blur + translucent fill.
///
/// Must be placed over content (inside a Stack or on a gradient background)
/// for the blur effect to be visible.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.borderRadius = 16.0,
    this.blurSigma = 20.0,
    this.backgroundColor,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final double borderRadius;
  final double blurSigma;
  final Color? backgroundColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          decoration: BoxDecoration(
            color: backgroundColor ?? AppColors.glassOverlay,
            borderRadius: BorderRadius.circular(borderRadius),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.glassBorder,
                Colors.transparent,
              ],
              stops: const [0.0, 0.45],
            ),
          ),
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}
