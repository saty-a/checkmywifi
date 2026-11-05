import 'package:flutter/material.dart';

import '../../constants/app_colors.dart';

/// Full-width or intrinsic-width button with a linear gradient background.
///
/// Used for primary CTAs (Scan Again, Get Started, etc.).
///
/// [onPressed] is nullable on purpose: a null handler renders the button
/// visibly inert instead of swallowing the tap. Handing it an empty closure —
/// which the permission step used to do while the system prompt was up — keeps
/// full opacity and a normal ripple while doing nothing at all.
class GradientButton extends StatelessWidget {
  const GradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.gradientColors = AppColors.primaryGradient,
    this.borderRadius = 12.0,
    this.leadingIcon,
    this.isFullWidth = true,
  });

  final String label;

  /// Null disables the button and dims it — never a no-op closure.
  final VoidCallback? onPressed;
  final List<Color> gradientColors;
  final double borderRadius;
  final Widget? leadingIcon;
  final bool isFullWidth;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    final button = Material(
      color: Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        onTap: onPressed,
        borderRadius: radius,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradientColors,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: radius,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: Row(
              mainAxisSize:
                  isFullWidth ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (leadingIcon != null) ...[
                  leadingIcon!,
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: AppColors.textOnDark,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final sized =
        isFullWidth ? SizedBox(width: double.infinity, child: button) : button;

    // InkWell already ignores a null onTap; the opacity is what makes the
    // disabled state visible rather than a tap that silently does nothing.
    return onPressed == null ? Opacity(opacity: 0.45, child: sized) : sized;
  }
}
