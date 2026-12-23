import 'package:flutter/material.dart';
import '../core/localization/app_localizations.dart';
import 'museum_ui.dart';

enum TourWithdrawnDialogAction {
  openLatest,
  browseOthers,
  dismiss,
}

/// Shows a polished museum-styled popup when a visitor's active visit or saved
/// route has been withdrawn by the museum, with a direct CTA to switch to the
/// latest updated tour version when available.
Future<TourWithdrawnDialogAction?> showTourWithdrawnDialog(
  BuildContext context, {
  required AppLocalizations l10n,
  required bool hasLatestPublicTour,
  bool isFromActiveVisit = false,
  String? latestTourTitle,
  String? customReason,
}) {
  final isEn = l10n.isEn;
  final cleanLatestTitle = (latestTourTitle ?? '').trim();
  final cleanReason = (customReason ?? '').trim();

  final String title;
  final String message;
  if (hasLatestPublicTour) {
    title = isEn
        ? (isFromActiveVisit ? 'Tour Has Been Updated' : 'Updated Tour Available')
        : (isFromActiveVisit
            ? 'Hành trình đã được cập nhật'
            : 'Hành trình đã có bản cập nhật mới');
    message = isEn
        ? (isFromActiveVisit
            ? 'The museum has withdrawn the route you were following to update its itinerary. Switch to the latest version to continue exploring.'
            : 'This saved route was withdrawn by the museum and replaced with an updated itinerary. Would you like to switch to the latest version?')
        : (isFromActiveVisit
            ? 'Bảo tàng vừa thu hồi phiên bản hành trình bạn đang tham quan để cập nhật nội dung mới. Bạn có thể chuyển sang bản mới nhất ngay bây giờ.'
            : 'Bản hành trình bạn đã lưu trước đây vừa được bảo tàng thu hồi và thay bằng bản mới đã chỉnh sửa. Bạn có muốn chuyển sang bản mới nhất không?');
  } else {
    title = isEn
        ? (isFromActiveVisit ? 'Tour Has Been Withdrawn' : 'Tour No Longer Available')
        : (isFromActiveVisit
            ? 'Hành trình đã được thu hồi'
            : 'Hành trình hiện không còn khả dụng');
    message = isEn
        ? (isFromActiveVisit
            ? 'The museum has withdrawn this tour, so your current visit was stopped. You can pick another available tour (your pass remains valid).'
            : 'This saved route has been withdrawn by the museum and is currently unavailable. Please explore another museum tour.')
        : (isFromActiveVisit
            ? 'Bảo tàng vừa thu hồi hành trình bạn đang tham quan nên lượt đi này đã được tạm dừng. Bạn có thể chọn một hành trình khác (vé của bạn vẫn còn nguyên hiệu lực).'
            : 'Hành trình bạn đã lưu hiện đã được bảo tàng thu hồi và tạm thời không còn khả dụng. Bạn vui lòng chọn một hành trình khác của bảo tàng.');
  }

  return showDialog<TourWithdrawnDialogAction>(
    context: context,
    barrierDismissible: true,
    builder: (dialogCtx) {
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: hasLatestPublicTour
                            ? const [Color(0xFFFDF3E7), Color(0xFFF6E3CE)]
                            : const [Color(0xFFFEF2F2), Color(0xFFFEE2E2)],
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: hasLatestPublicTour
                            ? const Color(0xFFE6C8A2)
                            : const Color(0xFFFECACA),
                      ),
                    ),
                    child: Icon(
                      hasLatestPublicTour
                          ? Icons.update_rounded
                          : Icons.history_toggle_off_rounded,
                      size: 24,
                      color: hasLatestPublicTour
                          ? AppColors.deepBurgundy
                          : const Color(0xFFB91C1C),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.cardTitle.copyWith(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.darkBrown,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(
                    fontSize: 13.5,
                    color: AppColors.secondaryText,
                    height: 1.45,
                  ),
                ),
                if (cleanLatestTitle.isNotEmpty && hasLatestPublicTour) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF5EE),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE8DAC9)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.route_rounded,
                            size: 16,
                            color: AppColors.deepBurgundy,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEn ? 'LATEST VERSION' : 'BẢN CẬP NHẬT MỚI NHẤT',
                                style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: AppColors.deepBurgundy,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                cleanLatestTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.darkBrown,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (cleanReason.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Text(
                      cleanReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.deepBurgundy,
                    foregroundColor: AppColors.antiqueIvory,
                    elevation: 0,
                    minimumSize: const Size(double.infinity, 46),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: () => Navigator.of(dialogCtx).pop(
                    hasLatestPublicTour
                        ? TourWithdrawnDialogAction.openLatest
                        : TourWithdrawnDialogAction.browseOthers,
                  ),
                  icon: Icon(
                    hasLatestPublicTour
                        ? Icons.update_rounded
                        : Icons.explore_outlined,
                    size: 18,
                  ),
                  label: Text(
                    hasLatestPublicTour
                        ? (isEn
                            ? 'Switch to Latest Version'
                            : 'Chuyển sang bản mới nhất')
                        : (isEn
                            ? 'Browse Other Tours'
                            : 'Khám phá hành trình khác'),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.secondaryText,
                    minimumSize: const Size(double.infinity, 40),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.of(dialogCtx).pop(
                    TourWithdrawnDialogAction.dismiss,
                  ),
                  child: Text(
                    isEn ? 'Close' : 'Đóng',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
