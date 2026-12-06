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
      return isEn ? '$value mins' : '$value phút';
    }
    final h = value ~/ 60;
    final m = value % 60;
    if (m == 0) {
      return isEn ? '$h hr ($value mins)' : '$h giờ ($value phút)';
    }
    return isEn ? '${h}h ${m}m ($value mins)' : '${h}g ${m}p ($value phút)';
  }

  String _paceHint(int value, bool isEn) {
    if (value <= 20) {
      return isEn
          ? 'Express pace · 1–2 iconic highlights'
          : 'Nhịp nhanh · Phù hợp 1–2 điểm nhấn nổi bật';
    }
    if (value <= 50) {
      return isEn
          ? 'Balanced pace · 3–5 curated exhibits'
          : 'Nhịp vừa phải · Khám phá 3–5 hiện vật chọn lọc';
    }
    if (value <= 100) {
      return isEn
          ? 'Immersive tour · Stories & galleries in depth'
          : 'Trải nghiệm trọn vẹn · Đi sâu câu chuyện & trưng bày';
    }
    return isEn
        ? 'Deep dive · Multi-gallery exploration'
        : 'Khám phá chuyên sâu · Toàn cảnh nhiều phòng trưng bày';
  }

  Future<void> _openCustomInputDialog(BuildContext context, AppLocalizations l10n) async {
    if (!enabled) return;
    final controller = TextEditingController(text: '$minutes');
    String? errorText;

    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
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
                  l10n.isEn ? 'Custom Duration' : 'Nhập thời gian tùy chỉnh',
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
                l10n.isEn
                    ? 'Enter your available time ($minMinutes – $maxMinutes minutes).'
                    : 'Nhập quỹ thời gian bạn có ($minMinutes – $maxMinutes phút).',
                style: AppTextStyles.caption.copyWith(color: AppColors.secondaryText),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  suffixText: l10n.isEn ? 'mins' : 'phút',
                  errorText: errorText,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(VisitorRadius.md),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(VisitorRadius.md),
                    borderSide: const BorderSide(color: AppColors.deepBurgundy, width: 1.5),
                  ),
                ),
                onSubmitted: (_) {
                  final parsed = int.tryParse(controller.text.trim());
                  if (parsed == null || parsed < minMinutes || parsed > maxMinutes) {
                    setDialogState(() {
                      errorText = l10n.isEn
                          ? 'Enter between $minMinutes and $maxMinutes'
                          : 'Nhập từ $minMinutes đến $maxMinutes phút';
                    });
                    return;
                  }
                  Navigator.of(ctx).pop(parsed);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                l10n.isEn ? 'Cancel' : 'Hủy',
                style: const TextStyle(color: AppColors.secondaryText),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.deepBurgundy,
                foregroundColor: AppColors.antiqueIvory,
              ),
              onPressed: () {
                final parsed = int.tryParse(controller.text.trim());
                if (parsed == null || parsed < minMinutes || parsed > maxMinutes) {
                  setDialogState(() {
                    errorText = l10n.isEn
                        ? 'Enter between $minMinutes and $maxMinutes'
                        : 'Nhập từ $minMinutes đến $maxMinutes phút';
                  });
                  return;
                }
                Navigator.of(ctx).pop(parsed);
              },
              child: Text(l10n.isEn ? 'Apply' : 'Áp dụng'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (result != null) {
      onChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final clamped = minutes.clamp(minMinutes, maxMinutes);
    final isCustom = !presets.contains(clamped);
    final headerTitle = title ?? (l10n.isEn ? 'Available Time' : 'Thời gian tham quan');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text.rich(
                TextSpan(
                  text: headerTitle,
                  style: AppTextStyles.cardTitle,
                  children: requiredField
                      ? const [
                          TextSpan(
                            text: ' *',
                            style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                          ),
                        ]
                      : const [],
                ),
              ),
              InkWell(
                onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
                borderRadius: BorderRadius.circular(VisitorRadius.full),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(VisitorRadius.full),
                    border: Border.all(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          _formatDurationLabel(clamped, l10n.isEn),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.deepBurgundy,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.edit_outlined,
                        size: 13,
                        color: AppColors.deepBurgundy,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
          decoration: BoxDecoration(
            color: VisitorColors.surface1,
            borderRadius: BorderRadius.circular(VisitorRadius.xl),
            border: Border.all(
              color: AppColors.mutedGold.withValues(alpha: 0.4),
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.deepBurgundy.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  ...presets.map((v) {
                    final isSelected = clamped == v;
                    return InkWell(
                      onTap: enabled ? () => onChanged(v) : null,
                      borderRadius: BorderRadius.circular(VisitorRadius.full),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: BoxDecoration(
                          color: isSelected ? AppColors.deepBurgundy : VisitorColors.surface2,
                          borderRadius: BorderRadius.circular(VisitorRadius.full),
                          border: Border.all(
                            color: isSelected
                                ? AppColors.deepBurgundy
                                : AppColors.mutedGold.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          l10n.isEn ? '$v min' : '$v phút',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: isSelected ? AppColors.antiqueIvory : AppColors.darkBrown,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    );
                  }),
                  InkWell(
                    onTap: enabled ? () => _openCustomInputDialog(context, l10n) : null,
                    borderRadius: BorderRadius.circular(VisitorRadius.full),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: isCustom ? AppColors.deepBurgundy : Colors.white,
                        borderRadius: BorderRadius.circular(VisitorRadius.full),
                        border: Border.all(
                          color: isCustom
                              ? AppColors.deepBurgundy
                              : AppColors.deepBurgundy.withValues(alpha: 0.38),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.tune_rounded,
                            size: 13,
                            color: isCustom ? AppColors.antiqueIvory : AppColors.deepBurgundy,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              isCustom
                                  ? (l10n.isEn ? '$clamped min' : '$clamped phút')
                                  : (l10n.isEn ? 'Custom' : 'Tùy chỉnh'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: isCustom ? AppColors.antiqueIvory : AppColors.deepBurgundy,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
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
              Row(
                children: [
                  _StepperButton(
                    icon: Icons.remove_rounded,
                    enabled: enabled && clamped > minMinutes,
                    onTap: () => onChanged((clamped - 5).clamp(minMinutes, maxMinutes)),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: AppColors.deepBurgundy,
                        inactiveTrackColor: AppColors.mutedGold.withValues(alpha: 0.28),
                        thumbColor: AppColors.deepBurgundy,
                        overlayColor: AppColors.deepBurgundy.withValues(alpha: 0.14),
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                      ),
                      child: Slider(
                        padding: EdgeInsets.zero,
                        value: clamped.toDouble(),
                        min: minMinutes.toDouble(),
                        max: maxMinutes.toDouble(),
                        divisions: (maxMinutes - minMinutes) ~/ 5,
                        onChanged: enabled ? (val) => onChanged(val.round()) : null,
                      ),
                    ),
                  ),
                  _StepperButton(
                    icon: Icons.add_rounded,
                    enabled: enabled && clamped < maxMinutes,
                    onTap: () => onChanged((clamped + 5).clamp(minMinutes, maxMinutes)),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: 13,
                      color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _paceHint(clamped, l10n.isEn),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.secondaryText,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: enabled ? VisitorColors.surface2 : VisitorColors.surface2.withValues(alpha: 0.45),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: enabled ? onTap : null,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.mutedGold.withValues(alpha: enabled ? 0.5 : 0.2),
            ),
          ),
          child: Icon(
            icon,
            size: 17,
            color: enabled ? AppColors.deepBurgundy : AppColors.secondaryText.withValues(alpha: 0.4),
          ),
        ),
      ),
    );
  }
}
