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
  const ServicesScreen({super.key, this.museumName, this.museumId});
  final String? museumName, museumId;

  @override
  Widget build(BuildContext context) => ServicesHubScreen(
        initialTab: 0,
        museumName: museumName,
        museumId: museumId,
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
  });

  final int initialTab;
  final String? museumName, museumId;

  @override
  State<ServicesHubScreen> createState() => _ServicesHubScreenState();
}

class _ServicesHubScreenState extends State<ServicesHubScreen> {
  late final int _activeTab = widget.initialTab;
  String? _museumId;
  List<Museum> _museums = [];
  bool _loadingMuseums = true;
  Future<dynamic>? _products;
  Future<dynamic>? _admissionOffers;
  Future<List<List<Map<String, dynamic>>>>? _passesOrdersData;
  final Map<String, CachedGroupKey> _groupKeysByOrderId = {};
  final Set<String> _issuingGroupKeyIds = {};
  bool _showExpiredTickets = false;

  // State cho Phương án A (Combo Đặt vé & Gói thuyết minh)
  static const int _customDigitalSeatsOptionId = -1;
  DateTime _selectedVisitDate = DateTime.now();
  int _ticketQuantity = 1;
  Map<String, dynamic>? _selectedAdmissionOffer;
  bool _includeDigitalPackage = true;
  Map<String, dynamic>? _selectedDigitalProduct;
  bool _useCustomDigitalSeats = false;
  final TextEditingController _comboCustomSeatsCtrl = TextEditingController(text: '1');
  bool _digitalOnlyMode = false;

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
    setState(() {
      _museums = list;
      _loadingMuseums = false;
      if (_museumId == null && _museums.isNotEmpty) {
        if (widget.museumName != null) {
          _museumId = _museums.where((m) => m.name == widget.museumName).firstOrNull?.id ?? _museums.first.id;
        } else {
          _museumId = _museums.first.id;
        }
      }
      if (_activeTab == 0 && _museumId != null) {
        _products = BackendApi.request('commerce/museums/$_museumId/products');
        _admissionOffers = BackendApi.request('commerce/museums/$_museumId/admission-offers').catchError((_) => []);
      }
    });
  }


  void _onSelectMuseum(String? id) {
    if (id == null || id == _museumId) return;
    setState(() {
      _museumId = id;
      _selectedAdmissionOffer = null;
      _selectedDigitalProduct = null;
      _useCustomDigitalSeats = false;
      _comboCustomSeatsCtrl.text = '$_ticketQuantity';
      _products = BackendApi.request('commerce/museums/$id/products');
      _admissionOffers = BackendApi.request('commerce/museums/$id/admission-offers').catchError((_) => []);
    });
  }

  int? get _parsedComboCustomSeats {
    final v = int.tryParse(_comboCustomSeatsCtrl.text.trim());
    if (v == null || v < 1 || v > 1000) return null;
    return v;
  }

  Map<String, dynamic> _baseCustomDigitalProduct(List<Map<String, dynamic>> digitalProducts) {
    final sorted = [...digitalProducts]
      ..sort((a, b) => _asInt(a['seats'], fallback: 1).compareTo(_asInt(b['seats'], fallback: 1)));
    return sorted.first;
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
    return MuseumPage(
      back: true,
      title: isShop ? (AppLocalizations.current.isEn ? 'Tickets & passes' : 'Vé & Gói dịch vụ') : (AppLocalizations.current.isEn ? 'My tickets' : 'Vé của tôi'),
      eyebrow: isShop ? (AppLocalizations.current.isEn ? 'Museum tickets' : 'Đặt vé bảo tàng') : (AppLocalizations.current.isEn ? 'Manage tickets and passes' : 'Quản lý vé & dịch vụ'),
      children: [
        isShop ? _buildShopTab() : _buildMyPassesTab(),
      ],
    );
  }

  Widget _buildShopTab() {
    if (_loadingMuseums) {
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Column(
            children: [
              CircularProgressIndicator(color: AppColors.deepBurgundy),
              SizedBox(height: 12),
              Text((AppLocalizations.current.isEn ? 'Loading museums…' : 'Đang tải danh sách bảo tàng…'), style: TextStyle(color: AppColors.secondaryText, fontSize: 13)),
            ],
          ),
        ),
      );
    }

    if (_museums.isEmpty) {
      return Column(
        children: [
          Notice((AppLocalizations.current.isEn ? 'No museums are available.' : 'Chưa có bảo tàng công khai trên hệ thống.')),
          const SizedBox(height: 12),
          TextButton.icon(
            icon: const Icon(Icons.refresh),
            label: Text((AppLocalizations.current.isEn ? 'Reload' : 'Tải lại')),
            onPressed: _initCatalogAndProducts,
          ),
        ],
      );
    }

    final safeValue = _museumId != null && _museums.any((m) => m.id == _museumId) ? _museumId : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: safeValue,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: (AppLocalizations.current.isEn ? 'Select a museum' : 'Chọn bảo tàng tham quan'),
            prefixIcon: Icon(Icons.account_balance_outlined, color: AppColors.deepBurgundy),
          ),
          items: _museums
              .map(
                (m) => DropdownMenuItem(
                  value: m.id,
                  child: Text(m.name, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: _onSelectMuseum,
        ),
        const SizedBox(height: 16),
        FutureBuilder<List<dynamic>>(
          future: Future.wait([
            _admissionOffers ?? Future.value([]),
            _products ?? Future.value([]),
          ]),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: AppColors.deepBurgundy)),
              );
            }
            if (snapshot.hasError) {
              return Column(
                children: [
                  Notice((AppLocalizations.current.isEn ? 'Could not load passes: ${snapshot.error}' : 'Không thể tải danh sách gói: ${snapshot.error}')),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => _onSelectMuseum(_museumId),
                    child: Text((AppLocalizations.current.isEn ? 'Retry' : 'Thử lại')),
                  ),
                ],
              );
            }

            final rawOffers = snapshot.data?[0];
            final rawProducts = snapshot.data?[1];
            final admissionOffers = rawOffers is List
                ? rawOffers.map((e) => Map<String, dynamic>.from(e as Map)).toList()
                : <Map<String, dynamic>>[];
            final digitalProducts = rawProducts is List
                ? rawProducts.map((e) => Map<String, dynamic>.from(e as Map)).toList()
                : <Map<String, dynamic>>[];

            if (admissionOffers.isEmpty && digitalProducts.isEmpty) {
              return EmptyState(
                title: (AppLocalizations.current.isEn ? 'No passes available' : 'Chưa có gói dịch vụ'),
                message: (AppLocalizations.current.isEn ? 'This museum has no admission tickets or digital passes on sale.' : 'Bảo tàng này chưa mở bán vé vào cổng hoặc gói dịch vụ số nào.'),
              );
            }

            // Nếu người dùng chọn chế độ mua riêng gói số hoặc bảo tàng chưa cấu hình vé cổng
            if (_digitalOnlyMode || admissionOffers.isEmpty) {
              return _buildDigitalOnlyList(digitalProducts, admissionOffers.isNotEmpty);
            }

            // Phương án A: Giao diện Combo mua Vé vào cổng + tùy chọn Thuyết minh AI & 3D
            return _buildComboPurchaseView(admissionOffers, digitalProducts);
          },
        ),
      ],
    );
  }

  Widget _buildComboPurchaseView(
    List<Map<String, dynamic>> admissionOffers,
    List<Map<String, dynamic>> digitalProducts,
  ) {
    final activeOffers = admissionOffers.where((o) => o['isActive'] != false).toList();
    final effectiveOffers = activeOffers.isNotEmpty ? activeOffers : admissionOffers;
    _selectedAdmissionOffer ??= effectiveOffers.first;
    if (!effectiveOffers.any((o) => o['id'] == _selectedAdmissionOffer?['id'])) {
      _selectedAdmissionOffer = effectiveOffers.first;
    }

    if (digitalProducts.isNotEmpty) {
      _selectedDigitalProduct ??= digitalProducts.first;
      if (!digitalProducts.any((p) => p['id'] == _selectedDigitalProduct?['id'])) {
        _selectedDigitalProduct = digitalProducts.first;
      }
    }

    final customBaseProduct = digitalProducts.isNotEmpty
        ? _baseCustomDigitalProduct(digitalProducts)
        : const <String, dynamic>{};
    final customBaseSeats = _asInt(customBaseProduct['seats'], fallback: 1).clamp(1, 1000);
    final customUnitPrice =
        ((customBaseProduct['price'] as num?)?.toDouble() ?? 0.0) / customBaseSeats;
    final customSeatsVal = _useCustomDigitalSeats ? _parsedComboCustomSeats : null;

    final ticketPrice = (_selectedAdmissionOffer?['price'] as num?)?.toDouble() ?? 0.0;
    final digitalPrice = _useCustomDigitalSeats
        ? (customUnitPrice * (customSeatsVal ?? 0)).roundToDouble()
        : (_selectedDigitalProduct?['price'] as num?)?.toDouble() ?? 0.0;
    final ticketSubtotal = ticketPrice * _ticketQuantity;
    final totalAmount = ticketSubtotal + (_includeDigitalPackage && digitalProducts.isNotEmpty ? digitalPrice : 0.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Thẻ Vé vào cổng bảo tàng
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: VisitorColors.surface1,
            borderRadius: BorderRadius.circular(VisitorRadius.xl),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.confirmation_number_outlined,
                      color: AppColors.deepBurgundy,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      (AppLocalizations.current.isEn ? 'MUSEUM ADMISSION' : 'VÉ VÀO CỔNG BẢO TÀNG'),
                      style: TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: AppColors.deepBurgundy,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 12),

              if (effectiveOffers.length > 1) ...[
                Text((AppLocalizations.current.isEn ? 'Ticket type' : 'Loại vé:'), style: TextStyle(fontSize: 12, color: AppColors.secondaryText)),
                const SizedBox(height: 6),
                DropdownButtonFormField<int>(
                  initialValue: _selectedAdmissionOffer?['id'] as int?,
                  isExpanded: true,
                  decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  items: effectiveOffers.map((o) {
                    final p = (o['price'] as num?)?.toDouble() ?? 0.0;
                    return DropdownMenuItem<int>(
                      value: o['id'] as int?,
                      child: Text((AppLocalizations.current.isEn ? '${o['name']} · ${_formatPrice(p)} VND per person' : '${o['name']} - ${_formatPrice(p)} VND/người')),
                    );
                  }).toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    setState(() {
                      _selectedAdmissionOffer = effectiveOffers.firstWhere((o) => o['id'] == id);
                    });
                  },
                ),
                const SizedBox(height: 14),
              ] else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _selectedAdmissionOffer?['name'] ?? (AppLocalizations.current.isEn ? 'Standard admission' : 'Vé vào cổng tiêu chuẩn'),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    Text(
                      (AppLocalizations.current.isEn ? '${_formatPrice(ticketPrice)} VND per person' : '${_formatPrice(ticketPrice)} VND/người'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
              ],

              // Chọn ngày tham quan
              InkWell(
                onTap: () async {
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
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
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
                              '${_selectedVisitDate.day.toString().padLeft(2, '0')}/${_selectedVisitDate.month.toString().padLeft(2, '0')}/${_selectedVisitDate.year}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.edit_calendar_outlined, size: 18, color: AppColors.secondaryText),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Bộ đếm số lượng người
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((AppLocalizations.current.isEn ? 'Number of visitors' : 'Số lượng người:'), style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                      SizedBox(height: 2),
                      Text((AppLocalizations.current.isEn ? 'One QR code for the whole group' : '1 mã QR dùng chung cả nhóm'), style: TextStyle(fontSize: 11, color: AppColors.secondaryText)),
                    ],
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: _ticketQuantity > 1
                              ? () => setState(() => _ticketQuantity--)
                              : null,
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            '$_ticketQuantity',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: _ticketQuantity < 99
                              ? () => setState(() => _ticketQuantity++)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  (AppLocalizations.current.isEn ? 'Ticket subtotal: ${_formatPrice(ticketSubtotal)} VND' : 'Tạm tính vé: ${_formatPrice(ticketSubtotal)} VND'),
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.secondaryText),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),

        // 2. Thẻ Tùy chọn mua kèm Gói Thuyết minh AI & 3D (Add-on Checkbox & Dropdown)
        if (digitalProducts.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _includeDigitalPackage ? AppColors.mutedGold.withValues(alpha: 0.08) : VisitorColors.surface1,
              borderRadius: BorderRadius.circular(VisitorRadius.xl),
              border: Border.all(
                color: _includeDigitalPackage ? AppColors.mutedGold : AppColors.border,
                width: _includeDigitalPackage ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Checkbox(
                      value: _includeDigitalPackage,
                      activeColor: AppColors.deepBurgundy,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      onChanged: (val) => setState(() => _includeDigitalPackage = val ?? false),
                    ),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _includeDigitalPackage = !_includeDigitalPackage),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                (AppLocalizations.current.isEn ? 'AI AUDIO GUIDE & 3D PASS' : 'GÓI THUYẾT MINH AI & 3D'),
                                style: const TextStyle(
                                  fontFamily: AppTextStyles.sansFamily,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                  color: AppColors.deepBurgundy,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.mutedGold.withValues(alpha: 0.25),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '+${_formatPrice(digitalPrice)} VND',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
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
                if (_includeDigitalPackage) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    key: ValueKey('digital-dropdown-${_museumId ?? ''}-${_useCustomDigitalSeats ? _customDigitalSeatsOptionId : _selectedDigitalProduct?['id']}'),
                    initialValue: _useCustomDigitalSeats
                        ? _customDigitalSeatsOptionId
                        : (_selectedDigitalProduct?['id'] as int?),
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: (AppLocalizations.current.isEn ? 'Select an audio guide pass' : 'Chọn gói thuyết minh & AI'),
                      labelStyle: const TextStyle(fontSize: 12, color: AppColors.secondaryText),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: AppColors.deepBurgundy),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                    items: [
                      ...digitalProducts.map((p) {
                        final price = (p['price'] as num?)?.toDouble() ?? 0.0;
                        final seats = p['seats'] ?? 1;
                        return DropdownMenuItem<int>(
                          value: p['id'] as int?,
                          child: Text(
                            (AppLocalizations.current.isEn
                                ? '${p['name']} (visitors: $seats) · ${_formatPrice(price)} VND'
                                : '${p['name']} ($seats người) · ${_formatPrice(price)} VND'),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }),
                      DropdownMenuItem<int>(
                        value: _customDigitalSeatsOptionId,
                        child: Text(
                          AppLocalizations.current.isEn
                              ? 'Custom number of digital users (${_formatPrice(customUnitPrice)} VND/person)'
                              : 'Tùy chọn số người dùng gói số (${_formatPrice(customUnitPrice)} VND/người)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.deepBurgundy,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (id) {
                      if (id == null) return;
                      setState(() {
                        if (id == _customDigitalSeatsOptionId) {
                          _useCustomDigitalSeats = true;
                          _selectedDigitalProduct = customBaseProduct;
                          _comboCustomSeatsCtrl.text = '$_ticketQuantity';
                        } else {
                          _useCustomDigitalSeats = false;
                          _selectedDigitalProduct = digitalProducts.firstWhere((p) => p['id'] == id);
                        }
                      });
                    },
                  ),
                  if (_useCustomDigitalSeats) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.deepBurgundy.withValues(alpha: 0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocalizations.current.isEn
                                ? 'Number of digital pass users (1–1000)'
                                : 'Số người dùng gói số (1–1000)',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.darkBrown,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              IconButton(
                                tooltip: AppLocalizations.current.isEn ? 'Decrease' : 'Giảm',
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
                                    suffixText: AppLocalizations.current.isEn ? 'users' : 'người',
                                    border: const OutlineInputBorder(),
                                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              IconButton(
                                tooltip: AppLocalizations.current.isEn ? 'Increase' : 'Tăng',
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
                          Text(
                            customSeatsVal == null
                                ? (AppLocalizations.current.isEn
                                    ? 'Please enter a valid number from 1 to 1000.'
                                    : 'Vui lòng nhập số nguyên hợp lệ từ 1 đến 1000.')
                                : (AppLocalizations.current.isEn
                                    ? 'Unit price: ${_formatPrice(customUnitPrice)} VND/person · Digital pass total: ${_formatPrice(digitalPrice)} VND'
                                    : 'Đơn giá: ${_formatPrice(customUnitPrice)} VND/người · Tổng gói số: ${_formatPrice(digitalPrice)} VND'),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: customSeatsVal == null ? AppColors.deepBurgundy : AppColors.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _useCustomDigitalSeats
                              ? (AppLocalizations.current.isEn
                                  ? 'Visitors: ${customSeatsVal ?? '—'} (Custom) · Valid for ${_selectedDigitalProduct?['validityHours'] ?? 24} hours from visit date'
                                  : 'Áp dụng: ${customSeatsVal ?? '—'} người (Tùy chỉnh) · Thời hạn: ${_selectedDigitalProduct?['validityHours'] ?? 24} giờ tính từ ngày tham quan')
                              : (AppLocalizations.current.isEn
                                  ? 'Visitors: ${_selectedDigitalProduct?['seats'] ?? 1} · Valid for ${_selectedDigitalProduct?['validityHours'] ?? 24} hours from visit date'
                                  : 'Áp dụng: ${_selectedDigitalProduct?['seats'] ?? 1} người · Thời hạn: ${_selectedDigitalProduct?['validityHours'] ?? 24} giờ tính từ ngày tham quan'),
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.deepBurgundy),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (_selectedDigitalProduct?['benefits'] as String?)?.trim().isNotEmpty == true ? _selectedDigitalProduct!['benefits'] as String : (AppLocalizations.current.isEn ? '✓ AI narration near exhibits\n✓ Interactive 360° models\n✓ Floor plans and indoor positioning' : '✓ Tự động phát thuyết minh audio giọng đọc AI khi đến gần hiện vật\n✓ Mở khóa mô hình 3D tương tác 360 độ\n✓ Sơ đồ mặt bằng và định vị trong nhà thông minh'),
                          style: TextStyle(fontSize: 11.5, color: AppColors.secondaryText, height: 1.4),
                        ),
                      ],
                    ),
                  ),
                  if (!_useCustomDigitalSeats && (_selectedDigitalProduct?['seats'] as int? ?? 1) < _ticketQuantity) ...[
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline, size: 14, color: AppColors.mutedGold),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            (AppLocalizations.current.isEn ? 'This pass covers ${_selectedDigitalProduct?['seats'] ?? 1} visitors. Your admission booking is for $_ticketQuantity.' : 'Lưu ý: Gói số này áp dụng cho ${_selectedDigitalProduct?['seats'] ?? 1} người, trong khi đơn vé là $_ticketQuantity người.'),
                            style: const TextStyle(fontSize: 11, color: AppColors.secondaryText),
                          ),
                        ),
                      ],
                    ),
                  ],
                ] else ...[
                  const SizedBox(height: 4),
                  Padding(
                    padding: EdgeInsets.only(left: 40),
                    child: Text(
                      (AppLocalizations.current.isEn ? 'Optional AI narration, 3D models and interactive maps' : 'Tự động thuyết minh AI, mô hình 3D & Bản đồ tương tác (tùy chọn)'),
                      style: TextStyle(fontSize: 12, color: AppColors.secondaryText),
                    ),
                  ),
                ],
              ],
            ),
          ),

        const SizedBox(height: 10),

        // Link chuyển sang mua riêng gói số nếu đã có vé giấy
        Center(
          child: TextButton(
            onPressed: () => setState(() => _digitalOnlyMode = true),
            child: Text(
              (AppLocalizations.current.isEn ? 'Already have an admission ticket? Buy a digital pass only' : 'Đã có vé cổng tại quầy? Chỉ mua riêng Gói thuyết minh số >'),
              style: TextStyle(fontSize: 12, color: AppColors.secondaryText, decoration: TextDecoration.underline),
            ),
          ),
        ),

        const SizedBox(height: 14),

        // 3. Khung Tổng cộng & Nút Đặt vé ngay
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(VisitorRadius.xl),
            border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.5)),
            boxShadow: const [
              BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2)),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (AppLocalizations.current.isEn ? 'TOTAL' : 'TỔNG THANH TOÁN'),
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.secondaryText, letterSpacing: 0.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_formatPrice(totalAmount)} VND',
                      style: const TextStyle(fontSize: 18.5, fontWeight: FontWeight.bold, color: AppColors.deepBurgundy),
                    ),
                    Text(
                      (AppLocalizations.current.isEn
                          ? 'Admission × $_ticketQuantity${_includeDigitalPackage && digitalProducts.isNotEmpty ? (_useCustomDigitalSeats ? ' + Digital pass (${customSeatsVal ?? 0})' : ' + Digital pass') : ''}'
                          : '$_ticketQuantity vé cổng${_includeDigitalPackage && digitalProducts.isNotEmpty ? (_useCustomDigitalSeats ? ' + Gói số (${customSeatsVal ?? 0} người)' : ' + Gói số') : ''}'),
                      style: const TextStyle(fontSize: 11, color: AppColors.secondaryText),
                    ),
                  ],
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.deepBurgundy,
                  foregroundColor: AppColors.antiqueIvory,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(VisitorRadius.lg)),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: Text((AppLocalizations.current.isEn ? 'Book tickets' : 'Đặt vé ngay'), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                onPressed: () {
                  if (_includeDigitalPackage && digitalProducts.isNotEmpty && _useCustomDigitalSeats && customSeatsVal == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          AppLocalizations.current.isEn
                              ? 'Please enter a valid number of digital pass users (1–1000).'
                              : 'Vui lòng nhập số người dùng gói số hợp lệ từ 1 đến 1000.',
                        ),
                      ),
                    );
                    return;
                  }
                  _startComboCheckout(
                    admissionOffer: _selectedAdmissionOffer!,
                    digitalProduct: _includeDigitalPackage && digitalProducts.isNotEmpty
                        ? (_useCustomDigitalSeats ? customBaseProduct : _selectedDigitalProduct)
                        : null,
                    digitalCustomSeats: _includeDigitalPackage && digitalProducts.isNotEmpty && _useCustomDigitalSeats
                        ? customSeatsVal
                        : null,
                    visitDate: _selectedVisitDate,
                    quantity: _ticketQuantity,
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDigitalOnlyList(
    List<Map<String, dynamic>> products,
    bool hasAdmissionOffers,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasAdmissionOffers) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.deepBurgundy,
              side: const BorderSide(color: AppColors.mutedGold),
            ),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: Text(AppLocalizations.current.isEn ? 'Back to admission tickets and passes' : 'Quay lại đặt Vé vào cổng kèm Gói số', style: TextStyle(fontSize: 13)),
            onPressed: () => setState(() => _digitalOnlyMode = false),
          ),
          const SizedBox(height: 14),
        ],
        if (products.isEmpty)
          EmptyState(
            title: AppLocalizations.current.isEn ? 'No digital passes' : 'Chưa có gói số',
            message: AppLocalizations.current.isEn ? 'No digital passes are on sale at this museum.' : 'Bảo tàng này chưa mở bán gói thuyết minh số nào.',
          )
        else
          ...products.map((p) {
            final seats = p['seats'] ?? 1;
            final validityHours = p['validityHours'] ?? 24;
            final currency = (p['currency']?.toString().trim().isNotEmpty == true)
                ? p['currency'].toString().trim()
                : 'VND';

            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            p['name'] as String? ?? 'Gói dịch vụ',
                            style: AppTextStyles.cardTitle,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${_formatPrice(p['price'])} $currency',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.deepBurgundy,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      AppLocalizations.current.isEn
                          ? 'Visitors: $seats · Valid for $validityHours hours from visit date'
                          : 'Áp dụng: $seats người · Thời hạn: $validityHours giờ tính từ ngày tham quan',
                      style: AppTextStyles.caption,
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: PrimaryButton(
                        label: AppLocalizations.current.isEn ? 'Buy digital pass' : 'Mua riêng gói số',
                        icon: Icons.shopping_bag_outlined,
                        onPressed: () => _onSelectProduct(p),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        if (products.isNotEmpty)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.groups_outlined, size: 20, color: AppColors.deepBurgundy),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Không có gói phù hợp số lượng đoàn?',
                        style: AppTextStyles.cardTitle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Tự nhập số lượng khách (1–1000 người). Hệ thống tính giá theo đơn giá/người, cấp 1 pass cho người mua và mã nhóm đủ cho các thành viên còn lại.',
                  style: AppTextStyles.caption,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.deepBurgundy,
                      side: const BorderSide(color: AppColors.deepBurgundy),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Nhập số lượng đoàn tùy chỉnh'),
                    onPressed: () {
                      final sorted = [...products]
                        ..sort((a, b) => _asInt(a['seats'], fallback: 1).compareTo(_asInt(b['seats'], fallback: 1)));
                      _onSelectProduct(sorted.first, initialCustomSeatsMode: true);
                    },
                  ),
                ),
              ],
            ),
          ),
      ],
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
      final existing = _groupKeysByOrderId[orderId];
      if (existing != null &&
          existing.remainingClaims != null &&
          existing.remainingClaims! > 0) {
        final nextClaims = existing.remainingClaims! - 1;
        await GroupKeyStore.save(
          orderId,
          key: existing.key,
          remainingClaims: nextClaims,
        );
        if (mounted) {
          _groupKeysByOrderId[orderId] = CachedGroupKey(
            key: existing.key,
            remainingClaims: nextClaims,
          );
        }
      }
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
        if (snapshot.hasError) return Notice(snapshot.error.toString());
        final orders = snapshot.data![0], passes = snapshot.data![1];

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

        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFDFBF7),
            borderRadius: BorderRadius.circular(VisitorRadius.lg),
            border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.shield_outlined, size: 16, color: AppColors.deepBurgundy),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Chính sách hoàn tiền khi hủy vé (cộng vào Ví):',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.isAdmissionOrder
                    ? '• Hủy trước ≥ 3 ngày tham quan: Hoàn 100% vào Ví hoàn tiền.\n'
                      '• Hủy trước đúng 2 ngày: Hoàn 50% giá trị món hủy.\n'
                      '• Hủy trước ≤ 1 ngày: 0% (không hỗ trợ hoàn tiền).\n'
                      '• Vé đã quét qua cổng kiểm soát sẽ không thể hủy.'
                    : '• Hủy trước ≥ 3 ngày tham quan: Hoàn 100% vào Ví hoàn tiền.\n'
                      '• Hủy trước đúng 2 ngày: Hoàn 50% giá trị món hủy.\n'
                      '• Hủy trước ≤ 1 ngày: 0% (không hỗ trợ hoàn tiền).',
                style: const TextStyle(fontSize: 11.5, color: AppColors.secondaryText, height: 1.45),
              ),
            ],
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
    if (!silent) setState(() => _checking = true);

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
      if (mounted && !silent) {
        setState(() {
          _checking = false;
        });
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
                } catch (e) {
                  scaffoldMessenger.showSnackBar(SnackBar(content: Text('Không thể hủy đơn: $e')));
                }
                nav.pop();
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
