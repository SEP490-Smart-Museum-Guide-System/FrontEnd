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
  });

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
    final isCustom = !presets.contains(clamped);
    final headerTitle = title ?? (l10n.isEn ? 'Available time' : 'Quỹ thời gian');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              headerTitle,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.darkBrown,
              ),
            ),
            InkWell(
              onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 14,
                      color: AppColors.deepBurgundy.withValues(alpha: 0.85),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        isCustom
                            ? (l10n.isEn
                                ? 'Custom: ${_formatDurationLabel(clamped, true)}'
                                : 'Tùy chỉnh: ${_formatDurationLabel(clamped, false)}')
                            : (l10n.isEn ? 'Custom time' : 'Nhập số khác'),
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.deepBurgundy,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Machined Double-Bezel Segmented Track (outer radius 16 -> pad 4 -> inner radius 12)
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFEBE4D8),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFFDFD5C6),
              width: 0.8,
            ),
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
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: const Cubic(0.23, 1, 0.32, 1),
            height: 40,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: isSelected ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: isSelected
                  ? Border.all(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.14),
                      width: 0.8,
                    )
                  : null,
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: const Color(0xFF2B1C18).withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isEn ? '${value}m' : '${value}p',
                style: AppTextStyles.bodySmall.copyWith(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppColors.deepBurgundy : AppColors.secondaryText,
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
