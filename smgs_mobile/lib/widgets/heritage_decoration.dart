import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';

class HeritagePaper extends StatelessWidget {
  const HeritagePaper({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.scaffoldBackground,
    child: CustomPaint(painter: const HeritageEdgePainter(), child: child),
  );
}

class HeritageEdgePainter extends CustomPainter {
  const HeritageEdgePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final corner = math.min(w * .24, 108.0);
    final wine = Paint()..color = const Color(0xff743a38);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(corner, 0)
        ..cubicTo(corner * .8, 12, corner * .27, 4, 0, 17)
        ..close(),
      wine,
    );
    Path wave(double depth) => Path()
      ..moveTo(0, h - depth)
      ..cubicTo(w * .22, h + 2, w * .35, h - depth, w * .52, h - depth * .5)
      ..cubicTo(w * .74, h + 1, w * .87, h - 2, w, h - depth)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(wave(13), Paint()..color = const Color(0xffead8bf));
    canvas.drawPath(wave(8), wine);
  }

  @override
  bool hitTest(Offset position) => false;
  @override
  bool shouldRepaint(HeritageEdgePainter oldDelegate) => false;
}

class HeritageSeal extends StatelessWidget {
  const HeritageSeal({super.key, this.size = 76, this.light = false});
  final double size;
  final bool light;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _SealPainter(light)),
    ),
  );
}

class _SealPainter extends CustomPainter {
  _SealPainter(this.light);
  final bool light;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final r = size.width / 2 - 2;
    final color = light ? AppColors.antiqueIvory : AppColors.deepBurgundy;
    final ink = Paint()
      ..color = color
      ..strokeWidth = 0.85
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(Offset.zero, r, ink);
    canvas.drawCircle(Offset.zero, r - 4, ink);
    canvas.drawCircle(Offset.zero, r * 0.66, ink);
    for (var i = 0; i < 36; i++) {
      final angle = i * math.pi * 2 / 36;
      canvas.drawCircle(
        Offset(math.cos(angle) * (r - 8), math.sin(angle) * (r - 8)),
        0.75,
        Paint()..color = color,
      );
    }
    final star = Path();
    for (var i = 0; i < 24; i++) {
      final angle = i * math.pi / 12;
      final radius = i.isEven ? r * 0.52 : r * 0.24;
      if (i == 0) {
        star.moveTo(math.cos(angle) * radius, math.sin(angle) * radius);
      } else {
        star.lineTo(math.cos(angle) * radius, math.sin(angle) * radius);
      }
    }
    canvas.drawPath(star..close(), Paint()..color = color.withAlpha(190));
    canvas.drawCircle(
      Offset.zero,
      r * 0.14,
      Paint()..color = AppColors.mutedGold,
    );
  }

  @override
  bool shouldRepaint(covariant _SealPainter oldDelegate) =>
      light != oldDelegate.light;
}

class ChapterHeading extends StatelessWidget {
  const ChapterHeading({
    super.key,
    required this.number,
    required this.title,
    this.action,
    this.onTap,
  });
  final String number, title;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 28, bottom: 16),
    child: Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              number,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.deepBurgundy,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: AppTextStyles.sectionTitle.copyWith(
                  color: AppColors.deepBurgundy,
                ),
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: onTap,
                child: Text(
                  action!,
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.deepBurgundy,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Container(width: 36, height: 2, color: AppColors.deepBurgundy),
            const Expanded(child: Divider(height: 1, thickness: 1)),
          ],
        ),
      ],
    ),
  );
}

class MuseumPhoto extends StatelessWidget {
  const MuseumPhoto({
    super.key,
    required this.museumId,
    this.imageUrl,
    this.height = 220,
    this.placeholderColor = AppColors.border,
  });
  final String museumId;
  final String? imageUrl;
  final double height;
  final Color placeholderColor;

  @override
  Widget build(BuildContext context) {
    if (imageUrl == null || imageUrl!.isEmpty) return _buildPlaceholder();
    if (imageUrl!.startsWith('http')) {
      return Image.network(
        imageUrl!,
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => _buildPlaceholder(),
      );
    }
    return Image.asset(
      imageUrl!,
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      alignment: const Alignment(0, 0.35),
      semanticLabel: 'Ảnh bảo tàng',
      errorBuilder: (context, error, stack) => _buildPlaceholder(),
    );
  }

  Widget _buildPlaceholder() => Container(
    height: height,
    color: placeholderColor,
    alignment: Alignment.center,
    child: const Icon(
      Icons.account_balance_outlined,
      size: 48,
      color: AppColors.deepBurgundy,
    ),
  );
}
