import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../constants/app_colors.dart';

/// Animated circular progress widget that displays a security score (0–100).
///
/// The score is supporting detail, never the answer, so the widget does not
/// pick a colour from the number. A screen that has a verdict passes its
/// colour ([color]), so the ring cannot look green beside "not secure".
/// Without one the arc is neutral: a green, amber or red band would turn an
/// average — an example in onboarding, a history mean — into a verdict
/// nobody measured.
class ScoreCircleWidget extends StatefulWidget {
  const ScoreCircleWidget({
    super.key,
    required this.score,
    this.size = 160,
    this.strokeWidth = 12.0,
    this.animate = true,
    this.color,
  });

  final int score;

  /// The arc colour: the verdict's, where the screen has one, so a high
  /// average over a critical finding is not drawn green. Null draws the arc
  /// in a neutral tone.
  final Color? color;
  final double size;
  final double strokeWidth;
  final bool animate;

  @override
  State<ScoreCircleWidget> createState() => _ScoreCircleWidgetState();
}

class _ScoreCircleWidgetState extends State<ScoreCircleWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    if (widget.animate) _controller.forward();
  }

  @override
  void didUpdateWidget(ScoreCircleWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.score != widget.score) {
      _controller.reset();
      if (widget.animate) _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, _) => CustomPaint(
          size: Size(widget.size, widget.size),
          painter: _ScoreCirclePainter(
            score: widget.score,
            strokeWidth: widget.strokeWidth,
            progress: _animation.value,
            color: widget.color ?? AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ScoreCirclePainter extends CustomPainter {
  const _ScoreCirclePainter({
    required this.score,
    required this.strokeWidth,
    required this.progress,
    required this.color,
  });

  final int score;
  final double strokeWidth;
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width - strokeWidth) / 2;
    const startAngle = -math.pi / 2;
    final sweepAngle = 2 * math.pi * (score / 100) * progress;

    // Background track
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      0,
      2 * math.pi,
      false,
      Paint()
        ..color = AppColors.containerHighest
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );

    // Glow shadow beneath progress arc
    if (sweepAngle > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        false,
        Paint()
          ..color = color.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 4
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }

    // Progress arc
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      sweepAngle,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );

    // Score number
    final scoreStr = (score * progress).round().toString();
    final scorePainter = TextPainter(
      text: TextSpan(
        text: scoreStr,
        style: GoogleFonts.manrope(
          fontSize: size.width * 0.22,
          fontWeight: FontWeight.w800,
          color: AppColors.textPrimary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scorePainter.paint(
      canvas,
      center - Offset(scorePainter.width / 2, scorePainter.height / 2 + 8),
    );

    // "/100" sub-label
    final subPainter = TextPainter(
      text: TextSpan(
        text: '/100',
        style: GoogleFonts.inter(
          fontSize: size.width * 0.09,
          fontWeight: FontWeight.w400,
          color: AppColors.textSecondary,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    subPainter.paint(
      canvas,
      center +
          Offset(
            -subPainter.width / 2,
            scorePainter.height / 2 - 4,
          ),
    );
  }

  @override
  bool shouldRepaint(_ScoreCirclePainter old) =>
      old.score != score || old.progress != progress || old.color != color;
}
