import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Smooth organic wave transition between two museum surfaces.
///
/// Draws a restrained, architectural cubic-bezier wave with an optional
/// translucent secondary ripple and a whisper-thin warm gold crest line.
class HeritageWaveDivider extends StatelessWidget {
  const HeritageWaveDivider({
    super.key,
    required this.topColor,
    required this.bottomColor,
    this.height = 28,
    this.flip = false,
    this.showGoldHairline = true,
    this.showSecondaryRipple = true,
    this.secondaryRippleColor,
  });

  final Color topColor;
  final Color bottomColor;
  final double height;
  final bool flip;
  final bool showGoldHairline;
  final bool showSecondaryRipple;
  final Color? secondaryRippleColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: CustomPaint(
        painter: _HeritageWavePainter(
          topColor: topColor,
          bottomColor: bottomColor,
          flip: flip,
          showGoldHairline: showGoldHairline,
          showSecondaryRipple: showSecondaryRipple,
          secondaryRippleColor: secondaryRippleColor,
        ),
      ),
    );
  }
}

class _HeritageWavePainter extends CustomPainter {
  const _HeritageWavePainter({
    required this.topColor,
    required this.bottomColor,
    required this.flip,
    required this.showGoldHairline,
    required this.showSecondaryRipple,
    required this.secondaryRippleColor,
  });

  final Color topColor;
  final Color bottomColor;
  final bool flip;
  final bool showGoldHairline;
  final bool showSecondaryRipple;
  final Color? secondaryRippleColor;

  Path _primaryWavePath(Size size, {double yOffset = 0, double amplitudeScale = 1}) {
    final w = size.width;
    final h = size.height;
    final mid = h * 0.56 + yOffset;
    final amp = h * 0.34 * amplitudeScale;

    final path = Path();
    if (!flip) {
      path.moveTo(0, mid + amp * 0.25);
      path.cubicTo(
        w * 0.28,
        mid - amp,
        w * 0.66,
        mid + amp * 0.95,
        w,
        mid - amp * 0.35,
      );
    } else {
      path.moveTo(0, mid - amp * 0.35);
      path.cubicTo(
        w * 0.34,
        mid + amp * 0.95,
        w * 0.72,
        mid - amp,
        w,
        mid + amp * 0.25,
      );
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    if (topColor.a > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = topColor,
      );
    }

    if (showSecondaryRipple) {
      final rippleStroke = _primaryWavePath(
        size,
        yOffset: -size.height * 0.12,
        amplitudeScale: 0.78,
      );
      final rippleFill = Path.from(rippleStroke)
        ..lineTo(size.width, size.height + 1)
        ..lineTo(0, size.height + 1)
        ..close();

      canvas.drawPath(
        rippleFill,
        Paint()
          ..color = secondaryRippleColor ??
              AppColors.mutedGold.withValues(alpha: 0.11)
          ..style = PaintingStyle.fill,
      );
    }

    final crestPath = _primaryWavePath(size);
    final bottomFill = Path.from(crestPath)
      ..lineTo(size.width, size.height + 1)
      ..lineTo(0, size.height + 1)
      ..close();

    canvas.drawPath(
      bottomFill,
      Paint()
        ..color = bottomColor
        ..style = PaintingStyle.fill,
    );

    if (showGoldHairline) {
      final goldPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            AppColors.mutedGold.withValues(alpha: 0.08),
            AppColors.mutedGold.withValues(alpha: 0.45),
            AppColors.mutedGold.withValues(alpha: 0.14),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(Offset.zero & size)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..isAntiAlias = true;
      canvas.drawPath(crestPath, goldPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _HeritageWavePainter oldDelegate) =>
      oldDelegate.topColor != topColor ||
      oldDelegate.bottomColor != bottomColor ||
      oldDelegate.flip != flip ||
      oldDelegate.showGoldHairline != showGoldHairline ||
      oldDelegate.showSecondaryRipple != showSecondaryRipple ||
      oldDelegate.secondaryRippleColor != secondaryRippleColor;
}

/// Whisper-subtle architectural ripple arcs painted in the background of
/// warm limestone sections to evoke fine museum stationery and ceramic glazes.
class HeritageContourBackdrop extends StatelessWidget {
  const HeritageContourBackdrop({
    super.key,
    this.color = AppColors.mutedGold,
    this.opacity = 0.08,
  });

  final Color color;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _HeritageContourPainter(
          color: color.withValues(alpha: opacity),
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _HeritageContourPainter extends CustomPainter {
  const _HeritageContourPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..isAntiAlias = true;

    // Gentle concentric gallery arcs radiating from the upper-right corner.
    final origin = Offset(size.width * 1.04, -size.height * 0.06);
    for (var i = 0; i < 4; i++) {
      final radius = 92.0 + (i * 38.0);
      canvas.drawCircle(origin, radius, paint);
    }

    // Soft sweeping baseline wave near the lower-left to balance composition.
    final subtleArc = Path()
      ..moveTo(-20, size.height * 0.88)
      ..cubicTo(
        size.width * 0.25,
        size.height * 0.78,
        size.width * 0.58,
        size.height * 0.96,
        size.width * 0.86,
        size.height * 0.86,
      );
    canvas.drawPath(subtleArc, paint);
  }

  @override
  bool shouldRepaint(covariant _HeritageContourPainter oldDelegate) =>
      oldDelegate.color != color;
}
