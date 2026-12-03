import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/localization/app_localizations.dart';
import '../widgets/museum_ui.dart';

class VisitorHandbookSheet extends StatefulWidget {
  const VisitorHandbookSheet({super.key});

  /// Mở Sổ tay Di sản dạng BottomSheet đồng bộ với thiết kế Soft Geometry Heritage.
  static Future<void> show(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      constraints: const BoxConstraints(maxWidth: 600),
      builder: (_) => const VisitorHandbookSheet(),
    );
  }

  @override
  State<VisitorHandbookSheet> createState() => _VisitorHandbookSheetState();
}

class _VisitorHandbookSheetState extends State<VisitorHandbookSheet> {
  int _tab = 0;
  bool _copiedHotline = false;

  @override
  Widget build(BuildContext context) {
    final isEn = context.l10n.isEn;
    final media = MediaQuery.of(context);
    final sheetHeight = (media.size.height * 0.86).clamp(360.0, 760.0);

    return Material(
      color: VisitorColors.pageBackground,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: VisitorRadius.sheetTop,
      ),
      child: SizedBox(
        height: sheetHeight,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 6),
              child: Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: VisitorColors.gold.withValues(alpha: 0.45),
                    borderRadius: VisitorRadius.borderFull,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: VisitorColors.surfaceBrand,
                      borderRadius: VisitorRadius.borderSm,
                      border: Border.all(color: VisitorColors.border),
                    ),
                    child: const Icon(
                      Icons.menu_book_outlined,
                      color: VisitorColors.burgundy,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Eyebrow(
                          isEn ? 'HERITAGE FIELD GUIDE' : 'CẨM NANG DI SẢN',
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isEn ? 'Visitor Handbook' : 'Sổ tay khách tham quan',
                          style: AppTextStyles.titleMedium.copyWith(
                            fontSize: 20,
                            color: VisitorColors.text,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: isEn ? 'Close' : 'Đóng',
                    icon: const Icon(Icons.close_rounded),
                    color: VisitorColors.secondaryText,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: VisitorColors.surface2,
                  borderRadius: VisitorRadius.borderFull,
                ),
                child: Row(
                  children: [
                    _SegmentTab(
                      label: isEn ? 'Digital Guide' : 'Trải nghiệm số',
                      selected: _tab == 0,
                      onTap: () => setState(() => _tab = 0),
                    ),
                    _SegmentTab(
                      label: isEn ? 'Etiquette & Help' : 'Nội quy & Hỗ trợ',
                      selected: _tab == 1,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(color: VisitorColors.border, height: 1),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  16,
                  20,
                  24 + media.viewPadding.bottom,
                ),
                children: _tab == 0
                    ? _buildExperienceGuide(isEn)
                    : _buildEtiquetteAndHelp(isEn),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildExperienceGuide(bool isEn) {
    final steps = [
      (
        index: '01',
        icon: Icons.qr_code_scanner_rounded,
        title: isEn ? 'Scan QR or AI Vision' : 'Quét QR & Nhận diện AI',
        body: isEn
            ? 'Point the camera at a display plaque QR or photograph an exhibit to open curated stories, archival photos, and 3D details.'
            : 'Hướng camera vào mã QR cạnh tủ kính hoặc chụp ảnh hiện vật để mở hồ sơ khảo cổ, thư viện ảnh và mô hình 3D.',
      ),
      (
        index: '02',
        icon: Icons.headphones_outlined,
        title: isEn ? 'Curated Audio & 3D Inspection' : 'Thuyết minh Âm thanh & 3D',
        body: isEn
            ? 'Plug in personal earphones for museum-approved narration (0.75x–1.25x speed) and rotate or zoom interactive 3D models.'
            : 'Sử dụng tai nghe cá nhân để nghe thuyết minh chuẩn Giám tuyển (tùy chỉnh tốc độ 0.75x–1.25x) và xoay phóng to hiện vật 3D.',
      ),
      (
        index: '03',
        icon: Icons.route_outlined,
        title: isEn ? 'Indoor Map & Guided Journeys' : 'Bản đồ trong nhà & Hành trình',
        body: isEn
            ? 'Pick a route tailored to your interests and time, then follow step-by-step indoor directions between museum galleries.'
            : 'Chọn tuyến tham quan gợi ý theo sở thích, thời gian và theo dõi chỉ đường trong nhà từng chặng tới hiện vật kế tiếp.',
      ),
      (
        index: '04',
        icon: Icons.quiz_outlined,
        title: isEn ? 'Grounded AI Q&A & Daily Quiz' : 'Hỏi đáp AI & Thử thách Quiz',
        body: isEn
            ? 'Ask questions grounded strictly in verified museum records and complete daily quizzes to earn points for your Heritage Passport.'
            : 'Trao đổi với trợ lý AI bám sát tư liệu đã duyệt và hoàn thành Quiz hằng ngày để tích điểm vào Sổ tay Di sản cá nhân.',
      ),
    ];

    return [
      Text(
        isEn
            ? 'Four calm steps to explore the museum with your digital companion.'
            : 'Bốn bước tinh gọn giúp bạn chủ động khám phá bảo tàng cùng trợ lý số.',
        style: const TextStyle(
          fontFamily: AppTextStyles.sansFamily,
          fontSize: 13.5,
          height: 1.5,
          color: VisitorColors.secondaryText,
        ),
      ),
      const SizedBox(height: 14),
      for (final step in steps) ...[
        _EditorialStepCard(
          number: step.index,
          icon: step.icon,
          title: step.title,
          body: step.body,
        ),
        const SizedBox(height: 12),
      ],
      const SizedBox(height: 4),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: VisitorColors.surfaceBrand,
          borderRadius: VisitorRadius.borderLg,
          border: Border.all(color: VisitorColors.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.confirmation_number_outlined,
                size: 18,
                color: VisitorColors.burgundy,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isEn
                    ? 'Admission tickets grant entry and free exhibits; Digital Passes or Group Keys unlock Premium audio, AI Q&A, 3D models, and quizzes.'
                    : 'Vé vào cổng hỗ trợ qua cửa và xem hiện vật miễn phí; Gói dịch vụ số hoặc Mã nhóm mở khóa đầy đủ thuyết minh AI, âm thanh, 3D và Quiz.',
                style: const TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 12.5,
                  height: 1.45,
                  color: VisitorColors.text,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildEtiquetteAndHelp(bool isEn) {
    return [
      _SectionHeading(
        icon: Icons.shield_outlined,
        title: isEn
            ? '1. Museum Etiquette & Preservation'
            : '1. Văn hóa & Quy định tham quan',
      ),
      const SizedBox(height: 10),
      _EditorialInfoCard(
        icon: Icons.pan_tool_outlined,
        title: isEn ? 'Do Not Touch Exhibits' : 'Không chạm tay vào hiện vật',
        body: isEn
            ? 'Keep at least 0.5m from display cases and pedestals to protect delicate materials from moisture and wear.'
            : 'Giữ khoảng cách tối thiểu 0.5m với tủ trưng bày. Mồ hôi và tác động vật lý có thể làm hư hại bề mặt cổ vật.',
      ),
      const SizedBox(height: 10),
      _EditorialInfoCard(
        icon: Icons.flash_off_rounded,
        title: isEn ? 'Turn Off Camera Flash' : 'Tắt đèn Flash khi chụp ảnh',
        body: isEn
            ? 'Souvenir photography is welcome in permitted galleries with flash disabled to preserve pigments and textiles.'
            : 'Được phép chụp ảnh lưu niệm tại khu vực cho phép nhưng vui lòng tắt đèn Flash để bảo tồn chất liệu và sắc màu cổ vật.',
      ),
      const SizedBox(height: 10),
      _EditorialInfoCard(
        icon: Icons.volume_mute_rounded,
        title: isEn ? 'Keep Voices Low' : 'Giữ không gian yên tĩnh',
        body: isEn
            ? 'Switch phones to silent mode, use earphones for audio guides, and speak softly out of respect for fellow guests.'
            : 'Vui lòng chuyển điện thoại sang chế độ rung, dùng tai nghe khi nghe thuyết minh và trao đổi vừa đủ nghe.',
      ),
      const SizedBox(height: 22),
      _SectionHeading(
        icon: Icons.support_agent_rounded,
        title: isEn
            ? '2. Facilities & On-Site Assistance'
            : '2. Tiện ích & Trợ giúp tại chỗ',
      ),
      const SizedBox(height: 10),
      _EditorialInfoCard(
        icon: Icons.luggage_outlined,
        title: isEn ? 'Complimentary Lockers' : 'Tủ gửi đồ miễn phí',
        body: isEn
            ? 'Free storage for backpacks and bulky items is available at the Ground Floor reception desk.'
            : 'Quầy giữ ba lô, hành lý cồng kềnh miễn phí bố trí tại sảnh đón tiếp Tầng 1 (liên hệ Lễ tân để nhận thẻ tủ).',
      ),
      const SizedBox(height: 10),
      _EditorialInfoCard(
        icon: Icons.accessible_rounded,
        title: isEn ? 'Accessibility Support' : 'Hỗ trợ tiếp cận & xe lăn',
        body: isEn
            ? 'Elevators and ramps connect every floor and major gallery; ask any gallery staff if you need wheelchair assistance.'
            : 'Bảo tàng bố trí thang máy và đường dốc hỗ trợ xe lăn tiếp cận mọi tầng trưng bày chính.',
      ),
      const SizedBox(height: 10),
      _EditorialInfoCard(
        icon: Icons.phone_in_talk_rounded,
        title: isEn ? 'Museum Support Hotline' : 'Đường dây nóng hỗ trợ',
        body: isEn
            ? 'For medical, security, or app assistance inside the museum, call Management Desk: 024.3825.2853.'
            : 'Khi cần hỗ trợ y tế, an ninh hoặc trợ giúp kỹ thuật trong bảo tàng, liên hệ Ban Quản lý: 024.3825.2853.',
        action: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 38),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            foregroundColor: VisitorColors.burgundy,
            side: const BorderSide(color: VisitorColors.border),
            backgroundColor: _copiedHotline
                ? VisitorColors.surfaceBrand
                : VisitorColors.pageBackground,
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
              fontFamily: AppTextStyles.sansFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          icon: Icon(
            _copiedHotline ? Icons.check_rounded : Icons.copy_outlined,
            size: 15,
          ),
          label: Text(
            _copiedHotline
                ? (isEn ? 'Copied 024.3825.2853' : 'Đã sao chép số 024.3825.2853')
                : (isEn ? 'Copy hotline' : 'Sao chép số hỗ trợ'),
          ),
          onPressed: () async {
            setState(() => _copiedHotline = true);
            try {
              await Clipboard.setData(const ClipboardData(text: '02438252853'));
            } catch (_) {}
          },
        ),
      ),
    ];
  }
}

class _SegmentTab extends StatelessWidget {
  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? VisitorColors.pageBackground
                : Colors.transparent,
            borderRadius: VisitorRadius.borderFull,
            border: Border.all(
              color: selected ? VisitorColors.border : Colors.transparent,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected
                    ? VisitorColors.burgundy
                    : VisitorColors.secondaryText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EditorialStepCard extends StatelessWidget {
  const _EditorialStepCard({
    required this.number,
    required this.icon,
    required this.title,
    required this.body,
  });

  final String number;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: VisitorColors.surface1,
        borderRadius: VisitorRadius.borderXl,
        border: Border.all(color: VisitorColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: VisitorColors.surfaceGold,
                  borderRadius: VisitorRadius.borderXs,
                  border: Border.all(
                    color: VisitorColors.gold.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  number,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.serifFamily,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: VisitorColors.burgundy,
                  ),
                ),
              ),
              const Spacer(),
              Icon(icon, size: 18, color: VisitorColors.gold),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: AppTextStyles.titleMedium.copyWith(
              fontSize: 16,
              color: VisitorColors.text,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            body,
            style: const TextStyle(
              fontFamily: AppTextStyles.sansFamily,
              fontSize: 13,
              height: 1.48,
              color: VisitorColors.secondaryText,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: VisitorColors.burgundy),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: AppTextStyles.titleMedium.copyWith(
              fontSize: 16,
              color: VisitorColors.burgundy,
            ),
          ),
        ),
      ],
    );
  }
}

class _EditorialInfoCard extends StatelessWidget {
  const _EditorialInfoCard({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: VisitorColors.surface1,
        borderRadius: VisitorRadius.borderLg,
        border: Border.all(color: VisitorColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: VisitorColors.surface2,
              borderRadius: VisitorRadius.borderSm,
            ),
            child: Icon(icon, size: 20, color: VisitorColors.burgundy),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: VisitorColors.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 13,
                    height: 1.45,
                    color: VisitorColors.secondaryText,
                  ),
                ),
                if (action != null) ...[
                  const SizedBox(height: 10),
                  action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
