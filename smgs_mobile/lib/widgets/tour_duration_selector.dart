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
    this.stepNumber,
    this.presets = const [15, 30, 45, 60, 90, 120],
    this.minMinutes = 5,
    this.maxMinutes = 240,
  });

  final int minutes;
  final ValueChanged<int> onChanged;
  final bool enabled;
  final bool requiredField;
  final String? title;
  final int? stepNumber;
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
    final headerTitle = title ?? (l10n.isEn ? 'Duration' : 'Thời lượng');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (stepNumber != null) ...[
                  Container(
                    width: 21,
                    height: 21,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.deepBurgundy,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$stepNumber',
                      style: const TextStyle(
                        color: Color(0xFFF9E8C9),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      text: headerTitle,
                      style: AppTextStyles.bodySmall.copyWith(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.darkBrown,
                      ),
                      children: requiredField
                          ? const [
                              TextSpan(
                                text: ' *',
                                style: TextStyle(
                                  color: AppColors.deepBurgundy,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ]
                          : const [],
                    ),
                  ),
                ),
              ],
            ),
            Material(
              color: VisitorColors.surfaceGold,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(VisitorRadius.full),
                side: BorderSide(
                  color: AppColors.mutedGold.withValues(alpha: 0.65),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: AppColors.deepBurgundy,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _formatDurationLabel(clamped, l10n.isEn),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBurgundy,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.edit_outlined,
                        size: 12,
                        color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 11),
        Wrap(
          spacing: 7,
          runSpacing: 8,
          children: [
            ...presets.map((v) {
              final isSelected = clamped == v;
              return Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: enabled ? () => onChanged(v) : null,
                  borderRadius: BorderRadius.circular(VisitorRadius.full),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7.5),
                    decoration: BoxDecoration(
                      gradient: isSelected
                          ? const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF7D3434), AppColors.deepBurgundy],
                            )
                          : null,
                      color: isSelected ? null : Colors.white,
                      borderRadius: BorderRadius.circular(VisitorRadius.full),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.deepBurgundy
                            : AppColors.mutedGold.withValues(alpha: 0.35),
                        width: isSelected ? 1.2 : 1,
                      ),
                      boxShadow: [
                        if (isSelected)
                          BoxShadow(
                            color: AppColors.deepBurgundy.withValues(alpha: 0.25),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          )
                        else
                          BoxShadow(
                            color: AppColors.darkBrown.withValues(alpha: 0.04),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                      ],
                    ),
                    child: Text(
                      l10n.isEn ? '${v}m' : '$v phút',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: isSelected ? Colors.white : AppColors.darkBrown,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ),
              );
            }),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
                borderRadius: BorderRadius.circular(VisitorRadius.full),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                  decoration: BoxDecoration(
                    gradient: isCustom
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF7D3434), AppColors.deepBurgundy],
                          )
                        : null,
                    color: isCustom ? null : VisitorColors.surfaceGold.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(VisitorRadius.full),
                    border: Border.all(
                      color: isCustom
                          ? AppColors.deepBurgundy
                          : AppColors.mutedGold.withValues(alpha: 0.65),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 13.5,
                        color: isCustom ? const Color(0xFFF9E8C9) : AppColors.deepBurgundy,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        isCustom
                            ? (l10n.isEn ? '${clamped}m' : '${clamped}p')
                            : (l10n.isEn ? 'Custom' : 'Tùy chỉnh'),
                        style: AppTextStyles.bodySmall.copyWith(
                          color: isCustom ? Colors.white : AppColors.deepBurgundy,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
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
      backgroundColor: AppColors.antiqueIvory,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
      ),
      title: Row(
        children: [
          const Icon(Icons.schedule_rounded, color: AppColors.deepBurgundy, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.isEn ? 'Custom Duration' : 'Nhập thời gian tùy chỉnh',
              style: AppTextStyles.cardTitle.copyWith(fontSize: 16.5),
            ),
          ),
        ],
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
              fillColor: Colors.white,
              suffixText: widget.isEn ? 'mins' : 'phút',
              errorText: _errorText,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(VisitorRadius.md),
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
            foregroundColor: AppColors.antiqueIvory,
          ),
          onPressed: _submit,
          child: Text(widget.isEn ? 'Apply' : 'Áp dụng'),
        ),
      ],
    );
  }
}
