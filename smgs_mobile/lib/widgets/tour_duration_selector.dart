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
    final headerTitle = title ?? (l10n.isEn ? 'Available Time' : 'Quỹ thời gian');

    // Group presets into balanced 3-column Swiss grid rows
    final rows = <List<int>>[];
    for (var i = 0; i < presets.length; i += 3) {
      final end = (i + 3).clamp(0, presets.length);
      rows.add(presets.sublist(i, end));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Text(
              headerTitle,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.darkBrown,
              ),
            ),
            Material(
              color: isCustom ? AppColors.deepBurgundy : Colors.white,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          isCustom
                              ? _formatDurationLabel(clamped, l10n.isEn)
                              : (l10n.isEn
                                  ? '${_formatDurationLabel(clamped, true)} · Custom'
                                  : '${_formatDurationLabel(clamped, false)} · Tùy chỉnh'),
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isCustom ? Colors.white : AppColors.deepBurgundy,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.tune_rounded,
                        size: 13,
                        color: isCustom ? const Color(0xFFF3D59B) : AppColors.deepBurgundy,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: 8),
          Row(
            children: [
              for (var c = 0; c < rows[r].length; c++) ...[
                if (c > 0) const SizedBox(width: 8),
                Expanded(
                  child: _buildTimeCell(
                    value: rows[r][c],
                    isSelected: clamped == rows[r][c],
                    isEn: l10n.isEn,
                  ),
                ),
              ],
              for (var fill = rows[r].length; fill < 3; fill++) ...[
                const SizedBox(width: 8),
                const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildTimeCell({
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
          onTap: enabled ? () => onChanged(value) : null,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 46,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: isSelected ? AppColors.deepBurgundy : Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                if (isSelected)
                  BoxShadow(
                    color: AppColors.deepBurgundy.withValues(alpha: 0.24),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  )
                else
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
              ],
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$value',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isSelected ? Colors.white : AppColors.darkBrown,
                      ),
                    ),
                    TextSpan(
                      text: isEn ? ' min' : ' phút',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: isSelected
                            ? const Color(0xFFF2D69E)
                            : AppColors.secondaryText,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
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
        widget.isEn ? 'Custom Duration' : 'Thời gian tùy chỉnh',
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
