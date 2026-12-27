import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../core/localization/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../models/experience.dart';
import '../../models/museum.dart';
import '../../widgets/museum_ui.dart';
import '../../services/app_services.dart';
import '../../services/backend_api.dart';
import '../../services/discovery_api_service.dart' show BackendResponseException;
import '../../services/group_key_store.dart';
import '../../services/visitor_experience_api.dart';
import 'order_detail_screen.dart';
import 'voucher_screen.dart';

// ============================================================================
// 1. SERVICES HUB & ADAPTERS
// ============================================================================

String _formatPrice(dynamic amount) {
  if (amount == null) return '0';
  final num? numeric = amount is num ? amount : num.tryParse(amount.toString().trim());
  if (numeric != null) {
    return numeric.toStringAsFixed(0).replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (Match m) => '${m[1]}${AppLocalizations.current.isEn ? ',' : '.'}',
    );
  }
  return amount.toString();
}

class ServicesScreen extends StatelessWidget {
  const ServicesScreen({
    super.key,
    this.museumName,
    this.museumId,
    this.initialDigitalOnly = false,
  });
  final String? museumName, museumId;
  final bool initialDigitalOnly;

  @override
  Widget build(BuildContext context) => ServicesHubScreen(
        initialTab: 0,
        museumName: museumName,
        museumId: museumId,
        initialDigitalOnly: initialDigitalOnly,
      );
}

class PurchasedServicesScreen extends StatelessWidget {
  const PurchasedServicesScreen({super.key});

  @override
  Widget build(BuildContext context) => const ServicesHubScreen(
        initialTab: 1,
      );
}

class ServicesHubScreen extends StatefulWidget {
  const ServicesHubScreen({
    super.key,
    this.initialTab = 0,
    this.museumName,
    this.museumId,
    this.initialDigitalOnly = false,
  });

  final int initialTab;
  final String? museumName, museumId;
  final bool initialDigitalOnly;

  @override
  State<ServicesHubScreen> createState() => _ServicesHubScreenState();
}

class _ServicesHubScreenState extends State<ServicesHubScreen> {
  late final int _activeTab = widget.initialTab;
  String? _museumId;
  List<Museum> _museums = [];
  bool _loadingMuseums = true;
  bool _loadingCatalog = false;
  String? _catalogError;
  int _catalogSeq = 0;
  List<Map<String, dynamic>> _loadedAdmissionOffers = [];
  List<Map<String, dynamic>> _loadedDigitalProducts = [];
  Future<List<List<Map<String, dynamic>>>>? _passesOrdersData;
  final Map<String, CachedGroupKey> _groupKeysByOrderId = {};
  final Set<String> _issuingGroupKeyIds = {};
  Set<String> _claimedOrderIds = const {};
  bool _showExpiredTickets = false;

  // State cho màn hình Vé & Gói dịch vụ
  DateTime _selectedVisitDate = DateTime.now();
  int _ticketQuantity = 1;
  Map<String, dynamic>? _selectedAdmissionOffer;
  bool _includeDigitalPackage = true;
  Map<String, dynamic>? _selectedDigitalProduct;
  int _digitalPackageQuantity = 1;
  bool _useCustomDigitalSeats = false;
  final TextEditingController _comboCustomSeatsCtrl = TextEditingController(text: '1');
  late bool _digitalOnlyMode = widget.initialDigitalOnly;
  bool _digitalOnlyCustomSelected = false;
  int _digitalOnlyQuantity = 1;

  @override
  void initState() {
    super.initState();
    _museumId = widget.museumId;
    if (_activeTab == 0) {
      _initCatalogAndProducts();
    } else {
      _refreshPassesAndOrders();
    }
  }

  @override
  void dispose() {
    _comboCustomSeatsCtrl.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _sortDigitalProducts(List<Map<String, dynamic>> items) {
    final sorted = [...items];
    sorted.sort((a, b) {
      final seatCmp = _asInt(a['seats'], fallback: 1).compareTo(_asInt(b['seats'], fallback: 1));
      if (seatCmp != 0) return seatCmp;
      final priceA = (a['price'] as num?)?.toDouble() ?? 0.0;
      final priceB = (b['price'] as num?)?.toDouble() ?? 0.0;
      return priceA.compareTo(priceB);
    });
    return sorted;
  }

  Future<void> _loadMuseumCatalog(String museumId) async {
    final seq = ++_catalogSeq;
    setState(() {
      _loadingCatalog = true;
      _catalogError = null;
      _loadedAdmissionOffers = [];
      _loadedDigitalProducts = [];
      _selectedAdmissionOffer = null;
      _selectedDigitalProduct = null;
      _digitalPackageQuantity = 1;
      _useCustomDigitalSeats = false;
      _digitalOnlyCustomSelected = false;
      _digitalOnlyQuantity = 1;
      _comboCustomSeatsCtrl.text = '$_ticketQuantity';
    });

    try {
      final results = await Future.wait<dynamic>([
        BackendApi.request('commerce/museums/$museumId/admission-offers').catchError((_) => []),
        BackendApi.request('commerce/museums/$museumId/products'),
      ]);
      if (!mounted || seq != _catalogSeq) return;
      final rawOffers = results[0];
      final rawProducts = results[1];
      final admissionOffers = rawOffers is List
          ? rawOffers.map((e) => Map<String, dynamic>.from(e as Map)).toList()
          : <Map<String, dynamic>>[];
      final digitalProducts = _sortDigitalProducts(
        rawProducts is List
            ? rawProducts.map((e) => Map<String, dynamic>.from(e as Map)).toList()
            : <Map<String, dynamic>>[],
      );
      final activeOffers = admissionOffers.where((o) => o['isActive'] != false).toList();
      final effectiveOffers = activeOffers.isNotEmpty ? activeOffers : admissionOffers;

      setState(() {
        _loadingCatalog = false;
        _loadedAdmissionOffers = effectiveOffers;
        _loadedDigitalProducts = digitalProducts;
        _selectedAdmissionOffer = effectiveOffers.isNotEmpty ? effectiveOffers.first : null;
        _selectedDigitalProduct = digitalProducts.isNotEmpty ? digitalProducts.first : null;
      });
    } catch (e) {
      if (!mounted || seq != _catalogSeq) return;
      setState(() {
        _loadingCatalog = false;
        _catalogError = '$e';
      });
    }
  }

  Future<void> _initCatalogAndProducts() async {
    try {
      if (AppServices.catalog.museums.isEmpty) {
        await AppServices.catalog.load();
      }
    } catch (_) {}

    var list = AppServices.catalog.museums;
    if (list.isEmpty) {
      try {
        final raw = await BackendApi.list('museums');
        list = raw.map(Museum.fromBackendJson).toList();
      } catch (_) {}
    }

    if (!mounted) return;
    String? resolvedId = _museumId;
    if (resolvedId == null && list.isNotEmpty) {
      if (widget.museumName != null) {
        resolvedId = list.where((m) => m.name == widget.museumName).firstOrNull?.id ?? list.first.id;
      } else {
        resolvedId = list.first.id;
      }
    }
    setState(() {
      _museums = list;
      _loadingMuseums = false;
      _museumId = resolvedId;
    });
    if (_activeTab == 0 && resolvedId != null) {
      await _loadMuseumCatalog(resolvedId);
    }
  }

  void _onSelectMuseum(String? id) {
    if (id == null || id == _museumId) return;
    setState(() => _museumId = id);
    _loadMuseumCatalog(id);
  }

  int? get _parsedComboCustomSeats {
    final v = int.tryParse(_comboCustomSeatsCtrl.text.trim());
    if (v == null || v < 1 || v > 1000) return null;
    return v;
  }

  Map<String, dynamic> _baseCustomDigitalProduct(List<Map<String, dynamic>> digitalProducts) {
    final sorted = _sortDigitalProducts(digitalProducts);
    return sorted.first;
  }

  double _baseUnitPrice(List<Map<String, dynamic>> digitalProducts) {
    if (digitalProducts.isEmpty) return 0.0;
    final base = _baseCustomDigitalProduct(digitalProducts);
    final baseSeats = _asInt(base['seats'], fallback: 1).clamp(1, 1000);
    return ((base['price'] as num?)?.toDouble() ?? 0.0) / baseSeats;
  }

  int _savingsPercent(Map<String, dynamic> product, double baseUnitPrice) {
    final seats = _asInt(product['seats'], fallback: 1);
    if (seats <= 1 || baseUnitPrice <= 0) return 0;
    final price = (product['price'] as num?)?.toDouble() ?? 0.0;
    final perPerson = price / seats;
    final pct = ((baseUnitPrice - perPerson) / baseUnitPrice * 100).round();
    return pct >= 5 ? pct : 0;
  }

  void _showLoginPrompt() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.antiqueIvory,
        title: const Text('Yêu cầu đăng nhập', style: AppTextStyles.cardTitle),
        content: const Text(
          'Vui lòng đăng nhập hoặc tạo tài khoản để đặt vé và nhận mã QR vào cổng.',
          style: TextStyle(color: AppColors.darkBrown),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Để sau', style: TextStyle(color: AppColors.secondaryText)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.deepBurgundy),
            onPressed: () {
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Vui lòng đăng nhập từ màn hình Tài khoản.')),
              );
            },
            child: const Text('Đồng ý', style: TextStyle(color: AppColors.antiqueIvory)),
          ),
        ],
      ),
    );
  }

  void _startComboCheckout({
    required Map<String, dynamic> admissionOffer,
    Map<String, dynamic>? digitalProduct,
    int? digitalCustomSeats,
    required DateTime visitDate,
    required int quantity,
  }) {
    if (AppServices.auth.user == null) {
      _showLoginPrompt();
      return;
    }

    final museumName = _museums.where((m) => m.id == _museumId).firstOrNull?.name;
    openPage(
      context,
      ServiceCheckoutScreen(
        museumId: _museumId ?? '1',
        museumName: museumName,
        isAdmissionOrder: true,
        admissionProductId: admissionOffer['id'],
        digitalProductId: digitalProduct?['id'],
        digitalCustomSeats: digitalCustomSeats,
        visitDate: visitDate,
        quantity: quantity,
        ticketName: admissionOffer['name'] as String? ?? 'Vé vào cổng',
        ticketPrice: (admissionOffer['price'] as num?)?.toDouble() ?? 0.0,
        product: digitalProduct ?? const {},
      ),
    );
  }

  void _refreshPassesAndOrders() {
    setState(() {
      _passesOrdersData = _loadPassesAndTickets();
    });
  }

  Future<List<List<Map<String, dynamic>>>> _loadPassesAndTickets() async {
    final catalogFuture = AppServices.catalog.museums.isEmpty
        ? AppServices.catalog.load().catchError((_) {})
        : Future<void>.value();
    final results = await Future.wait<dynamic>([
      BackendApi.list('commerce/orders/me'),
      BackendApi.list('commerce/passes/me'),
      catalogFuture,
    ]);
    final orders = (results[0] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final passes = (results[1] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

    await Future.wait(
      orders.map((o) async {
        final orderId = (o['id'] ?? '').toString();
        final status = (o['status'] ?? '').toString().toLowerCase();
        final kind = (o['productKind'] ?? '').toString();
        final isAdmission = kind == 'admission' ||
            kind == 'admission_and_digital' ||
            o['visitDate'] != null;
        final isCancelledPaid = status == 'cancelled' && o['paidAt'] != null;
        if ((status == 'paid' || status == 'succeeded' || isCancelledPaid) && isAdmission) {
          try {
            final t = await BackendApi.request('commerce/orders/$orderId/admission-ticket');
            if (t is Map) {
              o['_admissionTicket'] = Map<String, dynamic>.from(t);
            }
          } catch (_) {}
        }
        final cached = await GroupKeyStore.load(orderId);
        if (cached != null) {
          _groupKeysByOrderId[orderId] = cached;
        }
      }),
    );
    return [orders, passes];
  }

  void _onSelectProduct(Map<String, dynamic> product, {bool initialCustomSeatsMode = false}) {
    if (AppServices.auth.user == null) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.antiqueIvory,
          title: const Text('Yêu cầu đăng nhập', style: AppTextStyles.cardTitle),
          content: const Text(
            'Vui lòng đăng nhập hoặc tạo tài khoản để đặt mua gói dịch vụ và nhận vé tham quan điện tử.',
            style: TextStyle(color: AppColors.darkBrown),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Để sau', style: TextStyle(color: AppColors.secondaryText)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.deepBurgundy),
              onPressed: () {
                Navigator.of(ctx).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Vui lòng đăng nhập từ màn hình Tài khoản.')),
                );
              },
              child: const Text('Đồng ý', style: TextStyle(color: AppColors.antiqueIvory)),
            ),
          ],
        ),
      );
      return;
    }

    openPage(
      context,
      ServiceCheckoutScreen(
        museumId: _museumId ?? '1',
        product: product,
        initialCustomSeatsMode: initialCustomSeatsMode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isShop = widget.initialTab == 0;
    if (isShop) {
      return _buildShopScaffold(context);
    }
    return MuseumPage(
      back: true,
      title: AppLocalizations.current.isEn ? 'My tickets' : 'Vé của tôi',
      eyebrow: AppLocalizations.current.isEn ? 'Manage tickets and passes' : 'Quản lý vé & dịch vụ',
      children: [
        _buildMyPassesTab(),
      ],
    );
  }

  Future<void> _showMuseumPickerSheet() async {
    if (_museums.length <= 1) return;
    final isEn = AppLocalizations.current.isEn;
    final pickedId = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.mutedGold.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  isEn ? 'Select Museum' : 'Chọn bảo tàng',
                  style: AppTextStyles.sectionTitle.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _museums.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, index) {
                    final m = _museums[index];
                    final selected = m.id == _museumId;
                    return Material(
                      color: selected ? VisitorColors.surfaceGold : VisitorColors.surface1,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: () => Navigator.of(sheetCtx).pop(m.id),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? AppColors.deepBurgundy : VisitorColors.border,
                              width: selected ? 1.4 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.account_balance_rounded,
                                size: 19,
                                color: selected ? AppColors.deepBurgundy : VisitorColors.secondaryText,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  m.name,
                                  style: TextStyle(
                                    fontFamily: AppTextStyles.sansFamily,
                                    fontSize: 14.5,
                                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                    color: AppColors.darkBrown,
                                  ),
                                ),
                              ),
                              if (selected)
                                const Icon(
                                  Icons.check_circle_rounded,
                                  size: 20,
                                  color: AppColors.deepBurgundy,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (pickedId != null) {
      _onSelectMuseum(pickedId);
    }
  }

  Widget _buildShopScaffold(BuildContext context) {
    final isEn = AppLocalizations.current.isEn;
    final hasAdmissions = _loadedAdmissionOffers.isNotEmpty;
    final hasDigitals = _loadedDigitalProducts.isNotEmpty;
    final showDigitalOnly = _digitalOnlyMode || !hasAdmissions;
    final showBottomBar = !_loadingMuseums &&
        !_loadingCatalog &&
        _catalogError == null &&
        _museums.isNotEmpty &&
        (hasAdmissions || hasDigitals);

    return Scaffold(
      backgroundColor: const Color(0xFFFBF6F0),
      body: CustomPaint(
        painter: const _ServicesPagePainter(),
        child: SafeArea(
          bottom: !showBottomBar,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton.filledTonal(
                        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xFFFCF8F2),
                          foregroundColor: const Color(0xFF352326),
                          elevation: 1,
                        ),
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                    ),
                    Text(
                      isEn ? 'Book Tickets' : 'Đặt vé tham quan',
                      style: const TextStyle(
                        fontFamily: 'NotoSerif',
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2B1717),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 600),
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, showBottomBar ? 24 : 32),
                      children: [
                        _buildShopBody(isEn, hasAdmissions, hasDigitals, showDigitalOnly),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: showBottomBar
          ? _buildStickyCheckoutBar(isEn, showDigitalOnly)
          : null,
    );
  }

  Widget _buildShopBody(
    bool isEn,
    bool hasAdmissions,
    bool hasDigitals,
    bool showDigitalOnly,
  ) {
    if (_loadingMuseums) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: Column(
            children: [
              const CircularProgressIndicator(color: AppColors.deepBurgundy),
              const SizedBox(height: 12),
              Text(
                isEn ? 'Loading museums…' : 'Đang tải bảo tàng…',
                style: const TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    if (_museums.isEmpty) {
      return Column(
        children: [
          Notice(isEn ? 'No museums are available.' : 'Chưa có bảo tàng công khai trên hệ thống.'),
          const SizedBox(height: 12),
          TextButton.icon(
            icon: const Icon(Icons.refresh),
            label: Text(isEn ? 'Reload' : 'Tải lại'),
            onPressed: _initCatalogAndProducts,
          ),
        ],
      );
    }

    final currentMuseum = _museums.where((m) => m.id == _museumId).firstOrNull ?? _museums.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Hero Museum Selector Card (Voucher-inspired)
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              colors: [Color(0xFF793532), Color(0xFF542220)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF542220).withValues(alpha: 0.18),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _museums.length > 1 ? _showMuseumPickerSheet : null,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  const Positioned(
                    right: -22,
                    top: -16,
                    bottom: -16,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: CircleBorder(
                            side: BorderSide(
                              color: Color(0xFFB58058),
                              width: 0.7,
                            ),
                          ),
                        ),
                        child: Center(
                          child: Text(
                            '✦',
                            style: TextStyle(
                              fontSize: 42,
                              color: Color(0xFFDFB17D),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD9B382).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.account_balance_rounded,
                            size: 20,
                            color: Color(0xFFEDC796),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEn ? 'MUSEUM' : 'ĐỊA ĐIỂM THAM QUAN',
                                style: const TextStyle(
                                  fontFamily: AppTextStyles.sansFamily,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.6,
                                  color: Color(0xFFEBD6BE),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      currentMuseum.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: AppTextStyles.sansFamily,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  if (_museums.length > 1) ...[
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      color: Color(0xFFD9B382),
                                      size: 20,
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 28),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        if (_loadingCatalog) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(child: CircularProgressIndicator(color: AppColors.deepBurgundy)),
          ),
        ] else if (_catalogError != null) ...[
          const SizedBox(height: 16),
          Notice(isEn ? 'Could not load passes: $_catalogError' : 'Không thể tải danh sách gói: $_catalogError'),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _museumId == null ? null : () => _loadMuseumCatalog(_museumId!),
            child: Text(isEn ? 'Retry' : 'Thử lại'),
          ),
        ] else if (!hasAdmissions && !hasDigitals) ...[
          const SizedBox(height: 20),
          EmptyState(
            title: isEn ? 'No passes available' : 'Chưa có gói dịch vụ',
            message: isEn
                ? 'This museum has no admission tickets or digital passes on sale.'
                : 'Bảo tàng này chưa mở bán vé vào cổng hoặc gói dịch vụ số nào.',
          ),
        ] else ...[
          if (hasAdmissions && hasDigitals) ...[
            const SizedBox(height: 12),
            _buildModeSegmentedControl(isEn),
          ],
          const SizedBox(height: 14),
          if (showDigitalOnly)
            _buildDigitalOnlyPassPicker(isEn, _loadedDigitalProducts)
          else
            _buildComboPurchaseView(isEn, _loadedAdmissionOffers, _loadedDigitalProducts),
        ],
      ],
    );
  }

  Widget _buildModeSegmentedControl(bool isEn) {
    Widget buildTab({
      required bool active,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(
              color: active ? const Color(0xFF5E2323) : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
              boxShadow: active
                  ? [
                      BoxShadow(
                        color: const Color(0xFF5E2323).withValues(alpha: 0.18),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: active ? Colors.white : const Color(0xFF5C4942),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTextStyles.sansFamily,
                      fontSize: 13,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      color: active ? Colors.white : const Color(0xFF5C4942),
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
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFFF2E3D5),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          buildTab(
            active: !_digitalOnlyMode,
            icon: Icons.confirmation_number_outlined,
            label: isEn ? 'Admission' : 'Vé tham quan',
            onTap: () {
              if (_digitalOnlyMode) setState(() => _digitalOnlyMode = false);
            },
          ),
          buildTab(
            active: _digitalOnlyMode,
            icon: Icons.headphones_rounded,
            label: isEn ? 'Audio & 3D' : 'Chỉ Audio & 3D',
            onTap: () {
              if (!_digitalOnlyMode) setState(() => _digitalOnlyMode = true);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _pickVisitDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedVisitDate.isBefore(now) ? now : _selectedVisitDate,
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
      builder: (ctx, child) => Theme(
        data: Theme.of(ctx).copyWith(
          colorScheme: const ColorScheme.light(
            primary: AppColors.deepBurgundy,
            onPrimary: AppColors.antiqueIvory,
            surface: AppColors.antiqueIvory,
            onSurface: AppColors.darkBrown,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedVisitDate = picked);
    }
  }

  Widget _buildTicketStubBadge({
    required IconData icon,
    String? countBadge,
    required bool selected,
  }) {
    final bgColor = selected ? const Color(0xFFF3E4D3) : const Color(0xFFF7EFE5);
    final iconColor = selected ? const Color(0xFF5E2323) : const Color(0xFFA67B48);
    return SizedBox(
      width: 44,
      height: 44,
      child: CustomPaint(
        painter: _TicketStubBadgePainter(bgColor),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, size: 21, color: iconColor),
            if (countBadge != null)
              Positioned(
                bottom: 4,
                right: 5,
                child: Text(
                  countBadge,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF5E2323),
                    height: 1.0,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSparkleDivider() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: const Color(0xFFE5D7C8))),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              '✦',
              style: TextStyle(fontSize: 13, color: Color(0xFFD9B382)),
            ),
          ),
          Expanded(child: Container(height: 1, color: const Color(0xFFE5D7C8))),
        ],
      ),
    );
  }

  Widget _buildPeopleSummaryBanner({
    required bool isEn,
    required int totalPeople,
    required int quantity,
    required int seatsPerUnit,
    required String unitWord,
    required double subtotal,
    String currency = 'VND',
  }) {
    final summaryText = isEn
        ? 'Total: $totalPeople ${totalPeople == 1 ? 'guest' : 'guests'} ($quantity × $seatsPerUnit)'
        : 'Tổng: $totalPeople người ($quantity $unitWord × $seatsPerUnit người)';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF5EBE0),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFD9B382)),
      ),
      child: Row(
        children: [
          const Icon(Icons.group_rounded, size: 17, color: Color(0xFF5E2323)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              summaryText,
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF5E2323),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${_formatPrice(subtotal)} $currency',
            style: const TextStyle(
              fontFamily: AppTextStyles.sansFamily,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: Color(0xFF5E2323),
            ),
          ),
        ],
      ),
    );
  }

  ({
    Map<String, dynamic> item,
    int seats,
    int quantity,
    int coveredPeople,
    double totalPrice,
    double savingsAmount,
  })? _findGroupOfferSuggestion({
    required Map<String, dynamic> currentItem,
    required int currentQuantity,
    required List<Map<String, dynamic>> candidates,
  }) {
    if (candidates.length < 2) return null;
    final currentSeats = _asInt(currentItem['seats'], fallback: 1).clamp(1, 1000);
    final totalPeople = currentQuantity * currentSeats;
    if (totalPeople <= 1) return null;

    final currentPrice = (currentItem['price'] as num?)?.toDouble() ?? 0.0;
    final currentTotal = currentPrice * currentQuantity;

    ({
      Map<String, dynamic> item,
      int seats,
      int quantity,
      int coveredPeople,
      double totalPrice,
      double savingsAmount,
    })? best;

    for (final candidate in candidates) {
      if (candidate['id'] == currentItem['id']) continue;
      final candidateSeats = _asInt(candidate['seats'], fallback: 1).clamp(1, 1000);
      if (candidateSeats <= currentSeats) continue;

      final suggestedQty = (totalPeople + candidateSeats - 1) ~/ candidateSeats;
      if (suggestedQty < 1 || suggestedQty > 99 || suggestedQty * candidateSeats > 1000) {
        continue;
      }

      final coveredPeople = suggestedQty * candidateSeats;
      final candidatePrice = (candidate['price'] as num?)?.toDouble() ?? 0.0;
      final suggestedTotal = candidatePrice * suggestedQty;

      // For exact person count matches, suggest if cheaper or same price (fewer tickets / shared QR).
      // For larger-seat coverage, suggest only when strictly cheaper.
      final isBetter = coveredPeople == totalPeople
          ? suggestedTotal <= currentTotal
          : suggestedTotal < currentTotal;
      if (!isBetter) continue;

      final savings = (currentTotal - suggestedTotal).clamp(0.0, double.infinity);
      if (best == null) {
        best = (
          item: candidate,
          seats: candidateSeats,
          quantity: suggestedQty,
          coveredPeople: coveredPeople,
          totalPrice: suggestedTotal,
          savingsAmount: savings,
        );
        continue;
      }

      final betterPrice = suggestedTotal < best.totalPrice;
      final samePriceExact = suggestedTotal == best.totalPrice &&
          coveredPeople == totalPeople &&
          best.coveredPeople != totalPeople;
      final samePriceFewerTickets = suggestedTotal == best.totalPrice &&
          (coveredPeople == totalPeople) == (best.coveredPeople == totalPeople) &&
          suggestedQty < best.quantity;
      if (betterPrice || samePriceExact || samePriceFewerTickets) {
        best = (
          item: candidate,
          seats: candidateSeats,
          quantity: suggestedQty,
          coveredPeople: coveredPeople,
          totalPrice: suggestedTotal,
          savingsAmount: savings,
        );
      }
    }

    return best;
  }

  Widget _buildGroupSuggestionBanner({
    required bool isEn,
    required ({
      Map<String, dynamic> item,
      int seats,
      int quantity,
      int coveredPeople,
      double totalPrice,
      double savingsAmount,
    }) suggestion,
    required String currency,
    required VoidCallback onApply,
    String? keyName,
  }) {
    final name = (suggestion.item['name'] as String?)?.trim();
    final itemName = (name != null && name.isNotEmpty)
        ? name
        : (isEn ? 'Group package' : 'Gói nhóm');
    final hasSavings = suggestion.savingsAmount >= 1;
    final message = isEn
        ? (hasSavings
            ? 'Suggestion: Buy ${suggestion.quantity} × $itemName (${suggestion.coveredPeople} guests) for ${_formatPrice(suggestion.totalPrice)} $currency — save ${_formatPrice(suggestion.savingsAmount)} $currency'
            : 'Suggestion: Switch to ${suggestion.quantity} × $itemName (${suggestion.coveredPeople} guests) for the same ${_formatPrice(suggestion.totalPrice)} $currency')
        : (hasSavings
            ? 'Đề xuất: Mua ${suggestion.quantity} $itemName (${suggestion.coveredPeople} người) với ${_formatPrice(suggestion.totalPrice)} $currency — tiết kiệm ${_formatPrice(suggestion.savingsAmount)} $currency'
            : 'Đề xuất: Đổi sang ${suggestion.quantity} $itemName (${suggestion.coveredPeople} người) cùng giá ${_formatPrice(suggestion.totalPrice)} $currency');

    return Container(
      key: keyName != null ? ValueKey(keyName) : null,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8EC),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: const Color(0xFFD9A441)),
      ),
      child: Row(
        children: [
          const Icon(Icons.tips_and_updates_rounded, size: 18, color: Color(0xFF8A5A00)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF4A2E00),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onApply,
            style: TextButton.styleFrom(
              backgroundColor: const Color(0xFF5E2323),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
            child: Text(
              isEn ? 'Switch' : 'Chọn',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuantityRow({
    required String label,
    required int value,
    required VoidCallback? onDecrement,
    required VoidCallback? onIncrement,
    Color backgroundColor = Colors.white,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADFD4)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: AppTextStyles.sansFamily,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1F1A18),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: onDecrement,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF4EC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2D4C6)),
                  ),
                  child: Icon(
                    Icons.remove,
                    size: 16,
                    color: onDecrement != null
                        ? const Color(0xFF5E2323)
                        : const Color(0xFFCBBBAE),
                  ),
                ),
              ),
              SizedBox(
                width: 34,
                child: Text(
                  '$value',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1F1A18),
                  ),
                ),
              ),
              InkWell(
                onTap: onIncrement,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF4EC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2D4C6)),
                  ),
                  child: Icon(
                    Icons.add,
                    size: 16,
                    color: onIncrement != null
                        ? const Color(0xFF5E2323)
                        : const Color(0xFFCBBBAE),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComboPurchaseView(
    bool isEn,
    List<Map<String, dynamic>> admissionOffers,
    List<Map<String, dynamic>> digitalProducts,
  ) {
    final selectedOffer = _selectedAdmissionOffer ?? admissionOffers.first;
    final selectedDigital = _selectedDigitalProduct ??
        (digitalProducts.isNotEmpty ? digitalProducts.first : null);
    final baseUnitPrice = _baseUnitPrice(digitalProducts);
    final customSeatsVal = _useCustomDigitalSeats ? _parsedComboCustomSeats : null;

    final ticketPrice = (selectedOffer['price'] as num?)?.toDouble() ?? 0.0;
    final offerSeats = _asInt(selectedOffer['seats'], fallback: 1).clamp(1, 1000);
    final totalAdmissionPeople = _ticketQuantity * offerSeats;
    final ticketSubtotal = ticketPrice * _ticketQuantity;

    final selectedDigitalSeats = _asInt(selectedDigital?['seats'], fallback: 1).clamp(1, 1000);
    final digitalUnitPrice = (selectedDigital?['price'] as num?)?.toDouble() ?? 0.0;
    final digitalPrice = _useCustomDigitalSeats
        ? (baseUnitPrice * (customSeatsVal ?? 0)).roundToDouble()
        : digitalUnitPrice * _digitalPackageQuantity;
    final totalDigitalPeople = _useCustomDigitalSeats
        ? (customSeatsVal ?? 0)
        : _digitalPackageQuantity * selectedDigitalSeats;

    final admissionSuggestion = _findGroupOfferSuggestion(
      currentItem: selectedOffer,
      currentQuantity: _ticketQuantity,
      candidates: admissionOffers,
    );
    final digitalSuggestion = (_includeDigitalPackage && !_useCustomDigitalSeats && selectedDigital != null)
        ? _findGroupOfferSuggestion(
            currentItem: selectedDigital,
            currentQuantity: _digitalPackageQuantity,
            candidates: digitalProducts,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // STEP 1 Header
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              isEn ? '1. Choose ticket type' : '1. Chọn loại vé',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF2B1717),
              ),
            ),
            Text(
              isEn ? 'Tax included' : 'Giá đã gồm thuế',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 12,
                color: Color(0xFF7D6860),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Admission Offer Radio Cards
        ...admissionOffers.map((o) {
          final active = o['id'] == selectedOffer['id'];
          final p = (o['price'] as num?)?.toDouble() ?? 0.0;
          final oSeats = _asInt(o['seats'], fallback: 1).clamp(1, 1000);
          final title = o['name'] as String? ?? (isEn ? 'Admission Ticket' : 'Vé vào cổng');
          final displayTitle = oSeats > 1
              ? '$title ($oSeats ${isEn ? 'guests' : 'người'})'
              : title;

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: active ? const Color(0xFFFDF6F5) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => setState(() {
                  _selectedAdmissionOffer = o;
                  final maxQty = (1000 ~/ oSeats).clamp(1, 99);
                  if (_ticketQuantity > maxQty) _ticketQuantity = maxQty;
                }),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: active ? const Color(0xFF5E2323) : const Color(0xFFEADFD4),
                      width: active ? 1.6 : 1.0,
                    ),
                    boxShadow: active
                        ? [
                            BoxShadow(
                              color: const Color(0xFF5E2323).withValues(alpha: 0.07),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    children: [
                      _buildTicketStubBadge(
                        icon: oSeats > 1
                            ? Icons.style_rounded
                            : Icons.confirmation_number_outlined,
                        countBadge: oSeats > 1 ? '×$oSeats' : null,
                        selected: active,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayTitle,
                              style: const TextStyle(
                                fontFamily: AppTextStyles.sansFamily,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF1F1A18),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              oSeats > 1
                                  ? (isEn ? 'Shared 1 QR code' : 'Dùng chung 1 mã QR')
                                  : (isEn ? '1 person · 1 QR code' : '1 người · 1 mã QR'),
                              style: const TextStyle(
                                fontFamily: AppTextStyles.sansFamily,
                                fontSize: 12,
                                color: Color(0xFF6E6560),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_formatPrice(p)} VND',
                        style: TextStyle(
                          fontFamily: AppTextStyles.sansFamily,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: active ? const Color(0xFF5E2323) : const Color(0xFF1F1A18),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        active
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 21,
                        color: active ? const Color(0xFF5E2323) : const Color(0xFFD4C3B4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),

        // Date + Quantity Row
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    onTap: _pickVisitDate,
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFEADFD4)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  isEn ? 'Visit date' : 'Ngày đi',
                                  style: const TextStyle(
                                    fontFamily: AppTextStyles.sansFamily,
                                    fontSize: 11.5,
                                    color: Color(0xFF6E6560),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${_selectedVisitDate.day.toString().padLeft(2, '0')}/${_selectedVisitDate.month.toString().padLeft(2, '0')}/${_selectedVisitDate.year}',
                                  style: const TextStyle(
                                    fontFamily: AppTextStyles.sansFamily,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: Color(0xFF1F1A18),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.calendar_today_rounded,
                            size: 17,
                            color: Color(0xFF5E2323),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFEADFD4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        isEn ? 'Ticket quantity' : 'Số lượng vé',
                        style: const TextStyle(
                          fontFamily: AppTextStyles.sansFamily,
                          fontSize: 11.5,
                          color: Color(0xFF6E6560),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          InkWell(
                            onTap: _ticketQuantity > 1
                                ? () => setState(() => _ticketQuantity--)
                                : null,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAF4EC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFE2D4C6)),
                              ),
                              child: Icon(
                                Icons.remove,
                                size: 15,
                                color: _ticketQuantity > 1
                                    ? const Color(0xFF5E2323)
                                    : const Color(0xFFCBBBAE),
                              ),
                            ),
                          ),
                          Text(
                            '$_ticketQuantity',
                            style: const TextStyle(
                              fontFamily: AppTextStyles.sansFamily,
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              color: Color(0xFF1F1A18),
                            ),
                          ),
                          InkWell(
                            onTap: _ticketQuantity < 99 &&
                                    (_ticketQuantity + 1) * offerSeats <= 1000
                                ? () => setState(() => _ticketQuantity++)
                                : null,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFFAF4EC),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: const Color(0xFFE2D4C6)),
                              ),
                              child: Icon(
                                Icons.add,
                                size: 15,
                                color: _ticketQuantity < 99 &&
                                        (_ticketQuantity + 1) * offerSeats <= 1000
                                    ? const Color(0xFF5E2323)
                                    : const Color(0xFFCBBBAE),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 10),
        // Prominent Total People Highlight Banner
        _buildPeopleSummaryBanner(
          isEn: isEn,
          totalPeople: totalAdmissionPeople,
          quantity: _ticketQuantity,
          seatsPerUnit: offerSeats,
          unitWord: 'vé',
          subtotal: ticketSubtotal,
        ),
        if (admissionSuggestion != null) ...[
          const SizedBox(height: 8),
          _buildGroupSuggestionBanner(
            keyName: 'admission-group-suggestion',
            isEn: isEn,
            suggestion: admissionSuggestion,
            currency: (admissionSuggestion.item['currency']?.toString().trim().isNotEmpty == true)
                ? admissionSuggestion.item['currency'].toString().trim()
                : 'VND',
            onApply: () => setState(() {
              _selectedAdmissionOffer = admissionSuggestion.item;
              _ticketQuantity = admissionSuggestion.quantity;
            }),
          ),
        ],

        if (digitalProducts.isNotEmpty) ...[
          _buildSparkleDivider(),
          Text(
            isEn ? '2. Add digital experience (Optional)' : '2. Thêm trải nghiệm số (Tuỳ chọn)',
            style: const TextStyle(
              fontFamily: AppTextStyles.sansFamily,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF2B1717),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFEADFD4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _buildTicketStubBadge(
                      icon: Icons.headphones_rounded,
                      selected: _includeDigitalPackage,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _includeDigitalPackage = !_includeDigitalPackage),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEn ? 'AI Audio & 3D Artifacts' : 'Thuyết minh AI & Hiện vật 3D',
                              style: const TextStyle(
                                fontFamily: AppTextStyles.sansFamily,
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                                color: Color(0xFF1F1A18),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isEn
                                  ? 'AI audio guide & 3D artifact models for 24h'
                                  : 'Nghe thuyết minh AI & xem model 3D hiện vật trong 24h',
                              style: const TextStyle(
                                fontFamily: AppTextStyles.sansFamily,
                                fontSize: 12,
                                color: Color(0xFF6E6560),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Switch(
                      value: _includeDigitalPackage,
                      activeThumbColor: Colors.white,
                      activeTrackColor: const Color(0xFF5E2323),
                      onChanged: (val) => setState(() => _includeDigitalPackage = val),
                    ),
                  ],
                ),

                if (_includeDigitalPackage) ...[
                  const SizedBox(height: 12),
                  // Stacked Vertical Radio Rows matching Step 1
                  ...digitalProducts.map((p) {
                    final selected = !_useCustomDigitalSeats && selectedDigital?['id'] == p['id'];
                    final seats = _asInt(p['seats'], fallback: 1).clamp(1, 1000);
                    final price = (p['price'] as num?)?.toDouble() ?? 0.0;
                    final hours = _asInt(p['validityHours'], fallback: 24);
                    final perPerson = seats > 0 ? (price / seats).roundToDouble() : price;
                    final savings = _savingsPercent(p, baseUnitPrice);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Material(
                        color: selected ? const Color(0xFFFDF6F5) : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => setState(() {
                            _useCustomDigitalSeats = false;
                            _selectedDigitalProduct = p;
                          }),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: selected ? const Color(0xFF5E2323) : const Color(0xFFEADFD4),
                                width: selected ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                _buildTicketStubBadge(
                                  icon: Icons.headphones_rounded,
                                  countBadge: seats > 1 ? '×$seats' : null,
                                  selected: selected,
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 3,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            p['name'] as String? ?? (isEn ? 'Digital Pass' : 'Gói số'),
                                            style: const TextStyle(
                                              fontFamily: AppTextStyles.sansFamily,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF1F1A18),
                                            ),
                                          ),
                                          if (savings > 0)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF3E4D3),
                                                borderRadius: BorderRadius.circular(20),
                                              ),
                                              child: Text(
                                                isEn ? 'Save $savings%' : 'Tiết kiệm $savings%',
                                                style: const TextStyle(
                                                  fontFamily: AppTextStyles.sansFamily,
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF5E2323),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        seats > 1
                                            ? '${_formatPrice(perPerson)} VND/${isEn ? 'pax' : 'người'} · $seats ${isEn ? 'devices' : 'thiết bị'}'
                                            : (isEn
                                                ? '1 device · AI & 3D models ${hours}h'
                                                : '1 thiết bị · Nghe AI & xem model 3D ${hours}h'),
                                        style: const TextStyle(
                                          fontFamily: AppTextStyles.sansFamily,
                                          fontSize: 12,
                                          color: Color(0xFF6E6560),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${_formatPrice(price)} VND',
                                  style: TextStyle(
                                    fontFamily: AppTextStyles.sansFamily,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: selected ? const Color(0xFF5E2323) : const Color(0xFF1F1A18),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Icon(
                                  selected
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 20,
                                  color: selected ? const Color(0xFF5E2323) : const Color(0xFFD4C3B4),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),

                  // Custom Group Option
                  _buildCustomGroupOptionTile(
                    isEn: isEn,
                    selected: _useCustomDigitalSeats,
                    baseUnitPrice: baseUnitPrice,
                    onTap: () {
                      setState(() {
                        _useCustomDigitalSeats = true;
                        _selectedDigitalProduct = _baseCustomDigitalProduct(digitalProducts);
                        if (_parsedComboCustomSeats == null) {
                          _comboCustomSeatsCtrl.text = '$totalAdmissionPeople';
                        }
                      });
                    },
                  ),

                  if (_useCustomDigitalSeats) ...[
                    const SizedBox(height: 10),
                    _buildInlineCustomSeatsInput(
                      isEn: isEn,
                      customSeatsVal: customSeatsVal,
                      baseUnitPrice: baseUnitPrice,
                      digitalPrice: digitalPrice,
                    ),
                  ] else ...[
                    const SizedBox(height: 10),
                    _buildQuantityRow(
                      label: isEn ? 'Pass quantity' : 'Số lượng gói',
                      value: _digitalPackageQuantity,
                      backgroundColor: const Color(0xFFFBF6F0),
                      onDecrement: _digitalPackageQuantity > 1
                          ? () => setState(() => _digitalPackageQuantity--)
                          : null,
                      onIncrement: _digitalPackageQuantity < 99 &&
                              (_digitalPackageQuantity + 1) * selectedDigitalSeats <= 1000
                          ? () => setState(() => _digitalPackageQuantity++)
                          : null,
                    ),
                    const SizedBox(height: 10),
                    _buildPeopleSummaryBanner(
                      isEn: isEn,
                      totalPeople: totalDigitalPeople,
                      quantity: _digitalPackageQuantity,
                      seatsPerUnit: selectedDigitalSeats,
                      unitWord: 'gói',
                      subtotal: digitalPrice,
                    ),
                    if (digitalSuggestion != null) ...[
                      const SizedBox(height: 8),
                      _buildGroupSuggestionBanner(
                        keyName: 'combo-digital-group-suggestion',
                        isEn: isEn,
                        suggestion: digitalSuggestion,
                        currency: (digitalSuggestion.item['currency']?.toString().trim().isNotEmpty == true)
                            ? digitalSuggestion.item['currency'].toString().trim()
                            : 'VND',
                        onApply: () => setState(() {
                          _selectedDigitalProduct = digitalSuggestion.item;
                          _digitalPackageQuantity = digitalSuggestion.quantity;
                        }),
                      ),
                    ],
                  ],
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCustomGroupOptionTile({
    required bool isEn,
    required bool selected,
    required double baseUnitPrice,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? Colors.white : Colors.white.withValues(alpha: 0.72),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.deepBurgundy : VisitorColors.border,
              width: selected ? 1.8 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? VisitorColors.surfaceBrand : VisitorColors.surface2,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.groups_rounded,
                  size: 17,
                  color: selected ? AppColors.deepBurgundy : VisitorColors.secondaryText,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn ? 'Custom group size' : 'Đoàn tùy chỉnh',
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.darkBrown,
                      ),
                    ),
                    Text(
                      isEn
                          ? '1–1000 guests · ${_formatPrice(baseUnitPrice)} VND/pax'
                          : '1–1000 khách · ${_formatPrice(baseUnitPrice)} VND/người',
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontSize: 11.5,
                        color: VisitorColors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 19,
                color: selected ? AppColors.deepBurgundy : AppColors.mutedGold.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInlineCustomSeatsInput({
    required bool isEn,
    required int? customSeatsVal,
    required double baseUnitPrice,
    required double digitalPrice,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.deepBurgundy.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: isEn ? 'Decrease' : 'Giảm',
                onPressed: (customSeatsVal ?? 1) <= 1
                    ? null
                    : () => setState(() {
                          final next = ((customSeatsVal ?? _ticketQuantity) - 1).clamp(1, 1000);
                          _comboCustomSeatsCtrl.text = '$next';
                        }),
                icon: const Icon(Icons.remove_circle_outline, color: AppColors.deepBurgundy),
              ),
              Expanded(
                child: TextField(
                  key: const ValueKey('combo-custom-seats-input'),
                  controller: _comboCustomSeatsCtrl,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: '1 - 1000',
                    suffixText: isEn ? 'pax' : 'người',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              IconButton(
                tooltip: isEn ? 'Increase' : 'Tăng',
                onPressed: (customSeatsVal ?? 1) >= 1000
                    ? null
                    : () => setState(() {
                          final next = ((customSeatsVal ?? _ticketQuantity) + 1).clamp(1, 1000);
                          _comboCustomSeatsCtrl.text = '$next';
                        }),
                icon: const Icon(Icons.add_circle_outline, color: AppColors.deepBurgundy),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              customSeatsVal == null
                  ? (isEn ? 'Enter a number from 1 to 1000' : 'Nhập số khách hợp lệ từ 1 đến 1000')
                  : '${_formatPrice(baseUnitPrice)} × $customSeatsVal = ${_formatPrice(digitalPrice)} VND',
              style: TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: customSeatsVal == null ? AppColors.deepBurgundy : VisitorColors.secondaryText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDigitalOnlyPassPicker(
    bool isEn,
    List<Map<String, dynamic>> products,
  ) {
    if (products.isEmpty) {
      return EmptyState(
        title: isEn ? 'No digital passes' : 'Chưa có gói số',
        message: isEn
            ? 'No digital passes are on sale at this museum.'
            : 'Bảo tàng này chưa mở bán gói thuyết minh số nào.',
      );
    }

    final baseUnitPrice = _baseUnitPrice(products);
    final selectedProduct = _selectedDigitalProduct ?? products.first;
    final selectedSeats = _asInt(selectedProduct['seats'], fallback: 1).clamp(1, 1000);
    final selectedPrice = (selectedProduct['price'] as num?)?.toDouble() ?? 0.0;
    final selectedCurrency = (selectedProduct['currency']?.toString().trim().isNotEmpty == true)
        ? selectedProduct['currency'].toString().trim()
        : 'VND';
    final totalDigitalPeople = _digitalOnlyQuantity * selectedSeats;
    final totalDigitalPrice = selectedPrice * _digitalOnlyQuantity;
    final digitalOnlySuggestion = !_digitalOnlyCustomSelected
        ? _findGroupOfferSuggestion(
            currentItem: selectedProduct,
            currentQuantity: _digitalOnlyQuantity,
            candidates: products,
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Step 1 Header (matching Admission tab)
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(
              isEn ? '1. Choose Audio & 3D Pass' : '1. Chọn gói Audio & Hiện vật 3D',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF2B1717),
              ),
            ),
            Text(
              isEn ? 'Valid 24h' : 'Hiệu lực 24h',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 12,
                color: Color(0xFF7D6860),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Stacked Vertical Radio Cards
        ...products.map((p) {
          final selected = !_digitalOnlyCustomSelected && selectedProduct['id'] == p['id'];
          final seats = _asInt(p['seats'], fallback: 1).clamp(1, 1000);
          final hours = _asInt(p['validityHours'], fallback: 24);
          final price = (p['price'] as num?)?.toDouble() ?? 0.0;
          final currency = (p['currency']?.toString().trim().isNotEmpty == true)
              ? p['currency'].toString().trim()
              : 'VND';
          final perPerson = seats > 0 ? (price / seats).roundToDouble() : price;
          final savings = _savingsPercent(p, baseUnitPrice);

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: selected ? const Color(0xFFFDF6F5) : Colors.white,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                onTap: () => setState(() {
                  _digitalOnlyCustomSelected = false;
                  _selectedDigitalProduct = p;
                }),
                borderRadius: BorderRadius.circular(18),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected ? const Color(0xFF5E2323) : const Color(0xFFEADFD4),
                      width: selected ? 1.6 : 1.0,
                    ),
                    boxShadow: selected
                        ? [
                            BoxShadow(
                              color: const Color(0xFF5E2323).withValues(alpha: 0.07),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    children: [
                      _buildTicketStubBadge(
                        icon: Icons.headphones_rounded,
                        countBadge: seats > 1 ? '×$seats' : null,
                        selected: selected,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  p['name'] as String? ?? (isEn ? 'Digital Pass' : 'Gói dịch vụ'),
                                  style: const TextStyle(
                                    fontFamily: AppTextStyles.sansFamily,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1F1A18),
                                  ),
                                ),
                                if (savings > 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3E4D3),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      isEn ? 'Save $savings%' : 'Tiết kiệm $savings%',
                                      style: const TextStyle(
                                        fontFamily: AppTextStyles.sansFamily,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF5E2323),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              seats > 1
                                  ? '${_formatPrice(perPerson)} $currency/${isEn ? 'pax' : 'người'} · $seats ${isEn ? 'devices' : 'thiết bị'}'
                                  : (isEn
                                      ? '1 device · AI & 3D models ${hours}h'
                                      : '1 thiết bị · Nghe AI & xem model 3D ${hours}h'),
                              style: const TextStyle(
                                fontFamily: AppTextStyles.sansFamily,
                                fontSize: 12,
                                color: Color(0xFF6E6560),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_formatPrice(price)} $currency',
                        style: TextStyle(
                          fontFamily: AppTextStyles.sansFamily,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: selected ? const Color(0xFF5E2323) : const Color(0xFF1F1A18),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 21,
                        color: selected ? const Color(0xFF5E2323) : const Color(0xFFD4C3B4),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),

        // Compact Custom Group Tier Card
        _buildCustomGroupOptionTile(
          isEn: isEn,
          selected: _digitalOnlyCustomSelected,
          baseUnitPrice: baseUnitPrice,
          onTap: () => setState(() => _digitalOnlyCustomSelected = true),
        ),

        if (!_digitalOnlyCustomSelected) ...[
          const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: _pickVisitDate,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFEADFD4)),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    isEn ? 'Use date' : 'Ngày sử dụng',
                                    style: const TextStyle(
                                      fontFamily: AppTextStyles.sansFamily,
                                      fontSize: 11.5,
                                      color: Color(0xFF6E6560),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_selectedVisitDate.day.toString().padLeft(2, '0')}/${_selectedVisitDate.month.toString().padLeft(2, '0')}/${_selectedVisitDate.year}',
                                    style: const TextStyle(
                                      fontFamily: AppTextStyles.sansFamily,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: Color(0xFF1F1A18),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.calendar_today_rounded,
                              size: 17,
                              color: Color(0xFF5E2323),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFEADFD4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          isEn ? 'Pass quantity' : 'Số lượng gói',
                          style: const TextStyle(
                            fontFamily: AppTextStyles.sansFamily,
                            fontSize: 11.5,
                            color: Color(0xFF6E6560),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            InkWell(
                              onTap: _digitalOnlyQuantity > 1
                                  ? () => setState(() => _digitalOnlyQuantity--)
                                  : null,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFAF4EC),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFE2D4C6)),
                                ),
                                child: Icon(
                                  Icons.remove,
                                  size: 15,
                                  color: _digitalOnlyQuantity > 1
                                      ? const Color(0xFF5E2323)
                                      : const Color(0xFFCBBBAE),
                                ),
                              ),
                            ),
                            Text(
                              '$_digitalOnlyQuantity',
                              style: const TextStyle(
                                fontFamily: AppTextStyles.sansFamily,
                                fontWeight: FontWeight.w800,
                                fontSize: 15.5,
                                color: Color(0xFF1F1A18),
                              ),
                            ),
                            InkWell(
                              onTap: _digitalOnlyQuantity < 99 &&
                                      (_digitalOnlyQuantity + 1) * selectedSeats <= 1000
                                  ? () => setState(() => _digitalOnlyQuantity++)
                                  : null,
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFAF4EC),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFE2D4C6)),
                                ),
                                child: Icon(
                                  Icons.add,
                                  size: 15,
                                  color: _digitalOnlyQuantity < 99 &&
                                          (_digitalOnlyQuantity + 1) * selectedSeats <= 1000
                                      ? const Color(0xFF5E2323)
                                      : const Color(0xFFCBBBAE),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _buildPeopleSummaryBanner(
            isEn: isEn,
            totalPeople: totalDigitalPeople,
            quantity: _digitalOnlyQuantity,
            seatsPerUnit: selectedSeats,
            unitWord: 'gói',
            subtotal: totalDigitalPrice,
            currency: selectedCurrency,
          ),
          if (digitalOnlySuggestion != null) ...[
            const SizedBox(height: 8),
            _buildGroupSuggestionBanner(
              keyName: 'digital-only-group-suggestion',
              isEn: isEn,
              suggestion: digitalOnlySuggestion,
              currency: (digitalOnlySuggestion.item['currency']?.toString().trim().isNotEmpty == true)
                  ? digitalOnlySuggestion.item['currency'].toString().trim()
                  : selectedCurrency,
              onApply: () => setState(() {
                _selectedDigitalProduct = digitalOnlySuggestion.item;
                _digitalOnlyQuantity = digitalOnlySuggestion.quantity;
              }),
            ),
          ],
        ],

        _buildSparkleDivider(),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEADFD4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isEn ? 'Digital experience benefits' : 'Quyền lợi gói trải nghiệm số',
                style: const TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF2B1717),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isEn
                    ? '• Auto AI audio guide near exhibits.\n• Interactive 3D artifact models for 24h.\n• Museum admission ticket is not included.'
                    : '• Nghe thuyết minh AI tự động khi đứng gần hiện vật.\n• Xem & xoay model 3D hiện vật chi tiết trong 24h.\n• Chưa bao gồm vé vào cổng bảo tàng.',
                style: const TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 12,
                  height: 1.5,
                  color: Color(0xFF6E6560),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStickyCheckoutBar(bool isEn, bool showDigitalOnly) {
    final hasAdmissions = _loadedAdmissionOffers.isNotEmpty;
    final hasDigitals = _loadedDigitalProducts.isNotEmpty;
    final baseUnitPrice = _baseUnitPrice(_loadedDigitalProducts);

    late final String summaryLabel;
    late final String priceText;
    late final String buttonLabel;
    late final VoidCallback onSubmit;

    if (showDigitalOnly) {
      if (!hasDigitals) return const SizedBox.shrink();
      final selectedProduct = _selectedDigitalProduct ?? _loadedDigitalProducts.first;
      if (_digitalOnlyCustomSelected) {
        summaryLabel = isEn ? 'Custom group · 1–1000 guests' : 'Đoàn tùy chỉnh · 1–1000 khách';
        priceText = '${_formatPrice(baseUnitPrice)} VND/${isEn ? 'pax' : 'người'}';
        buttonLabel = isEn ? 'Continue' : 'Tiếp tục';
        onSubmit = () => _onSelectProduct(
              _baseCustomDigitalProduct(_loadedDigitalProducts),
              initialCustomSeatsMode: true,
            );
      } else {
        final seats = _asInt(selectedProduct['seats'], fallback: 1).clamp(1, 1000);
        final totalPax = _digitalOnlyQuantity * seats;
        final unitPrice = (selectedProduct['price'] as num?)?.toDouble() ?? 0.0;
        final totalPrice = unitPrice * _digitalOnlyQuantity;
        final currency = (selectedProduct['currency']?.toString().trim().isNotEmpty == true)
            ? selectedProduct['currency'].toString().trim()
            : 'VND';
        summaryLabel = '$_digitalOnlyQuantity ${selectedProduct['name'] ?? (isEn ? 'Digital Pass' : 'gói số')} '
            '($totalPax ${isEn ? 'guests' : 'người'})';
        priceText = '${_formatPrice(totalPrice)} $currency';
        buttonLabel = isEn ? 'Buy pass' : 'Mua gói ngay';
        onSubmit = () {
          if (_digitalOnlyQuantity > 1) {
            final baseProduct = Map<String, dynamic>.from(
              _baseCustomDigitalProduct(_loadedDigitalProducts),
            );
            baseProduct['seats'] = totalPax;
            _onSelectProduct(baseProduct, initialCustomSeatsMode: true);
          } else {
            _onSelectProduct(selectedProduct);
          }
        };
      }
    } else {
      if (!hasAdmissions) return const SizedBox.shrink();
      final selectedOffer = _selectedAdmissionOffer ?? _loadedAdmissionOffers.first;
      final selectedDigital = _selectedDigitalProduct ??
          (hasDigitals ? _loadedDigitalProducts.first : null);
      final customSeatsVal = _useCustomDigitalSeats ? _parsedComboCustomSeats : null;
      final ticketPrice = (selectedOffer['price'] as num?)?.toDouble() ?? 0.0;
      final offerSeats = _asInt(selectedOffer['seats'], fallback: 1).clamp(1, 1000);
      final totalPeople = _ticketQuantity * offerSeats;
      final selectedDigitalSeats = _asInt(selectedDigital?['seats'], fallback: 1).clamp(1, 1000);
      final digitalUnitPrice = (selectedDigital?['price'] as num?)?.toDouble() ?? 0.0;
      final digitalPrice = _useCustomDigitalSeats
          ? (baseUnitPrice * (customSeatsVal ?? 0)).roundToDouble()
          : digitalUnitPrice * _digitalPackageQuantity;
      final totalDigitalPeople = _useCustomDigitalSeats
          ? (customSeatsVal ?? 0)
          : _digitalPackageQuantity * selectedDigitalSeats;
      final totalAmount = (ticketPrice * _ticketQuantity) +
          (_includeDigitalPackage && hasDigitals ? digitalPrice : 0.0);

      final ticketSummary = offerSeats > 1
          ? (isEn ? 'Group × $_ticketQuantity ($totalPeople guests)' : '$_ticketQuantity vé nhóm ($totalPeople người)')
          : (isEn ? '$_ticketQuantity tickets' : '$_ticketQuantity vé ($totalPeople người)');
      summaryLabel = isEn
          ? '$ticketSummary${_includeDigitalPackage && hasDigitals ? ' + $_digitalPackageQuantity Audio AI ($totalDigitalPeople pax)' : ''}'
          : '$ticketSummary${_includeDigitalPackage && hasDigitals ? ' + $_digitalPackageQuantity Audio AI ($totalDigitalPeople người)' : ''}';
      priceText = '${_formatPrice(totalAmount)} VND';
      buttonLabel = isEn ? 'Book tickets' : 'Đặt vé ngay';
      onSubmit = () {
        if (_includeDigitalPackage && hasDigitals && _useCustomDigitalSeats && customSeatsVal == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isEn
                    ? 'Please enter a valid number of digital pass users (1–1000).'
                    : 'Vui lòng nhập số người dùng gói số hợp lệ từ 1 đến 1000.',
              ),
            ),
          );
          return;
        }
        final useMultiQtySeats = !_useCustomDigitalSeats && _digitalPackageQuantity > 1;
        _startComboCheckout(
          admissionOffer: selectedOffer,
          digitalProduct: _includeDigitalPackage && hasDigitals
              ? ((_useCustomDigitalSeats || useMultiQtySeats)
                  ? _baseCustomDigitalProduct(_loadedDigitalProducts)
                  : selectedDigital)
              : null,
          digitalCustomSeats: _includeDigitalPackage && hasDigitals
              ? (_useCustomDigitalSeats
                  ? customSeatsVal
                  : (useMultiQtySeats ? totalDigitalPeople : null))
              : null,
          visitDate: _selectedVisitDate,
          quantity: _ticketQuantity,
        );
      };
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: VisitorColors.border)),
        boxShadow: [
          BoxShadow(
            color: AppColors.darkBrown.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      summaryLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: VisitorColors.secondaryText,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      priceText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF5E2323),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: const StadiumBorder(),
                ),
                onPressed: onSubmit,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      buttonLabel,
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.arrow_forward_rounded, size: 17),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _todayLocalYmd() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  int _asInt(dynamic value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value') ?? fallback;
  }

  bool _isOrderGroupCapable(Map<String, dynamic> o) {
    final kind = (o['productKind'] ?? '').toString();
    final seats = _asInt(o['seats'], fallback: 1);
    return kind != 'admission' && o['digitalCancelledAt'] == null && seats > 1;
  }

  bool _isAdmissionTicketActive(
    Map<String, dynamic> o,
    Map<String, dynamic> ticket,
  ) {
    final isCancelled =
        o['status'] == 'cancelled' || ticket['cancelledAt'] != null;
    if (isCancelled) return false;
    final quantity = _asInt(ticket['quantity'] ?? o['seats'], fallback: 1);
    final used = _asInt(ticket['used']);
    final remaining = ticket['remaining'] != null
        ? _asInt(ticket['remaining'])
        : (quantity - used);
    if (remaining <= 0) return false;
    if (ticket['canCheckIn'] == true) return true;
    final rawDate = (ticket['visitDate'] ?? o['visitDate'] ?? '').toString().trim();
    if (rawDate.length >= 10) {
      return rawDate.substring(0, 10).compareTo(_todayLocalYmd()) >= 0;
    }
    return true;
  }

  bool _isDigitalGroupOrderActive(
    Map<String, dynamic> o,
    List<Map<String, dynamic>> passes,
  ) {
    final status = (o['status'] ?? '').toString().toLowerCase();
    if (status == 'cancelled' || o['digitalCancelledAt'] != null) return false;
    final orderId = (o['id'] ?? '').toString();
    final matchingPasses =
        passes.where((p) => (p['orderId'] ?? '').toString() == orderId).toList();
    if (matchingPasses.isNotEmpty) {
      return matchingPasses.any((p) => p['isValid'] == true);
    }
    final rawDate = (o['visitDate'] ?? '').toString().trim();
    if (rawDate.length >= 10) {
      return rawDate.substring(0, 10).compareTo(_todayLocalYmd()) >= 0;
    }
    final createdAt = DateTime.tryParse((o['createdAt'] ?? '').toString());
    if (createdAt != null) {
      final hours = _asInt(o['validityHours'], fallback: 24);
      return createdAt.toUtc().add(Duration(hours: hours)).isAfter(DateTime.now().toUtc());
    }
    return true;
  }

  Future<void> _issueOrRefreshGroupKey(String orderId, {bool confirmRotate = false}) async {
    if (_issuingGroupKeyIds.contains(orderId)) return;
    if (confirmRotate) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Tạo mã nhóm mới?'),
          content: const Text(
            'Mã nhóm cũ đã chia sẻ trước đó sẽ không còn dùng được nữa.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Giữ mã cũ'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tạo mã mới'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _issuingGroupKeyIds.add(orderId));
    try {
      final res = await BackendApi.request(
        'commerce/orders/$orderId/group-key',
        method: 'POST',
        body: {},
      );
      if (!mounted) return;
      final map = Map<String, dynamic>.from(res as Map);
      final key = (map['key'] ?? '').toString();
      final remaining = map['remainingClaims'] ?? map['remaining'];
      final parsedRemaining =
          remaining is int ? remaining : int.tryParse('$remaining');
      if (key.isNotEmpty) {
        await GroupKeyStore.save(
          orderId,
          key: key,
          remainingClaims: parsedRemaining,
        );
        if (!mounted) return;
        setState(() {
          _groupKeysByOrderId[orderId] = CachedGroupKey(
            key: key,
            remainingClaims: parsedRemaining,
          );
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(BackendApi.formatErrorMessage(e))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _issuingGroupKeyIds.remove(orderId));
      }
    }
  }

  Future<void> _redeemGroupKeyInline(String orderId, String key) async {
    try {
      await BackendApi.request(
        'commerce/passes/redeem',
        method: 'POST',
        body: {'key': key},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã kích hoạt vé cho tài khoản này!')),
      );
      _refreshPassesAndOrders();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(BackendApi.formatErrorMessage(e))),
      );
    }
  }

  Widget _buildMyPassesTab() {
    return FutureBuilder<List<List<Map<String, dynamic>>>>(
      future: _passesOrdersData,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: CircularProgressIndicator(color: AppColors.deepBurgundy),
            ),
          );
        }
        if (snapshot.hasError) return Notice(BackendApi.formatErrorMessage(snapshot.error!));
        final orders = snapshot.data![0], passes = snapshot.data![1];
        final claimedOrderIds = passes
            .map((p) => (p['orderId'] ?? '').toString())
            .where((id) => id.isNotEmpty)
            .toSet();
        _claimedOrderIds = claimedOrderIds;
        final pendingOrders = orders.where((o) {
          final status = (o['status'] ?? '').toString().toLowerCase();
          return status == 'pending' && o['cancelledAt'] == null;
        }).toList();

        // Chỉ giữ các đơn đã thanh toán hoặc đơn có vé tham quan (bỏ hết đơn test/nháp/lỗi chưa thanh toán).
        final meaningfulOrders = orders.where((o) {
          final status = (o['status'] ?? '').toString().toLowerCase();
          final isPaid = status == 'paid' || status == 'succeeded';
          final hasTicket = o['_admissionTicket'] is Map &&
              ((o['_admissionTicket'] as Map)['code']?.toString() ?? '')
                  .isNotEmpty;
          final isCancelledPaid = status == 'cancelled' &&
              (o['paidAt'] != null || hasTicket);
          return isPaid || isCancelledPaid;
        }).toList();

        final activeQrOrders = <({Map<String, dynamic> order, Map<String, dynamic> ticket})>[];
        final activeDigitalGroupOrders = <Map<String, dynamic>>[];
        final expiredEntries = <({
          String title,
          String subtitle,
          String badgeLabel,
          Color badgeBg,
          Color badgeFg,
          String? orderId,
        })>[];
        final representedOrderIds = <String>{};

        for (final o in meaningfulOrders) {
          final orderId = (o['id'] ?? '').toString();
          final ticket = o['_admissionTicket'] is Map
              ? Map<String, dynamic>.from(o['_admissionTicket'] as Map)
              : null;

          if (ticket != null && (ticket['code']?.toString() ?? '').isNotEmpty) {
            representedOrderIds.add(orderId);
            if (_isAdmissionTicketActive(o, ticket)) {
              activeQrOrders.add((order: o, ticket: ticket));
            } else {
              final isCancelled =
                  o['status'] == 'cancelled' || ticket['cancelledAt'] != null;
              final refundedAmount = (o['refundedAmount'] as num?)?.toDouble() ?? 0;
              final isRefunded = isCancelled && refundedAmount > 0;
              final quantity = _asInt(ticket['quantity'] ?? o['seats'], fallback: 1);
              final used = _asInt(ticket['used']);
              final remaining = ticket['remaining'] != null
                  ? _asInt(ticket['remaining'])
                  : (quantity - used);
              final visitDate = _formatDateOnly(ticket['visitDate'] ?? o['visitDate']);
              expiredEntries.add((
                title: o['productName']?.toString() ?? 'Vé vào cổng',
                subtitle: isRefunded
                    ? 'Ngày: $visitDate · Đã hoàn ${_formatPrice(refundedAmount)} VND vào ví'
                    : 'Ngày: $visitDate · Đã dùng $used/$quantity lượt',
                badgeLabel: isRefunded
                    ? 'Đã hoàn tiền'
                    : (isCancelled
                        ? 'Đã hủy'
                        : (remaining <= 0 ? 'Đã dùng hết' : 'Hết hạn')),
                badgeBg: isRefunded
                    ? const Color(0xFFE8F5E9)
                    : (isCancelled ? const Color(0xFFFFEBEE) : Colors.grey.shade200),
                badgeFg: isRefunded
                    ? const Color(0xFF2E7D32)
                    : (isCancelled ? const Color(0xFFC62828) : Colors.grey.shade800),
                orderId: orderId,
              ));
            }
          } else if (_isOrderGroupCapable(o) ||
              o['status'] == 'cancelled' ||
              o['digitalCancelledAt'] != null) {
            representedOrderIds.add(orderId);
            final isCancelled =
                o['status'] == 'cancelled' || o['digitalCancelledAt'] != null;
            if (!isCancelled && _isDigitalGroupOrderActive(o, passes)) {
              activeDigitalGroupOrders.add(o);
            } else {
              final seats = _asInt(o['seats'], fallback: 1);
              final refundedAmount = (o['refundedAmount'] as num?)?.toDouble() ?? 0;
              final isRefunded = isCancelled && refundedAmount > 0;
              expiredEntries.add((
                title: o['productName']?.toString() ?? 'Gói thuyết minh số',
                subtitle: isRefunded
                    ? '${_formatDateOnly(o['visitDate'] ?? o['createdAt'])} · Đã hoàn ${_formatPrice(refundedAmount)} VND vào ví'
                    : 'Gói $seats người · ${_formatDateOnly(o['visitDate'] ?? o['createdAt'])}',
                badgeLabel: isRefunded
                    ? 'Đã hoàn tiền'
                    : (isCancelled ? 'Đã hủy' : 'Hết hạn'),
                badgeBg: isRefunded
                    ? const Color(0xFFE8F5E9)
                    : (isCancelled ? const Color(0xFFFFEBEE) : Colors.grey.shade200),
                badgeFg: isRefunded
                    ? const Color(0xFF2E7D32)
                    : (isCancelled ? const Color(0xFFC62828) : Colors.grey.shade800),
                orderId: orderId,
              ));
            }
          }
        }

        final nowUtc = DateTime.now().toUtc();
        final activeExtraPasses = <Map<String, dynamic>>[];

        for (final p in passes) {
          final orderId = (p['orderId'] ?? '').toString();
          if (representedOrderIds.contains(orderId)) continue;
          final expiresAt = DateTime.tryParse('${p['expiresAt'] ?? ''}');
          final isExpiredByTime = expiresAt != null && !expiresAt.toUtc().isAfter(nowUtc);
          if (p['isValid'] == true && !isExpiredByTime) {
            activeExtraPasses.add(p);
          } else {
            final museumName = _resolveMuseumName(p);
            expiredEntries.add((
              title: (p['productName'] ?? 'Gói thuyết minh số').toString(),
              subtitle: museumName.isNotEmpty
                  ? '$museumName · Hết hạn: ${_formatDateTime(p['expiresAt'])}'
                  : 'Hết hạn: ${_formatDateTime(p['expiresAt'])}',
              badgeLabel: 'Hết hạn',
              badgeBg: Colors.grey.shade200,
              badgeFg: Colors.grey.shade800,
              orderId: null,
            ));
          }
        }

        final hasActiveContent = activeQrOrders.isNotEmpty ||
            activeDigitalGroupOrders.isNotEmpty ||
            activeExtraPasses.isNotEmpty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Toolbar tinh gọn: Tiêu đề + Nhập mã nhóm + Tải lại
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'QR vé & Mã nhóm',
                      style: AppTextStyles.sectionTitle,
                    ),
                  ),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.deepBurgundy,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                    icon: const Icon(Icons.key_outlined, size: 15),
                    label: const Text(
                      'Nhập mã nhóm',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    onPressed: () async {
                      final accepted = await Navigator.of(context).push<bool>(
                        MaterialPageRoute<bool>(builder: (_) => const RedeemPassScreen()),
                      );
                      if (accepted == true && mounted) _refreshPassesAndOrders();
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 20, color: AppColors.deepBurgundy),
                    tooltip: (AppLocalizations.current.isEn ? 'Reload' : 'Tải lại'),
                    onPressed: _refreshPassesAndOrders,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),

            if (!hasActiveContent)
              const Notice('Hiện chưa có vé QR hoặc mã nhóm nào đang còn hiệu lực.')
            else ...[
              for (final item in activeQrOrders)
                _buildInlineQrTicketCard(item.order, item.ticket),
              for (final groupOrder in activeDigitalGroupOrders)
                _buildDigitalGroupOrderCard(groupOrder),
              for (final p in activeExtraPasses)
                _buildPassCard(p),
            ],

            if (pendingOrders.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Đơn hàng chờ thanh toán',
                style: AppTextStyles.sectionTitle,
              ),
              const SizedBox(height: 8),
              for (final po in pendingOrders)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  color: AppColors.antiqueIvory,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: AppColors.mutedGold),
                  ),
                  child: ListTile(
                    title: Text(
                      po['productName']?.toString() ?? 'Đơn hàng',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    subtitle: Text(
                      '${_formatPrice(po['amount'])} ${po['currency'] ?? 'VND'} · Ngày: ${_formatDateOnly(po['visitDate'])}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: AppColors.deepBurgundy),
                    onTap: () {
                      final oid = (po['id'] ?? '').toString();
                      if (oid.isEmpty) return;
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => OrderDetailScreen(orderId: oid),
                        ),
                      ).then((_) {
                        if (mounted) _refreshPassesAndOrders();
                      });
                    },
                  ),
                ),
            ],

            if (expiredEntries.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.antiqueIvory,
                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                      onTap: () => setState(
                        () => _showExpiredTickets = !_showExpiredTickets,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.history_toggle_off_rounded,
                              size: 18,
                              color: AppColors.secondaryText,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Vé đã hết hạn / Đã sử dụng (${expiredEntries.length})',
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.secondaryText,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Icon(
                              _showExpiredTickets
                                  ? Icons.keyboard_arrow_up_rounded
                                  : Icons.keyboard_arrow_down_rounded,
                              color: AppColors.secondaryText,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_showExpiredTickets) ...[
                      const Divider(height: 1, color: AppColors.border),
                      for (var i = 0; i < expiredEntries.length; i++) ...[
                        _buildExpiredRow(expiredEntries[i]),
                        if (i < expiredEntries.length - 1)
                          const Divider(height: 1, color: AppColors.border),
                      ],
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildExpiredRow(
    ({
      String title,
      String subtitle,
      String badgeLabel,
      Color badgeBg,
      Color badgeFg,
      String? orderId,
    }) entry,
  ) {
    return InkWell(
      onTap: entry.orderId == null
          ? null
          : () async {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => OrderDetailScreen(orderId: entry.orderId!),
                ),
              );
              if (mounted) _refreshPassesAndOrders();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.darkBrown,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    entry.subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: entry.badgeBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                entry.badgeLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: entry.badgeFg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDateOnly(dynamic raw) {
    if (raw == null) return '';
    final dt = DateTime.tryParse(raw.toString());
    if (dt == null) return raw.toString();
    final local = dt.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  String _formatDateTime(dynamic raw) {
    if (raw == null) return 'Không giới hạn';
    final dt = DateTime.tryParse(raw.toString());
    if (dt == null) return raw.toString();
    final local = dt.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} · ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildGroupKeyInlineBox(Map<String, dynamic> o) {
    final orderId = (o['id'] ?? '').toString();
    final seats = _asInt(o['seats'], fallback: 1);
    final cached = _groupKeysByOrderId[orderId];
    final isIssuing = _issuingGroupKeyIds.contains(orderId);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.antiqueIvory,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.group_outlined, size: 16, color: AppColors.deepBurgundy),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Mã vé nhóm ($seats người)',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.darkBrown,
                  ),
                ),
              ),
              if (cached != null)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  onPressed: isIssuing
                      ? null
                      : () => _issueOrRefreshGroupKey(orderId, confirmRotate: true),
                  child: const Text('Đổi mã', style: TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
          if (cached != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      cached.key,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sao chép mã nhóm',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.copy_rounded, size: 17, color: AppColors.deepBurgundy),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: cached.key));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Đã sao chép mã nhóm!')),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (cached.remainingClaims != null)
                  Text(
                    'Còn ${cached.remainingClaims} lượt kích hoạt',
                    style: const TextStyle(fontSize: 11.5, color: AppColors.secondaryText),
                  ),
                if (!_claimedOrderIds.contains(orderId))
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    ),
                    icon: const Icon(Icons.how_to_reg_outlined, size: 15),
                    label: const Text('Kích hoạt cho tôi', style: TextStyle(fontSize: 12)),
                    onPressed: () => _redeemGroupKeyInline(orderId, cached.key),
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.deepBurgundy,
                  side: const BorderSide(color: AppColors.mutedGold),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: isIssuing
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.key_rounded, size: 16),
                label: Text(
                  isIssuing ? 'Đang lấy mã nhóm…' : 'Lấy mã vé nhóm ($seats người)',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                onPressed: isIssuing ? null : () => _issueOrRefreshGroupKey(orderId),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDigitalGroupOrderCard(Map<String, dynamic> o) {
    final visitDate = _formatDateOnly(o['visitDate'] ?? o['createdAt']);
    final rawDate = (o['visitDate'] ?? '').toString().trim();
    final isScheduled = rawDate.length >= 10 &&
        rawDate.substring(0, 10).compareTo(_todayLocalYmd()) > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
        border: Border.all(color: AppColors.mutedGold, width: 1.2),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: AppColors.deepBurgundy,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(VisitorRadius.xl - 1),
                topRight: Radius.circular(VisitorRadius.xl - 1),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.groups_rounded, color: AppColors.mutedGold, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    o['productName']?.toString() ?? 'Gói nhóm thuyết minh số',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.antiqueIvory,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: isScheduled ? const Color(0xFFFFF8E1) : const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    isScheduled ? 'Chưa đến hiệu lực' : 'Đang hiệu lực',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: isScheduled ? const Color(0xFFF57F17) : const Color(0xFF2E7D32),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (visitDate.isNotEmpty)
                  Text(
                    'Ngày sử dụng: $visitDate',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.secondaryText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                _buildGroupKeyInlineBox(o),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: AppColors.deepBurgundy,
                    ),
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => OrderDetailScreen(orderId: o['id'].toString()),
                        ),
                      );
                      if (mounted) _refreshPassesAndOrders();
                    },
                    child: const Text('Chi tiết đơn'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineQrTicketCard(Map<String, dynamic> o, Map<String, dynamic> ticket) {
    final code = ticket['code']?.toString() ?? '';
    final visitDate = _formatDateOnly(ticket['visitDate'] ?? o['visitDate']);
    final quantity = ticket['quantity'] ?? o['seats'] ?? 1;
    final used = ticket['used'] ?? 0;
    final remaining = ticket['remaining'] ?? (_asInt(quantity) - _asInt(used));
    final canCheckIn = ticket['canCheckIn'] == true;
    final hasGroupKey = _isOrderGroupCapable(o);
    final shortCode = code.length > 36
        ? '${code.substring(0, 6)}•••${code.substring(code.length - 6)}'
        : code;

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
        border: Border.all(
          color: AppColors.mutedGold,
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepBurgundy.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: AppColors.deepBurgundy,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(VisitorRadius.xl - 1),
                topRight: Radius.circular(VisitorRadius.xl - 1),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.qr_code_2_rounded, color: AppColors.mutedGold, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    o['productName']?.toString() ?? 'Vé vào cổng bảo tàng',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: AppColors.antiqueIvory,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8F5E9),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      canCheckIn ? 'Hợp lệ' : 'Sắp tới',
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF2E7D32),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Direct QR Code (+ inline Group Key if combo/group order)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              children: [
                if (code.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: QrImageView(
                      data: code,
                      version: QrVersions.auto,
                      size: 155.0,
                      backgroundColor: Colors.white,
                    ),
                  )
                else
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Chưa có mã QR',
                      style: TextStyle(color: AppColors.secondaryText),
                    ),
                  ),
                const SizedBox(height: 10),
                if (code.isNotEmpty)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: code));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Đã sao chép mã vé!')),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.antiqueIvory,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              'Mã vé: $shortCode',
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                                color: AppColors.darkBrown,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.copy_rounded, size: 13, color: AppColors.deepBurgundy),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Ngày: $visitDate',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppColors.secondaryText, fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      'Còn $remaining / $quantity lượt',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ],
                ),
                if (hasGroupKey) _buildGroupKeyInlineBox(o),
                const Divider(height: 18, color: AppColors.border),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.deepBurgundy,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Quản lý & Hủy vé', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => OrderDetailScreen(orderId: o['id'].toString()),
                        ),
                      );
                      if (mounted) _refreshPassesAndOrders();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _resolveMuseumName(Map<String, dynamic> item) {
    final explicit = (item['museumName'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;
    final museumId = (item['museumId'] ?? '').toString().trim();
    if (museumId.isEmpty) return '';
    return AppServices.catalog.museums
            .where((m) => m.id == museumId)
            .firstOrNull
            ?.name ??
        'Bảo tàng #$museumId';
  }

  Widget _buildPassCard(Map<String, dynamic> p) {
    final rawId = (p['id'] ?? '').toString();
    final shortPassId = rawId.length > 8 ? '#${rawId.split('-').first.toUpperCase()}' : '#$rawId';
    final museumName = _resolveMuseumName(p);
    final nowUtc = DateTime.now().toUtc();
    final claimedAt = DateTime.tryParse('${p['claimedAt'] ?? ''}');
    final expiresAt = DateTime.tryParse('${p['expiresAt'] ?? ''}');
    final isExpiredByTime = expiresAt != null && !expiresAt.toUtc().isAfter(nowUtc);
    final isValid = p['isValid'] == true && !isExpiredByTime;
    final isScheduled = isValid && claimedAt != null && claimedAt.toUtc().isAfter(nowUtc);

    final String statusLabel;
    final Color badgeBg;
    final Color badgeBorder;
    final Color badgeFg;
    if (!isValid) {
      statusLabel = 'Hết hiệu lực';
      badgeBg = Colors.grey.shade100;
      badgeBorder = Colors.grey.shade300;
      badgeFg = Colors.grey.shade700;
    } else if (isScheduled) {
      statusLabel = 'Chưa đến hiệu lực';
      badgeBg = const Color(0xFFFFF8E1);
      badgeBorder = const Color(0xFFFFD54F);
      badgeFg = const Color(0xFFF57F17);
    } else {
      statusLabel = 'Đang có hiệu lực';
      badgeBg = const Color(0xFFE8F5E9);
      badgeBorder = const Color(0xFF2E7D32).withValues(alpha: 0.3);
      badgeFg = const Color(0xFF2E7D32);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
        border: Border.all(
          color: isValid
              ? AppColors.mutedGold.withValues(alpha: 0.6)
              : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.headphones_rounded,
                  size: 18,
                  color: isValid
                      ? AppColors.deepBurgundy
                      : AppColors.secondaryText,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'GÓI THUYẾT MINH SỐ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTextStyles.sansFamily,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 0,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: badgeBorder),
                    ),
                    child: Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: badgeFg,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 18, color: AppColors.border),
            Text(
              p['productName'] ?? 'Gói thuyết minh AI',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: AppColors.darkBrown,
              ),
            ),
            if (museumName.isNotEmpty) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(
                    Icons.museum_outlined,
                    size: 13.5,
                    color: AppColors.secondaryText,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      museumName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (claimedAt != null) ...[
              const SizedBox(height: 4),
              Text(
                'Hiệu lực từ: ${_formatDateTime(p['claimedAt'])}',
                style: TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 12,
                  fontWeight: isScheduled ? FontWeight.w600 : FontWeight.normal,
                  color: isScheduled ? const Color(0xFFF57F17) : AppColors.secondaryText,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Hết hạn: ${_formatDateTime(p['expiresAt'])}',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 12,
                color: AppColors.secondaryText,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.antiqueIvory,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                'Mã thẻ: $shortPassId',
                style: const TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.darkBrown,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 2. SERVICE CHECKOUT SCREEN: Bước 1 - Xác nhận đơn hàng & Tạo yêu cầu SePay
// ============================================================================
class ServiceCheckoutScreen extends StatefulWidget {
  const ServiceCheckoutScreen({
    super.key,
    required this.museumId,
    this.museumName,
    this.product = const {},
    this.offer,
    this.isAdmissionOrder = false,
    this.admissionProductId,
    this.digitalProductId,
    this.digitalCustomSeats,
    this.visitDate,
    this.quantity = 1,
    this.ticketName,
    this.ticketPrice = 0.0,
    this.initialCustomSeatsMode = false,
  });

  final String museumId;
  final String? museumName;
  final Map<String, dynamic> product;
  final dynamic offer;
  final bool isAdmissionOrder;
  final dynamic admissionProductId;
  final dynamic digitalProductId;
  final int? digitalCustomSeats;
  final DateTime? visitDate;
  final int quantity;
  final String? ticketName;
  final double ticketPrice;
  final bool initialCustomSeatsMode;

  @override
  State<ServiceCheckoutScreen> createState() => _ServiceCheckoutScreenState();
}

class _ServiceCheckoutScreenState extends State<ServiceCheckoutScreen> {
  DateTime _visitDate = DateTime.now();
  double _walletBalance = 0.0;
  bool _busy = false;
  bool _checkoutRetry = false;
  bool _checkoutConflict = false;
  String? _error;
  Map<String, dynamic>? _order, _payment;
  Map<String, dynamic>? _voucher;
  late String _checkoutRequestId;
  String? _submittedPayloadSignature;
  bool _useCustomSeats = false;
  late final TextEditingController _customSeatsCtrl;

  int get _baseSeats => ((_effectiveProduct['seats'] as num?)?.toInt() ?? 1).clamp(1, 1000);

  double get _unitDigitalPrice {
    final basePrice = (_effectiveProduct['price'] as num?)?.toDouble() ?? 0.0;
    return basePrice / _baseSeats;
  }

  int? get _parsedCustomSeats {
    final v = int.tryParse(_customSeatsCtrl.text.trim());
    if (v == null || v < 1 || v > 1000) return null;
    return v;
  }

  @override
  void initState() {
    super.initState();
    _checkoutRequestId = ScanRequest.uuid();
    _useCustomSeats = widget.initialCustomSeatsMode && !widget.isAdmissionOrder;
    _customSeatsCtrl = TextEditingController(text: '$_baseSeats');
    if (widget.visitDate != null) {
      _visitDate = widget.visitDate!;
    }
    _loadWallet();
  }

  @override
  void dispose() {
    _customSeatsCtrl.dispose();
    super.dispose();
  }

  void _resetCheckoutSession([VoidCallback? mutate]) {
    setState(() {
      mutate?.call();
      _checkoutRequestId = ScanRequest.uuid();
      _submittedPayloadSignature = null;
      _checkoutConflict = false;
      _checkoutRetry = false;
      _error = null;
    });
  }

  Future<void> _loadWallet() async {
    try {
      final res = await BackendApi.request('commerce/wallet/me');
      if (!mounted || res is! Map) return;
      final balances = res['balances'] as List?;
      Map? vnd;
      if (balances != null) {
        for (final b in balances) {
          if (b is Map && (b['currency']?.toString().toUpperCase() ?? '') == 'VND') {
            vnd = b;
            break;
          }
        }
        vnd ??= balances.isNotEmpty && balances.first is Map ? balances.first as Map : null;
      }
      final rawBal = vnd?['balance'] ?? vnd?['amount'] ?? res['balance'];
      if (mounted) {
        setState(() {
          _walletBalance = (rawBal as num?)?.toDouble() ?? 0.0;
        });
      }
    } catch (_) {
    }
  }

  Map<String, dynamic> get _effectiveProduct {
    if (widget.product.isNotEmpty) return widget.product;
    final item = widget.offer;
    if (item is Map<String, dynamic>) return item;
    if (item is Map) return Map<String, dynamic>.from(item);
    if (item is PremiumOffer) {
      return {
        'id': item.id,
        'name': item.name,
        'description': item.description,
        'price': item.price,
        'currency': 'VND',
        'kind': 'digital',
      };
    }
    return const {};
  }

  Future<void> _proceedToPayment() async {
    if (_busy || _checkoutConflict) return;
    final user = AppServices.auth.user;
    final name = (user?.name != null && user!.name.trim().isNotEmpty) ? user.name.trim() : 'Khách tham quan';
    final email = user?.email ?? '';

    final customSeats = (!widget.isAdmissionOrder && _useCustomSeats) ? _parsedCustomSeats : null;
    if (!widget.isAdmissionOrder && _useCustomSeats && customSeats == null) {
      setState(() => _error = 'Vui lòng nhập số lượng khách hợp lệ từ 1 đến 1000.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final dateStr = "${_visitDate.year.toString().padLeft(4, '0')}-${_visitDate.month.toString().padLeft(2, '0')}-${_visitDate.day.toString().padLeft(2, '0')}";
      Map<String, dynamic> order;

      if (_order != null) {
        order = _order!;
      } else {
        final productId = widget.isAdmissionOrder
            ? widget.admissionProductId
            : (() {
                final rawId = _effectiveProduct['id'];
                return rawId is int ? rawId : int.tryParse(rawId.toString()) ?? rawId;
              })();
        final payloadSignature = [
          widget.isAdmissionOrder ? 'admission:${widget.museumId}' : 'digital',
          productId,
          widget.digitalProductId,
          widget.digitalCustomSeats,
          widget.quantity,
          customSeats,
          dateStr,
          _voucher?['id'],
          name,
          email,
        ].join('|');
        if (_submittedPayloadSignature != null &&
            _submittedPayloadSignature != payloadSignature) {
          _checkoutRequestId = ScanRequest.uuid();
        }
        _submittedPayloadSignature = payloadSignature;

        if (widget.isAdmissionOrder) {
          // Đặt vé vào cổng / Đơn combo chung theo spec mới của BE
          final body = {
            'checkoutRequestId': _checkoutRequestId,
            'productId': productId,
            if (widget.digitalProductId != null) 'digitalProductId': widget.digitalProductId,
            if (widget.digitalProductId != null && widget.digitalCustomSeats != null)
              'customSeats': widget.digitalCustomSeats,
            'visitDate': dateStr,
            'quantity': widget.quantity,
            if (_voucher != null) 'voucherId': _voucher!['id'],
            'buyerName': name,
            'buyerDetails': {
              'email': email,
            },
          };
          final res = await BackendApi.request(
            'commerce/museums/${widget.museumId}/admission-orders',
            method: 'POST',
            body: body,
          );
          order = Map<String, dynamic>.from(res as Map);
        } else {
          // Đặt riêng gói số (hỗ trợ customSeats khi số lượng đoàn không khớp gói có sẵn)
          final res = await BackendApi.request(
            'commerce/orders',
            method: 'POST',
            body: {
              'checkoutRequestId': _checkoutRequestId,
              'productId': productId,
              'visitDate': dateStr,
              'customSeats': ?customSeats,
              'buyerName': name,
              if (_voucher != null) 'voucherId': _voucher!['id'],
              'buyerDetails': {
                'email': email,
              },
            },
          );
          order = Map<String, dynamic>.from(res as Map);
        }
      }

      if (!mounted) return;
      setState(() {
        _order = order;
        _submittedPayloadSignature = null;
        _checkoutConflict = false;
        _checkoutRetry = false;
      });

      // 2. Khởi tạo thanh toán ưu tiên ví SePay
      final paymentData = await BackendApi.request(
        'commerce/orders/${order['id']}/payments/sepay',
        method: 'POST',
        body: {},
      );
      final payment = Map<String, dynamic>.from(paymentData as Map);

      if (!mounted) return;
      setState(() => _payment = payment);

      // 3. Xử lý trường hợp đã thanh toán xong bằng ví (paidFromWallet: true hoặc status: 'succeeded')
      final isPaidFromWallet = payment['paidFromWallet'] == true ||
          (payment['status'] == 'succeeded' &&
              (payment['qrUrl'] == null || payment['qrUrl'].toString().isEmpty));

      if (isPaidFromWallet) {
        if (!mounted) return;
        HapticFeedback.mediumImpact();
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PaymentSuccessScreen(
              order: {
                ...order,
                'status': 'paid',
              },
              museumId: widget.museumId,
            ),
          ),
        );
        return;
      }

      // 4. Điều hướng sang màn hình thanh toán VietQR chuyên biệt nếu có qrUrl
      final qr = (payment['qrUrl'] ?? payment['qrCodeUrl'] ?? '').toString();
      if (qr.isNotEmpty) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => VietQRPaymentScreen(
              order: order,
              payment: payment,
              museumId: widget.museumId,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        final rawMessage = e.toString().replaceFirst('Exception: ', '');
        setState(() {
          if (_order == null && e is BackendResponseException && e.statusCode == 409) {
            final isDuplicatePaidOrder = rawMessage.toLowerCase().contains('đã đặt và thanh toán');
            _checkoutConflict = !isDuplicatePaidOrder;
            _checkoutRetry = false;
            _error = isDuplicatePaidOrder
                ? '$rawMessage Vui lòng chọn ngày tham quan khác hoặc xem lại đơn hàng trong mục Vé của tôi.'
                : '$rawMessage Vui lòng khởi tạo phiên đặt đơn mới để tiếp tục.';
          } else if (_order == null &&
              (e is! BackendResponseException || e.statusCode >= 500)) {
            _checkoutConflict = false;
            _checkoutRetry = true;
            _error = '$rawMessage (Mã phiên được giữ nguyên để tránh trùng đơn khi thử lại.)';
          } else {
            _checkoutConflict = false;
            _checkoutRetry = false;
            _error = rawMessage;
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _effectiveProduct;
    final ticketSubtotal = widget.isAdmissionOrder ? (widget.ticketPrice * widget.quantity) : 0.0;
    final customSeatsVal = (!widget.isAdmissionOrder && _useCustomSeats) ? _parsedCustomSeats : null;
    final effectiveSeats = (!widget.isAdmissionOrder && _useCustomSeats)
        ? (customSeatsVal ?? 0)
        : _baseSeats;
    final digitalSubtotal = (widget.isAdmissionOrder && widget.digitalProductId == null)
        ? 0.0
        : (widget.isAdmissionOrder && widget.digitalCustomSeats != null)
            ? (_unitDigitalPrice * widget.digitalCustomSeats!).roundToDouble()
            : (!widget.isAdmissionOrder && _useCustomSeats)
                ? (_unitDigitalPrice * effectiveSeats).roundToDouble()
                : ((p['price'] as num?)?.toDouble() ?? 0.0);
    final voucher = _voucher;
    final eligibleSubtotal = voucher?['target'] == 'ticket' ? ticketSubtotal : digitalSubtotal;
    final value = (voucher?['discountValue'] as num?) ?? 0;
    final discount = (_order?['voucherDiscount'] as num?) ?? (voucher?['discountType'] == 'percent'
        ? (eligibleSubtotal * value / 100).round()
        : value).clamp(0, eligibleSubtotal);
    final totalAmount = (_order?['amount'] as num?)?.toDouble() ??
        ticketSubtotal + digitalSubtotal - discount;

    return MuseumPage(
      back: true,
      title: 'Xác nhận đơn hàng',
      eyebrow: 'Bước 1/2',
      children: [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.museumName ?? AppServices.catalog.museumName(widget.museumId),
                style: AppTextStyles.caption.copyWith(color: AppColors.mutedGold, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                widget.isAdmissionOrder
                    ? '${widget.ticketName ?? 'Vé vào cổng'}${widget.digitalProductId != null ? ' + Gói thuyết minh AI' : ''}'
                    : (p['name']?.toString() ?? 'Dịch vụ bảo tàng'),
                style: AppTextStyles.sectionTitle,
              ),
              const Divider(height: 24),

              if (widget.isAdmissionOrder) ...[
                _buildDetailRow(
                  'Vé vào cổng:',
                  '${widget.ticketName ?? 'Vé tiêu chuẩn'} x ${widget.quantity} người',
                ),
                _buildDetailRow(
                  'Tiền vé cổng:',
                  '${_formatPrice(ticketSubtotal)} VND',
                ),
                if (widget.digitalProductId != null) ...[
                  _buildDetailRow(
                    'Gói kèm theo:',
                    widget.digitalCustomSeats != null
                        ? '${p['name'] as String? ?? 'Gói thuyết minh AI & 3D'} (${widget.digitalCustomSeats} người - Tùy chỉnh)'
                        : (p['name'] as String? ?? 'Gói thuyết minh AI & 3D'),
                  ),
                  _buildDetailRow(
                    'Tiền gói số:',
                    '${_formatPrice(digitalSubtotal)} VND',
                  ),
                ],
              ] else ...[
                _buildDetailRow('Gói dịch vụ:', p['name'] as String? ?? 'Dịch vụ bảo tàng'),
                _buildDetailRow(
                  'Số người áp dụng:',
                  _useCustomSeats
                      ? '${customSeatsVal ?? '—'} người (Tùy chỉnh)'
                      : '$_baseSeats người',
                ),
                _buildDetailRow('Thời hạn dịch vụ:', '${p['validityHours'] ?? 24} giờ tính từ ngày tham quan'),
                if (_order == null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppColors.antiqueIvory,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _useCustomSeats ? AppColors.deepBurgundy : AppColors.mutedGold.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Tùy chỉnh số lượng đoàn',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.darkBrown),
                                  ),
                                  Text(
                                    'Đơn giá: ${_formatPrice(_unitDigitalPrice)} VND/người',
                                    style: const TextStyle(fontSize: 11.5, color: AppColors.secondaryText),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _useCustomSeats,
                              activeThumbColor: AppColors.deepBurgundy,
                              onChanged: _busy
                                  ? null
                                  : (val) => _resetCheckoutSession(() {
                                        _useCustomSeats = val;
                                        if (val && _parsedCustomSeats == null) {
                                          _customSeatsCtrl.text = '$_baseSeats';
                                        }
                                      }),
                            ),
                          ],
                        ),
                        if (_useCustomSeats) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Giảm',
                                onPressed: _busy || (customSeatsVal ?? 1) <= 1
                                    ? null
                                    : () {
                                        final next = ((customSeatsVal ?? _baseSeats) - 1).clamp(1, 1000);
                                        _customSeatsCtrl.text = '$next';
                                        _resetCheckoutSession();
                                      },
                                icon: const Icon(Icons.remove_circle_outline, color: AppColors.deepBurgundy),
                              ),
                              Expanded(
                                child: TextField(
                                  controller: _customSeatsCtrl,
                                  enabled: !_busy,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    hintText: '1 - 1000',
                                    suffixText: 'người',
                                    border: OutlineInputBorder(),
                                    contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                  onChanged: (_) => _resetCheckoutSession(),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Tăng',
                                onPressed: _busy || (customSeatsVal ?? 1) >= 1000
                                    ? null
                                    : () {
                                        final next = ((customSeatsVal ?? _baseSeats) + 1).clamp(1, 1000);
                                        _customSeatsCtrl.text = '$next';
                                        _resetCheckoutSession();
                                      },
                                icon: const Icon(Icons.add_circle_outline, color: AppColors.deepBurgundy),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            customSeatsVal == null
                                ? 'Vui lòng nhập số nguyên từ 1 đến 1000.'
                                : customSeatsVal > 1
                                    ? 'Gồm 1 pass cho người mua và mã nhóm đủ cho ${customSeatsVal - 1} thành viên còn lại.'
                                    : 'Gồm 1 pass cho người mua.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: customSeatsVal == null ? AppColors.deepBurgundy : AppColors.secondaryText,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],

              const SizedBox(height: 10),

              // Bộ chọn ngày tham quan
              InkWell(
                onTap: (_busy || _order != null)
                    ? null
                    : () async {
                        final now = DateTime.now();
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _visitDate.isBefore(now) ? now : _visitDate,
                          firstDate: DateTime(now.year, now.month, now.day),
                          lastDate: now.add(const Duration(days: 365)),
                          helpText: 'CHỌN NGÀY THAM QUAN',
                          cancelText: 'HỦY',
                          confirmText: 'CHỌN NGÀY',
                        );
                        if (picked != null && mounted && picked != _visitDate) {
                          _resetCheckoutSession(() => _visitDate = picked);
                        }
                      },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.antiqueIvory,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.mutedGold),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_month_outlined, size: 20, color: AppColors.deepBurgundy),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text((AppLocalizations.current.isEn ? 'Visit date' : 'Ngày tham quan:'), style: TextStyle(fontSize: 11, color: AppColors.secondaryText)),
                            const SizedBox(height: 2),
                            Text(
                              '${_visitDate.day.toString().padLeft(2, '0')}/${_visitDate.month.toString().padLeft(2, '0')}/${_visitDate.year}',
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.darkBrown),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text('Đổi ngày', textAlign: TextAlign.end, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.deepBurgundy)),
                      ),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, size: 16, color: AppColors.deepBurgundy),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              _buildDetailRow(
                'Hình thức thanh toán:',
                'Ưu tiên Ví · VietQR tự động (SePay)',
              ),
              const Divider(height: 24),
              const Text('CHI TIẾT THANH TOÁN', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.deepBurgundy, letterSpacing: 0.5)),
              if (_order == null)
                Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(voucher?['name'] as String? ?? 'Chọn voucher'),
                  leading: const Icon(Icons.local_offer_outlined),
                  trailing: voucher == null ? null : IconButton(
                    tooltip: 'Bỏ áp dụng voucher',
                    onPressed: _busy ? null : () => _resetCheckoutSession(() => _voucher = null),
                    icon: const Icon(Icons.close),
                  ),
                  onTap: _busy ? null : () async {
                    final selected = await Navigator.of(context).push<Map<String, dynamic>>(
                      MaterialPageRoute(builder: (_) => VoucherScreen(
                        museumId: widget.museumId,
                        ticketEligible: ticketSubtotal > 0,
                        digitalEligible: digitalSubtotal > 0,
                      )),
                    );
                    if (mounted && selected != null && selected['id'] != _voucher?['id']) {
                      _resetCheckoutSession(() => _voucher = selected);
                    }
                  },
                  ),
                ),
              if (discount > 0)
                _buildDetailRow('Giảm từ voucher:', '- ${_formatPrice(discount)} VND'),
              const SizedBox(height: 8),
              _buildDetailRow(
                'Tổng tiền dịch vụ:',
                '${_formatPrice(totalAmount)} VND',
              ),
              if (_walletBalance > 0) ...[
                _buildDetailRow(
                  'Khấu trừ từ Ví hoàn tiền:',
                  '- ${_formatPrice(_walletBalance >= totalAmount ? totalAmount : _walletBalance)} VND',
                  valueColor: const Color(0xFF2E7D32),
                ),
              ],
              const Divider(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _walletBalance >= totalAmount ? 'Thanh toán từ ví:' : 'Cần thanh toán (VietQR):',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.darkBrown),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_formatPrice((totalAmount - (_walletBalance >= totalAmount ? totalAmount : _walletBalance)).clamp(0.0, double.infinity))} VND',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.deepBurgundy,
                    ),
                  ),
                ],
              ),
              if (_walletBalance >= totalAmount)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFA5D6A7)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.check_circle_outline, size: 16, color: Color(0xFF2E7D32)),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Ví đủ trả 100%. Không cần chuyển khoản ngân hàng.',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Color(0xFF2E7D32)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),

        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Material(
            color: const Color(0xFFFDFBF7),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(VisitorRadius.lg),
              side: BorderSide(color: AppColors.mutedGold.withValues(alpha: 0.4)),
            ),
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                leading: const Icon(Icons.shield_outlined, size: 18, color: AppColors.deepBurgundy),
                title: const Text(
                  'Chính sách hoàn tiền · Hoàn 100% trước 3 ngày',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: AppColors.deepBurgundy,
                  ),
                ),
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.isAdmissionOrder
                          ? '• Hủy trước ≥ 3 ngày: Hoàn 100% vào Ví.\n'
                            '• Hủy trước 2 ngày: Hoàn 50%.\n'
                            '• Hủy trong vòng 1 ngày hoặc đã check-in: 0%.'
                          : '• Hủy trước ≥ 3 ngày: Hoàn 100% vào Ví.\n'
                            '• Hủy trước 2 ngày: Hoàn 50%.\n'
                            '• Hủy trong vòng 1 ngày: 0%.',
                      style: const TextStyle(fontSize: 11.5, color: AppColors.secondaryText, height: 1.5),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_error != null) ...[
          Notice(_error!),
          const SizedBox(height: 12),
        ],
        if (_payment != null) ...[
          Notice(
            'Yêu cầu thanh toán: ${_payment!['status']}. Chờ xác nhận từ hệ thống; ứng dụng chưa kích hoạt dịch vụ.',
          ),
          const SizedBox(height: 12),
        ],
        PrimaryButton(
          label: _busy
              ? 'Đang gửi…'
              : _checkoutConflict
                  ? 'Khởi tạo phiên đặt đơn mới'
                  : _order != null
                      ? 'Thử lại yêu cầu thanh toán'
                      : _checkoutRetry
                          ? 'Thử lại tạo đơn'
                          : _walletBalance >= totalAmount
                              ? 'Thanh toán ngay bằng ví'
                              : 'Tạo đơn và yêu cầu thanh toán',
          icon: _checkoutConflict
              ? Icons.refresh
              : _walletBalance >= totalAmount && _order == null && !_checkoutRetry
                  ? Icons.account_balance_wallet_outlined
                  : Icons.qr_code_2,
          onPressed: _busy
              ? null
              : _checkoutConflict
                  ? _resetCheckoutSession
                  : _proceedToPayment,
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: const TextStyle(color: AppColors.secondaryText, fontSize: 13))),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: valueColor ?? AppColors.darkBrown,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 3. VIETQR PAYMENT SCREEN: Bước 2 - Quét mã SePay, Polling & Đếm ngược
// ============================================================================
class VietQRPaymentScreen extends StatefulWidget {
  const VietQRPaymentScreen({
    super.key,
    required this.order,
    required this.payment,
    required this.museumId,
  });

  final Map<String, dynamic> order;
  final Map<String, dynamic> payment;
  final String museumId;

  @override
  State<VietQRPaymentScreen> createState() => _VietQRPaymentScreenState();
}

class _VietQRPaymentScreenState extends State<VietQRPaymentScreen> {
  Timer? _countdownTimer;
  Timer? _pollTimer;
  int _remainingSeconds = 900; // 15 phút đếm ngược
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _startCountdown();
    _startAutoPolling();
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_remainingSeconds <= 1) {
        timer.cancel();
        _pollTimer?.cancel();
        _onTimeout();
      } else {
        setState(() => _remainingSeconds--);
      }
    });
  }

  void _startAutoPolling() {
    // Tự động kiểm tra trạng thái mỗi 3 giây
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _checkPaymentStatus(silent: true);
    });
  }

  Future<void> _checkPaymentStatus({bool silent = false}) async {
    if (_checking) return;
    _checking = true;
    if (!silent && mounted) setState(() {});

    try {
      final orderId = widget.order['id'].toString();
      final orders = await BackendApi.list('commerce/orders/me');
      final current = orders.firstWhere(
        (o) => o['id'].toString() == orderId,
        orElse: () => <String, dynamic>{},
      );

      if (current['status'] == 'paid') {
        _countdownTimer?.cancel();
        _pollTimer?.cancel();
        if (!mounted) return;

        HapticFeedback.mediumImpact();
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => PaymentSuccessScreen(
              order: current,
              museumId: widget.museumId,
            ),
          ),
        );
        return;
      }
    } catch (_) {
      // Bỏ qua lỗi mạng chập chờn khi polling ngầm
    } finally {
      _checking = false;
      if (mounted && !silent) {
        setState(() {});
      }
    }
  }

  void _onTimeout() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PaymentFailureScreen(
          reason: 'Mã thanh toán VietQR đã hết hạn sau 15 phút. Vui lòng tạo đơn mới.',
          museumId: widget.museumId,
        ),
      ),
    );
  }

  String _formatTimer(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.lightImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Đã sao chép $label: $text'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Backend trả về qrUrl (hoặc qrCodeUrl nếu có proxy)
    final rawQrUrl = (widget.payment['qrUrl'] ?? widget.payment['qrCodeUrl'] ?? '').toString();
    // Trên môi trường Web, proxy qua Vite /vietqr để vượt rào cản CORS của trình duyệt trên CanvasKit
    String qrUrl = rawQrUrl;
    if (kIsWeb && rawQrUrl.startsWith('https://vietqr.app')) {
      final proxied = rawQrUrl.replaceFirst('https://vietqr.app', '/vietqr');
      qrUrl = Uri.base.resolve(proxied).toString();
    }
    final bank = widget.payment['bank'] ?? 'TPBank';
    final accountNumber = widget.payment['accountNumber'] ?? '11140845389';
    final transferContent = widget.payment['transferContent'] ?? 'SMGS';

    final orderAmount = (widget.order['amount'] as num?)?.toDouble() ?? 0.0;
    final dueAmount = (widget.payment['amount'] as num?)?.toDouble() ?? orderAmount;
    final currency = widget.payment['currency']?.toString() ?? widget.order['currency']?.toString() ?? 'VND';
    final walletPaid = orderAmount > dueAmount ? (orderAmount - dueAmount) : 0.0;

    return MuseumPage(
      back: true,
      title: 'Cổng thanh toán VietQR',
      eyebrow: 'Bước 2/2',
      children: [
        // Đồng hồ đếm ngược
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _remainingSeconds < 180 ? Colors.red.shade100 : AppColors.card,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _remainingSeconds < 180 ? Colors.red : AppColors.mutedGold,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.timer_outlined,
                size: 18,
                color: _remainingSeconds < 180 ? Colors.red : AppColors.deepBurgundy,
              ),
              const SizedBox(width: 8),
              Text(
                'Mã QR có hiệu lực trong: ',
                style: TextStyle(
                  fontSize: 13,
                  color: _remainingSeconds < 180 ? Colors.red.shade900 : AppColors.secondaryText,
                ),
              ),
              Text(
                _formatTimer(_remainingSeconds),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: _remainingSeconds < 180 ? Colors.red : AppColors.deepBurgundy,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (walletPaid > 0) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.5)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Tổng đơn hàng:', style: TextStyle(fontSize: 12.5, color: AppColors.secondaryText)),
                    Text('${_formatPrice(orderAmount)} $currency', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Đã khấu trừ từ ví:', style: TextStyle(fontSize: 12.5, color: Color(0xFF2E7D32))),
                    Text('-${_formatPrice(walletPaid)} $currency', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF2E7D32))),
                  ],
                ),
                const Divider(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Cần chuyển khoản VietQR:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.deepBurgundy)),
                    Text('${_formatPrice(dueAmount)} $currency', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: AppColors.deepBurgundy)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Thẻ chứa mã QR SePay (Phương án 1: Giữ Poster VietQR + 2 nút Quick-Copy 1 chạm)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.mutedGold, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: AppColors.darkBrown.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.deepBurgundy,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'SEPAY · VIETQR TỰ ĐỘNG',
                  style: TextStyle(
                    color: AppColors.antiqueIvory,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(VisitorRadius.md),
                child: qrUrl.isNotEmpty
                    ? Image.network(
                        qrUrl,
                        height: 330,
                        fit: BoxFit.contain,
                        loadingBuilder: (ctx, child, progress) {
                          if (progress == null) return child;
                          return const SizedBox(
                            height: 250,
                            child: Center(child: CircularProgressIndicator()),
                          );
                        },
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(20),
                          child: Icon(
                            Icons.qr_code_2,
                            size: 120,
                            color: AppColors.darkBrown,
                          ),
                        ),
                      )
                    : const Icon(Icons.qr_code_2, size: 120, color: AppColors.darkBrown),
              ),
              const SizedBox(height: 14),

              // Dẫn hướng sao chép nhanh
              Row(
                children: [
                  Icon(Icons.touch_app_outlined, size: 15, color: AppColors.mutedGold),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Chạm để sao chép nhanh thông tin thanh toán:',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Quick-Copy Pill: Số tiền
              _buildQuickCopyPill(
                icon: Icons.payments_outlined,
                label: 'Số tiền chuyển khoản',
                value: '${_formatPrice(dueAmount)} $currency',
                onCopy: () => _copy(dueAmount.toStringAsFixed(0), 'số tiền chuyển khoản'),
              ),

              // Quick-Copy Pill: STK
              _buildQuickCopyPill(
                icon: Icons.credit_card_outlined,
                label: 'Số tài khoản ($bank)',
                value: accountNumber as String,
                onCopy: () => _copy(accountNumber, 'số tài khoản'),
              ),

              // Quick-Copy Pill: Nội dung CK (Bắt buộc chính xác)
              _buildQuickCopyPill(
                icon: Icons.receipt_long_outlined,
                label: 'Nội dung chuyển khoản (bắt buộc chính xác)',
                value: transferContent as String,
                highlight: true,
                onCopy: () => _copy(transferContent, 'nội dung chuyển khoản'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        const Notice(
          'Mở ứng dụng ngân hàng bất kỳ để quét mã QR, hoặc sao chép chính xác số tài khoản và nội dung chuyển khoản trên.',
        ),

        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.4)),
          ),
          child: const Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.deepBurgundy),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Hệ thống tự động kích hoạt vé & dịch vụ ngay khi nhận được biến động số dư ngân hàng.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.deepBurgundy,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SecondaryButton(
          label: 'Hủy đơn hàng này',
          onPressed: () {
            final nav = Navigator.of(context);
            final scaffoldMessenger = ScaffoldMessenger.of(context);
            showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Hủy đơn hàng?'),
                content: const Text(
                  'Bạn có chắc chắn muốn hủy đơn hàng này không? Bất kỳ khoản tiền nào đã cấn trừ từ ví cho đơn hàng này sẽ được hoàn trả lại vào ví của bạn.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('Tiếp tục thanh toán'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Hủy đơn', style: TextStyle(color: Colors.red)),
                  ),
                ],
              ),
            ).then((confirmed) async {
              if (confirmed == true && mounted) {
                final orderId = widget.order['id'].toString();
                try {
                  final res = await BackendApi.request(
                    'commerce/orders/$orderId/cancel',
                    method: 'POST',
                  );
                  final msg = res is Map ? res['message']?.toString() ?? 'Đã hủy đơn hàng.' : 'Đã hủy đơn hàng.';
                  scaffoldMessenger.showSnackBar(SnackBar(content: Text(msg)));
                  nav.pop();
                } catch (e) {
                  scaffoldMessenger.showSnackBar(
                    SnackBar(content: Text(BackendApi.formatErrorMessage(e))),
                  );
                }
              }
            });
          },
        ),
      ],
    );
  }

  Widget _buildQuickCopyPill({
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onCopy,
    bool highlight = false,
  }) {
    return InkWell(
      onTap: onCopy,
      borderRadius: BorderRadius.circular(VisitorRadius.md),
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: highlight ? AppColors.antiqueIvory : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(VisitorRadius.md),
          border: Border.all(
            color: highlight ? AppColors.mutedGold : Colors.grey.shade300,
            width: highlight ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: highlight ? AppColors.deepBurgundy : AppColors.darkBrown,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.secondaryText,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      fontFamily: highlight ? 'monospace' : null,
                      color: highlight ? AppColors.deepBurgundy : AppColors.darkBrown,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: highlight
                    ? AppColors.deepBurgundy
                    : AppColors.darkBrown.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.copy_rounded,
                    size: 13,
                    color: highlight ? AppColors.antiqueIvory : AppColors.darkBrown,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Sao chép',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: highlight ? AppColors.antiqueIvory : AppColors.darkBrown,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// 4. PAYMENT SUCCESS SCREEN: Thông báo thành công, Thẻ vé & Chia sẻ nhóm
// ============================================================================
class PaymentSuccessScreen extends StatefulWidget {
  const PaymentSuccessScreen({
    super.key,
    required this.order,
    required this.museumId,
  });

  final Map<String, dynamic> order;
  final String museumId;

  @override
  State<PaymentSuccessScreen> createState() => _PaymentSuccessScreenState();
}

class _PaymentSuccessScreenState extends State<PaymentSuccessScreen> {
  String? _groupKey;
  int? _remainingPasses;
  bool _loadingKey = false;
  String? _redeemMsg;

  @override
  void initState() {
    super.initState();
    final seats = widget.order['seats'] ?? 1;
    final kind = widget.order['productKind']?.toString() ?? '';
    final hasActiveDigital =
        kind != 'admission' && widget.order['digitalCancelledAt'] == null;
    if (hasActiveDigital && (seats is num ? seats > 1 : false)) {
      _loadGroupKey();
    }
  }

  Future<void> _loadGroupKey() async {
    setState(() => _loadingKey = true);
    try {
      final res = await BackendApi.request(
        'commerce/orders/${widget.order['id']}/group-key',
        method: 'POST',
        body: {},
      );
      if (mounted) {
        final key = res['key']?.toString() ?? '';
        final rawRemaining = res['remainingClaims'] ?? res['remaining'];
        final remaining = rawRemaining is int
            ? rawRemaining
            : int.tryParse('$rawRemaining');
        if (key.isNotEmpty) {
          await GroupKeyStore.save(
            widget.order['id'].toString(),
            key: key,
            remainingClaims: remaining,
          );
        }
        if (!mounted) return;
        setState(() {
          _groupKey = key.isNotEmpty ? key : null;
          _remainingPasses = remaining;
        });
      }
    } catch (_) {}
    finally {
      if (mounted) setState(() => _loadingKey = false);
    }
  }

  Future<void> _redeemForSelf() async {
    if (_groupKey == null) return;
    try {
      await BackendApi.request(
        'commerce/passes/redeem',
        method: 'POST',
        body: {'key': _groupKey},
      );
      if (mounted) {
        setState(() => _redeemMsg = 'Đã kích hoạt vé thành công cho tài khoản của bạn!');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _redeemMsg = BackendApi.formatErrorMessage(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final seats = o['seats'] ?? 1;
    final kind = o['productKind']?.toString() ?? '';
    final hasGroupKeySection =
        kind != 'admission' &&
        o['digitalCancelledAt'] == null &&
        (seats is num ? seats > 1 : false);
    final rawOrderId = (o['id'] ?? '').toString();
    final shortOrderId = rawOrderId.length > 8
        ? '#${rawOrderId.split('-').first.toUpperCase()}'
        : rawOrderId;

    return MuseumPage(
      back: false,
      title: 'Thanh toán thành công',
      eyebrow: 'Chúc mừng',
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.green.shade50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.green.shade300),
          ),
          child: Column(
            children: [
              Icon(Icons.check_circle, size: 64, color: Colors.green.shade700),
              const SizedBox(height: 12),
              const Text(
                'GIAO DỊCH HOÀN TẤT',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Colors.green,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Dịch vụ của bạn đã được kích hoạt trên toàn hệ thống bảo tàng.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Thông tin gói dịch vụ', style: AppTextStyles.cardTitle),
              const Divider(height: 20),
              _row('Gói đã mua:', o['productName']?.toString() ?? 'Dịch vụ bảo tàng'),
              _row('Số tiền:', '${_formatPrice(o['amount'])} ${o['currency'] ?? 'VND'}'),
              _row('Mã đơn hàng:', shortOrderId),
              _row('Thời hạn:', '${o['validityHours'] ?? 24} giờ'),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Nếu là gói số nhóm nhiều người
        if (hasGroupKeySection) ...[
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.group, color: AppColors.deepBurgundy, size: 20),
                    const SizedBox(width: 8),
                    Text('Mã vé nhóm ($seats người)', style: AppTextStyles.cardTitle),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Gói này bao gồm quyền tham quan cho nhiều người. Hãy chia sẻ mã nhóm này cho bạn bè đi cùng để họ kích hoạt vé:',
                  style: AppTextStyles.caption,
                ),
                const SizedBox(height: 12),
                if (_loadingKey)
                  const Center(child: CircularProgressIndicator())
                else if (_groupKey != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.mutedGold),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: SelectableText(
                            _groupKey!,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy, color: AppColors.deepBurgundy),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: _groupKey!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Đã sao chép mã nhóm!')),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  if (_remainingPasses != null) ...[
                    const SizedBox(height: 6),
                    Text('Còn lại: $_remainingPasses lượt nhận vé', style: AppTextStyles.caption),
                  ],
                  const SizedBox(height: 10),
                  TextButton.icon(
                    icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                    label: const Text('Kích hoạt 1 vé cho tài khoản này ngay'),
                    onPressed: _redeemForSelf,
                  ),
                  if (_redeemMsg != null)
                    Text(
                      _redeemMsg!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _redeemMsg!.contains('thành công') ? Colors.green : Colors.red,
                      ),
                    ),
                ] else ...[
                  TextButton(
                    onPressed: _loadGroupKey,
                    child: const Text('Lấy lại mã nhóm'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        PrimaryButton(
          label: 'Xem vé & Mã QR vào cổng',
          icon: Icons.qr_code_2_rounded,
          onPressed: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => OrderDetailScreen(orderId: widget.order['id'].toString()),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SecondaryButton(
          label: (AppLocalizations.current.isEn ? 'My tickets' : 'Vé của tôi'),
          onPressed: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(builder: (_) => const PurchasedServicesScreen()),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          child: const Text('Quay về trang khám phá', style: TextStyle(color: AppColors.secondaryText)),
          onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.secondaryText, fontSize: 13)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// 5. PAYMENT FAILURE SCREEN: Thông báo hết hạn hoặc giao dịch thất bại
// ============================================================================
class PaymentFailureScreen extends StatelessWidget {
  const PaymentFailureScreen({
    super.key,
    required this.reason,
    required this.museumId,
  });

  final String reason;
  final String museumId;

  @override
  Widget build(BuildContext context) {
    return MuseumPage(
      back: true,
      title: 'Chưa hoàn tất thanh toán',
      eyebrow: 'Thông báo',
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.red.shade50,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.red.shade200),
          ),
          child: Column(
            children: [
              Icon(Icons.error_outline, size: 64, color: Colors.red.shade700),
              const SizedBox(height: 12),
              Text(
                'THANH TOÁN CHƯA THÀNH CÔNG',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.red.shade800,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                reason,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.secondaryText, fontSize: 13),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          label: 'Xem danh sách gói dịch vụ',
          icon: Icons.refresh,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(height: 8),
        SecondaryButton(
          label: 'Về trang chủ bảo tàng',
          onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
        ),
      ],
    );
  }
}

class _ServicesPagePainter extends CustomPainter {
  const _ServicesPagePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final maroon = Paint()..color = const Color(0xFF682A29);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(w * 0.34, 0)
        ..cubicTo(w * 0.29, 52, w * 0.1, 24, 0, 60)
        ..close(),
      maroon,
    );

    final x = w - 28;
    canvas.drawPath(
      Path()
        ..moveTo(x, 56)
        ..quadraticBezierTo(x, 63, x + 8, 64)
        ..quadraticBezierTo(x, 64, x, 73)
        ..quadraticBezierTo(x, 65, x - 8, 64)
        ..quadraticBezierTo(x, 63, x, 56),
      Paint()..color = const Color(0xFFD3A375),
    );
  }

  @override
  bool shouldRepaint(_ServicesPagePainter oldDelegate) => false;
}

class _TicketStubBadgePainter extends CustomPainter {
  const _TicketStubBadgePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = 10.0;
    final notchR = 4.5;
    final midY = h / 2;

    final path = Path()
      ..moveTo(r, 0)
      ..lineTo(w - r, 0)
      ..quadraticBezierTo(w, 0, w, r)
      ..lineTo(w, midY - notchR)
      ..arcToPoint(
        Offset(w, midY + notchR),
        radius: Radius.circular(notchR),
        clockwise: false,
      )
      ..lineTo(w, h - r)
      ..quadraticBezierTo(w, h, w - r, h)
      ..lineTo(r, h)
      ..quadraticBezierTo(0, h, 0, h - r)
      ..lineTo(0, midY + notchR)
      ..arcToPoint(
        Offset(0, midY - notchR),
        radius: Radius.circular(notchR),
        clockwise: false,
      )
      ..lineTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..close();

    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TicketStubBadgePainter oldDelegate) => oldDelegate.color != color;
}
