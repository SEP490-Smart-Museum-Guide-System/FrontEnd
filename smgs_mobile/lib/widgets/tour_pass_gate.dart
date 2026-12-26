import 'dart:ui';
import 'package:flutter/material.dart';
import '../services/app_preferences.dart';
import '../services/app_services.dart';
import '../services/backend_api.dart';
import '../screens/profile/order_detail_screen.dart';
import '../screens/profile/services_screen.dart';
import 'museum_ui.dart';

class TourPassStatus {
  const TourPassStatus({
    required this.museumId,
    required this.requiresPass,
    this.activePass,
    this.scheduledPass,
    this.lowestPriceProduct,
    this.checkFailed = false,
    this.errorMessage,
  });

  final int museumId;
  final bool requiresPass;
  final Map<String, dynamic>? activePass;
  final Map<String, dynamic>? scheduledPass;
  final Map<String, dynamic>? lowestPriceProduct;
  final bool checkFailed;
  final String? errorMessage;

  bool get hasActivePass => activePass != null;
  bool get isUnlocked => !checkFailed && (!requiresPass || hasActivePass);
}

class TourPassGate {
  static String _formatMoney(dynamic amount, [String currency = 'VND']) {
    if (amount == null) return '';
    final numVal = amount is num ? amount : num.tryParse('$amount');
    if (numVal == null) return '$amount';
    final formatted = numVal.toStringAsFixed(0).replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}.',
    );
    return currency.toUpperCase() == 'VND' ? '$formattedđ' : '$formatted $currency';
  }

  static String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = local.year;
    return '$d/$m/$y';
  }

  static String _formatTimeAndDate(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm · ${_formatDate(dt)}';
  }

  static Future<TourPassStatus> fetchStatus(int museumId) async {
    List<Map<String, dynamic>> products = const [];
    try {
      final rawProducts = await BackendApi.list('commerce/museums/$museumId/products');
      products = rawProducts
          .map((e) => Map<String, dynamic>.from(e))
          .where((p) => p['isActive'] != false)
          .toList();
    } catch (e) {
      // Fail-closed: never silently unlock paid museum tours when network/API fails.
      return TourPassStatus(
        museumId: museumId,
        requiresPass: true,
        checkFailed: true,
        errorMessage: BackendApi.formatErrorMessage(e),
      );
    }

    if (products.isEmpty) {
      return TourPassStatus(museumId: museumId, requiresPass: false);
    }

    Map<String, dynamic>? lowestProduct;
    for (final p in products) {
      final price = p['price'] is num
          ? (p['price'] as num).toDouble()
          : double.tryParse('${p['price']}');
      final curPrice = lowestProduct?['price'] is num
          ? (lowestProduct!['price'] as num).toDouble()
          : double.tryParse('${lowestProduct?['price']}');
      if (lowestProduct == null ||
          (price != null && (curPrice == null || price < curPrice))) {
        lowestProduct = p;
      }
    }

    if (AppServices.auth.user == null) {
      return TourPassStatus(
        museumId: museumId,
        requiresPass: true,
        lowestPriceProduct: lowestProduct,
      );
    }

    try {
      final rawPasses = await BackendApi.list('commerce/passes/me');
      final nowUtc = DateTime.now().toUtc();
      Map<String, dynamic>? activePass;
      Map<String, dynamic>? scheduledPass;

      for (final raw in rawPasses) {
        final p = Map<String, dynamic>.from(raw);
        if ('${p['museumId']}' != '$museumId') continue;
        if (p['isValid'] != true) continue;

        final claimedAt = DateTime.tryParse('${p['claimedAt'] ?? ''}');
        final expiresAt = DateTime.tryParse('${p['expiresAt'] ?? ''}');
        if (expiresAt != null && !expiresAt.toUtc().isAfter(nowUtc)) {
          continue;
        }
        if (claimedAt != null && claimedAt.toUtc().isAfter(nowUtc)) {
          scheduledPass ??= p;
          continue;
        }
        activePass = p;
        break;
      }

      return TourPassStatus(
        museumId: museumId,
        requiresPass: true,
        activePass: activePass,
        scheduledPass: scheduledPass,
        lowestPriceProduct: lowestProduct,
      );
    } catch (e) {
      // Do not falsely claim the visitor has no pass when checking passes/me fails.
      return TourPassStatus(
        museumId: museumId,
        requiresPass: true,
        lowestPriceProduct: lowestProduct,
        checkFailed: true,
        errorMessage: BackendApi.formatErrorMessage(e),
      );
    }
  }

  /// Kiểm tra quyền Gói dịch vụ số trước khi khách sử dụng tính năng Hành trình.
  /// Trả về `true` nếu đã có gói hiệu lực (hoặc vừa mua/nhập mã thành công ngay trong sheet).
  static Future<bool> ensureUnlocked(
    BuildContext context, {
    required int museumId,
    String? museumName,
    VoidCallback? onPassActivated,
  }) async {
    var status = await fetchStatus(museumId);
    while (status.checkFailed) {
      if (!context.mounted) return false;
      final isEn = AppPreferences.instance.language == 'en';
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.antiqueIvory,
          title: Text(
            isEn
                ? 'Could Not Verify Service Pass'
                : 'Không thể kiểm tra Gói dịch vụ số',
            style: AppTextStyles.cardTitle,
          ),
          content: Text(
            status.errorMessage?.trim().isNotEmpty == true
                ? status.errorMessage!
                : (isEn
                    ? 'A connection error occurred while checking your pass. Please try again.'
                    : 'Đã xảy ra lỗi kết nối khi kiểm tra trạng thái gói dịch vụ. Vui lòng thử lại.'),
            style: const TextStyle(color: AppColors.darkBrown, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                isEn ? 'Close' : 'Đóng',
                style: const TextStyle(color: AppColors.secondaryText),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.deepBurgundy,
                foregroundColor: AppColors.antiqueIvory,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(isEn ? 'Retry' : 'Thử lại'),
            ),
          ],
        ),
      );
      if (retry != true || !context.mounted) return false;
      status = await fetchStatus(museumId);
    }
    if (status.isUnlocked) return true;
    if (!context.mounted) return false;

    final isEn = AppPreferences.instance.language == 'en';
    final resolvedMuseumName = (museumName != null && museumName.trim().isNotEmpty)
        ? museumName.trim()
        : AppServices.catalog.museumName('$museumId');

    if (AppServices.auth.user == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.antiqueIvory,
          title: Text(
            isEn ? 'Sign In Required' : 'Yêu cầu đăng nhập',
            style: AppTextStyles.cardTitle,
          ),
          content: Text(
            isEn
                ? 'Please sign in and activate a Digital Service Pass to use museum tours and AI journeys.'
                : 'Vui lòng đăng nhập và mua Gói dịch vụ số để sử dụng tính năng Hành trình tham quan & Tour cá nhân hóa.',
            style: const TextStyle(color: AppColors.darkBrown, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                isEn ? 'Close' : 'Đóng',
                style: const TextStyle(color: AppColors.secondaryText),
              ),
            ),
          ],
        ),
      );
      return false;
    }

    final lowest = status.lowestPriceProduct;
    final priceLabel = lowest != null
        ? _formatMoney(lowest['price'], '${lowest['currency'] ?? 'VND'}')
        : '';
    final scheduledClaimedAt = status.scheduledPass != null
        ? DateTime.tryParse('${status.scheduledPass!['claimedAt'] ?? ''}')
        : null;

    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(VisitorRadius.xxl)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: AppColors.mutedGold.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AppColors.mutedGold.withValues(alpha: 0.6),
                      ),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: AppColors.deepBurgundy,
                      size: 25,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn
                              ? 'Digital Service Pass Required'
                              : 'Cần Gói dịch vụ số để đi Tour',
                          style: AppTextStyles.cardTitle.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.darkBrown,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          resolvedMuseumName,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (priceLabel.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.deepBurgundy.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isEn ? 'From $priceLabel' : 'Từ $priceLabel',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.deepBurgundy,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (scheduledClaimedAt != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E1),
                    borderRadius: BorderRadius.circular(VisitorRadius.lg),
                    border: Border.all(color: const Color(0xFFFFD54F)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.event_available_outlined,
                        size: 18,
                        color: Color(0xFF8D6E63),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isEn
                              ? 'Your purchased pass starts on ${_formatDate(scheduledClaimedAt)}. Activate a pass for today to start a tour now.'
                              : 'Bạn đang có gói đặt trước cho ngày ${_formatDate(scheduledClaimedAt)} (chưa đến ngày hiệu lực). Hãy mua hoặc nhập mã gói cho hôm nay để đi tour ngay.',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.darkBrown,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: VisitorColors.surface1,
                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                  border: Border.all(
                    color: AppColors.mutedGold.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn
                          ? 'Activate a Digital Service Pass for today to unlock:'
                          : 'Kích hoạt Gói dịch vụ số trong ngày hôm nay để sử dụng trọn bộ:',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.darkBrown,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _BenefitRow(
                      text: isEn
                          ? 'Official curated museum tours & QR check-in rewards'
                          : 'Đi theo các tuyến hành trình bảo tàng & tích điểm quét QR',
                    ),
                    const SizedBox(height: 6),
                    _BenefitRow(
                      text: isEn
                          ? 'AI-personalized itinerary tailored to your time & interests'
                          : 'Tạo Tour AI cá nhân hóa theo quỹ thời gian & chủ đề yêu thích',
                    ),
                    const SizedBox(height: 6),
                    _BenefitRow(
                      text: isEn
                          ? 'Premium audio narration, AI Q&A guide & group sharing'
                          : 'Thuyết minh âm thanh AI, hỏi đáp chuyên sâu & chia sẻ mã nhóm',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.deepBurgundy,
                    foregroundColor: AppColors.antiqueIvory,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop('buy'),
                  icon: const Icon(Icons.shopping_bag_outlined, size: 19),
                  label: Text(
                    isEn ? 'Buy Digital Service Pass' : 'Mua Gói dịch vụ số ngay',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.deepBurgundy,
                          side: BorderSide(
                            color: AppColors.deepBurgundy.withValues(alpha: 0.45),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.lg),
                          ),
                        ),
                        onPressed: () => Navigator.of(ctx).pop('redeem'),
                        icon: const Icon(Icons.key_outlined, size: 17),
                        label: Text(
                          isEn ? 'Redeem Key' : 'Nhập mã nhóm',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.darkBrown,
                          side: const BorderSide(color: AppColors.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.lg),
                          ),
                        ),
                        onPressed: () => Navigator.of(ctx).pop('my_passes'),
                        icon: const Icon(Icons.confirmation_number_outlined, size: 17),
                        label: Text(
                          isEn ? 'My Passes' : 'Vé đã mua',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (!context.mounted || choice == null) return false;

    if (choice == 'buy') {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => HeritagePaper(
            child: ServicesScreen(
              museumId: '$museumId',
              museumName: resolvedMuseumName,
            ),
          ),
        ),
      );
    } else if (choice == 'redeem') {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => const HeritagePaper(child: RedeemPassScreen()),
        ),
      );
    } else if (choice == 'my_passes') {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => HeritagePaper(
            child: ServicesHubScreen(
              initialTab: 1,
              museumId: '$museumId',
              museumName: resolvedMuseumName,
            ),
          ),
        ),
      );
    }

    final refreshed = await fetchStatus(museumId);
    if (refreshed.isUnlocked) {
      onPassActivated?.call();
      return true;
    }
    return false;
  }

  static String formatExpiryLabel(Map<String, dynamic> pass, {required bool isEn}) {
    final expiresAt = DateTime.tryParse('${pass['expiresAt'] ?? ''}');
    if (expiresAt == null) {
      return isEn ? 'Active today' : 'Còn hiệu lực hôm nay';
    }
    return isEn
        ? 'Valid until ${_formatTimeAndDate(expiresAt)}'
        : 'Hiệu lực đến ${_formatTimeAndDate(expiresAt)}';
  }
}

class _BenefitRow extends StatelessWidget {
  const _BenefitRow({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(
            Icons.check_circle_rounded,
            size: 16,
            color: AppColors.deepBurgundy,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.caption.copyWith(
              color: AppColors.darkBrown,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}

class TourPassStatusBanner extends StatefulWidget {
  const TourPassStatusBanner({
    super.key,
    required this.museumId,
    this.museumName,
    this.refreshToken = 0,
    this.onPassChanged,
    this.onDarkHero = false,
  });

  final int museumId;
  final String? museumName;
  final int refreshToken;
  final VoidCallback? onPassChanged;
  final bool onDarkHero;

  @override
  State<TourPassStatusBanner> createState() => _TourPassStatusBannerState();
}

class _TourPassStatusBannerState extends State<TourPassStatusBanner> {
  Future<TourPassStatus>? _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant TourPassStatusBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.museumId != widget.museumId ||
        oldWidget.refreshToken != widget.refreshToken) {
      _reload();
    }
  }

  void _reload() {
    _future = TourPassGate.fetchStatus(widget.museumId);
  }

  Future<void> _openShop() async {
    final name = (widget.museumName != null && widget.museumName!.trim().isNotEmpty)
        ? widget.museumName!.trim()
        : AppServices.catalog.museumName('${widget.museumId}');
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => HeritagePaper(
          child: ServicesScreen(
            museumId: '${widget.museumId}',
            museumName: name,
          ),
        ),
      ),
    );
    if (!mounted) return;
    setState(_reload);
    widget.onPassChanged?.call();
  }

  Future<void> _openRedeem() async {
    final accepted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => const HeritagePaper(child: RedeemPassScreen()),
      ),
    );
    if (!mounted) return;
    if (accepted == true) {
      setState(_reload);
      widget.onPassChanged?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEn = AppPreferences.instance.language == 'en';
    return FutureBuilder<TourPassStatus>(
      future: _future,
      builder: (context, snapshot) {
        final status = snapshot.data;
        if (status == null || !status.requiresPass) {
          return const SizedBox.shrink();
        }

        if (status.checkFailed) {
          return Container(
            margin: EdgeInsets.only(bottom: widget.onDarkHero ? 0 : 12),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            decoration: BoxDecoration(
              color: widget.onDarkHero
                  ? Colors.white.withValues(alpha: 0.94)
                  : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.wifi_off_rounded,
                  size: 18,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    isEn
                        ? 'Unable to verify pass status right now.'
                        : 'Chưa thể kiểm tra trạng thái Gói dịch vụ số.',
                    style: AppTextStyles.caption.copyWith(
                      color: const Color(0xFF92400E),
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.deepBurgundy,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => setState(_reload),
                  child: Text(
                    isEn ? 'Retry' : 'Thử lại',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        if (status.hasActivePass) {
          final pass = status.activePass!;
          final productName =
              (pass['productName'] ?? (isEn ? 'Digital Pass' : 'Gói dịch vụ số'))
                  .toString();
          final expiryText = TourPassGate.formatExpiryLabel(pass, isEn: isEn);

          if (widget.onDarkHero) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.24),
                      width: 0.85,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: const Color(0xFF7BE3A5).withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Color(0xFF8EF0B5),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          '$productName · $expiryText',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            color: Colors.white.withValues(alpha: 0.94),
                            fontWeight: FontWeight.w500,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF7F1),
              borderRadius: BorderRadius.circular(VisitorRadius.xl),
              border: Border.all(
                color: const Color(0xFF2E7D32).withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2E7D32).withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.verified_rounded,
                    size: 19,
                    color: Color(0xFF2E7D32),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn ? 'Pass Active: $productName' : 'Đã mở khóa: $productName',
                        style: AppTextStyles.caption.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF1B5E20),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        expiryText,
                        style: AppTextStyles.caption.copyWith(
                          color: const Color(0xFF2E7D32),
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        final lowest = status.lowestPriceProduct;
        final priceText = lowest != null
            ? TourPassGate._formatMoney(
                lowest['price'],
                '${lowest['currency'] ?? 'VND'}',
              )
            : '';

        return Container(
          margin: EdgeInsets.only(bottom: widget.onDarkHero ? 0 : 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: widget.onDarkHero
                ? Colors.white.withValues(alpha: 0.96)
                : const Color(0xFFFDF8EE),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.onDarkHero
                  ? Colors.white.withValues(alpha: 0.4)
                  : AppColors.mutedGold,
              width: 1,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: widget.onDarkHero ? 0.16 : 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.workspace_premium_rounded,
                    color: AppColors.deepBurgundy,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isEn
                          ? 'Digital Service Pass Required for Tours'
                          : 'Mua Gói dịch vụ số để đi Hành trình',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.deepBurgundy,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  if (priceText.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isEn ? 'From $priceText' : 'Từ $priceText',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.deepBurgundy,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isEn
                    ? 'You can preview available museum tours below. Activate a Digital Service Pass or enter a group key to start tours and generate AI itineraries.'
                    : 'Bạn có thể xem trước danh sách tour bên dưới. Để bắt đầu đi tour, gợi ý lộ trình hoặc tạo Tour AI, vui lòng mua Gói dịch vụ số hoặc nhập mã nhóm.',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.darkBrown,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.deepBurgundy,
                          foregroundColor: AppColors.antiqueIvory,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.md),
                          ),
                        ),
                        onPressed: _openShop,
                        icon: const Icon(Icons.shopping_bag_outlined, size: 16),
                        label: Text(
                          isEn ? 'Buy Pass' : 'Mua gói dịch vụ',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (AppServices.auth.user != null) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 40,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.deepBurgundy,
                          side: BorderSide(
                            color: AppColors.deepBurgundy.withValues(alpha: 0.45),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.md),
                          ),
                        ),
                        onPressed: _openRedeem,
                        icon: const Icon(Icons.key_outlined, size: 15),
                        label: Text(
                          isEn ? 'Group Key' : 'Nhập mã nhóm',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
