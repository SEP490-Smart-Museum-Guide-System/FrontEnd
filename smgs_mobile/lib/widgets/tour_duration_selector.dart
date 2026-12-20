import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/localization/app_localizations.dart';
import 'museum_ui.dart';

class TourDurationSelector extends StatelessWidget {
  const TourDurationSelector({
    super.key,
    required this.minutes,
    required this.onChanged,
    this.enabled = true,
    this.requiredField = true,
    this.title,
    this.presets = const [15, 30, 45, 60, 90, 120],
    this.minMinutes = 5,
    this.maxMinutes = 240,
    this.embedded = false,
    this.stepNumber,
  });

  /// When true, the controls render flat (no inner card/shadow) so the
  /// selector can sit inside a parent card.
  final bool embedded;

  /// Optional inline step number badge shown directly beside the header title
  /// so controls below still use 100% of the card width.
  final int? stepNumber;

  final int minutes;
  final ValueChanged<int> onChanged;
  final bool enabled;
  final bool requiredField;
  final String? title;
  final List<int> presets;
  final int minMinutes;
  final int maxMinutes;

  String _formatDurationLabel(int value, bool isEn) {
    if (value < 60) {
      return isEn ? '$value min' : '$value phút';
    }
    final h = value ~/ 60;
    final m = value % 60;
    if (m == 0) {
      return isEn ? '$h hr' : '$h giờ';
    }
    return isEn ? '${h}h ${m}m' : '${h}g ${m}p';
  }

  String _formatPaceHint(int value, bool isEn) {
    if (value <= 25) {
      return isEn ? 'Quick visit · ~2–3 stops' : 'Tham quan nhanh · ~2–3 trạm';
    }
    if (value <= 50) {
      return isEn ? 'Compact route · ~3–5 stops' : 'Lộ trình gọn · ~3–5 trạm';
    }
    if (value <= 85) {
      return isEn ? 'Standard · ~5–7 stops' : 'Tiêu chuẩn · ~5–7 trạm';
    }
    return isEn ? 'In-depth · ~8+ stops' : 'Chuyên sâu · ~8+ trạm';
  }

  Future<void> _openCustomInputDialog(BuildContext context, AppLocalizations l10n) async {
    if (!enabled) return;
    HapticFeedback.selectionClick();
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _CustomDurationDialog(
        initialMinutes: minutes,
        minMinutes: minMinutes,
        maxMinutes: maxMinutes,
        isEn: l10n.isEn,
      ),
    );
    if (result != null) {
      onChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final clamped = minutes.clamp(minMinutes, maxMinutes);
    const sliderMin = 15.0;
    const sliderMax = 180.0;
    final sliderValue = clamped.toDouble().clamp(sliderMin, sliderMax);
    final headerTitle = title ?? (l10n.isEn ? 'Available time' : 'Quỹ thời gian');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (stepNumber != null) ...[
                      Container(
                        width: 20,
                        height: 20,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$stepNumber',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBurgundy,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        headerTitle,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.darkBrown,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  _formatPaceHint(clamped, l10n.isEn),
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 12,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
            Material(
              color: const Color(0xFFFAF3F2),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: AppColors.deepBurgundy.withValues(alpha: 0.18),
                ),
              ),
              child: InkWell(
                onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _formatDurationLabel(clamped, l10n.isEn),
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall.copyWith(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBurgundy,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        Icons.edit_outlined,
                        size: 13.5,
                        color: AppColors.deepBurgundy.withValues(alpha: 0.8),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: embedded ? 6 : 12),
        // Clean unified control: Precision Slider + Quick Segmented Presets
        Container(
          padding: embedded
              ? EdgeInsets.zero
              : const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: embedded
              ? null
              : BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFEAE1D5)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 5,
                  activeTrackColor: AppColors.deepBurgundy,
                  inactiveTrackColor: const Color(0xFFEAE2D6),
                  thumbColor: Colors.white,
                  thumbShape: const _RingSliderThumbShape(
                    enabledThumbRadius: 10.5,
                    ringColor: AppColors.deepBurgundy,
                  ),
                  overlayColor: AppColors.deepBurgundy.withValues(alpha: 0.12),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  trackShape: const RoundedRectSliderTrackShape(),
                ),
                child: Slider(
                  value: sliderValue,
                  min: sliderMin,
                  max: sliderMax,
                  divisions: 33, // 5-minute precision steps (15 → 180)
                  onChanged: enabled
                      ? (v) {
                          final next = (v / 5).round() * 5;
                          if (next != clamped) {
                            HapticFeedback.selectionClick();
                            onChanged(next);
                          }
                        }
                      : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          l10n.isEn ? '15 min' : '15 phút',
                          maxLines: 1,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: AppColors.secondaryText.withValues(alpha: 0.8),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          l10n.isEn ? '3 hrs' : '180 phút',
                          maxLines: 1,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 11,
                            color: AppColors.secondaryText.withValues(alpha: 0.8),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // Recessed Quick Preset Track
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4EFE8),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFEAE2D6)),
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < presets.length; i++) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        child: _buildSegment(
                          value: presets[i],
                          isSelected: clamped == presets[i],
                          isEn: l10n.isEn,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSegment({
    required int value,
    required bool isSelected,
    required bool isEn,
  }) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: isEn ? '$value minutes' : '$value phút',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onChanged(value);
                }
              : null,
          borderRadius: BorderRadius.circular(9),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            curve: const Cubic(0.23, 1, 0.32, 1),
            height: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.deepBurgundy : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: AppColors.deepBurgundy.withValues(alpha: 0.22),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isEn ? '${value}m' : '${value}p',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? Colors.white : AppColors.darkBrown.withValues(alpha: 0.72),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingSliderThumbShape extends SliderComponentShape {
  const _RingSliderThumbShape({
    this.enabledThumbRadius = 10,
    required this.ringColor,
  });

  final double enabledThumbRadius;
  final Color ringColor;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(enabledThumbRadius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    // Soft neutral shadow
    canvas.drawCircle(
      center + const Offset(0, 1.5),
      enabledThumbRadius,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.14)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    // Crisp white core
    canvas.drawCircle(
      center,
      enabledThumbRadius,
      Paint()..color = Colors.white,
    );
    // Clean brand accent ring
    canvas.drawCircle(
      center,
      enabledThumbRadius - 1.5,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4,
    );
  }
}

class _CustomDurationDialog extends StatefulWidget {
  const _CustomDurationDialog({
    required this.initialMinutes,
    required this.minMinutes,
    required this.maxMinutes,
    required this.isEn,
  });

  final int initialMinutes;
  final int minMinutes;
  final int maxMinutes;
  final bool isEn;

  @override
  State<_CustomDurationDialog> createState() => _CustomDurationDialogState();
}

class _CustomDurationDialogState extends State<_CustomDurationDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.initialMinutes}',
  );
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final parsed = int.tryParse(_controller.text.trim());
    if (parsed == null ||
        parsed < widget.minMinutes ||
        parsed > widget.maxMinutes) {
      setState(() {
        _errorText = widget.isEn
            ? 'Enter between ${widget.minMinutes} and ${widget.maxMinutes}'
            : 'Nhập từ ${widget.minMinutes} đến ${widget.maxMinutes} phút';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
      ),
      title: Text(
        widget.isEn ? 'Custom duration' : 'Thời gian tùy chỉnh',
        style: AppTextStyles.cardTitle.copyWith(fontSize: 17),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.isEn
                ? 'Enter your available time (${widget.minMinutes} – ${widget.maxMinutes} minutes).'
                : 'Nhập quỹ thời gian bạn có (${widget.minMinutes} – ${widget.maxMinutes} phút).',
            style: AppTextStyles.caption.copyWith(color: AppColors.secondaryText),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              filled: true,
              fillColor: VisitorColors.surface1,
              suffixText: widget.isEn ? 'mins' : 'phút',
              errorText: _errorText,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(VisitorRadius.md),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(VisitorRadius.md),
                borderSide: const BorderSide(color: AppColors.deepBurgundy, width: 1.5),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            widget.isEn ? 'Cancel' : 'Hủy',
            style: const TextStyle(color: AppColors.secondaryText),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.deepBurgundy,
            foregroundColor: Colors.white,
          ),
          onPressed: _submit,
          child: Text(widget.isEn ? 'Apply' : 'Áp dụng'),
        ),
      ],
    );
  }
}
