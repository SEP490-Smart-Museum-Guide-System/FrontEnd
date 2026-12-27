import 'package:flutter/material.dart';
import '../../core/localization/app_localizations.dart';
import '../../services/app_services.dart';
import '../../services/backend_api.dart';
import '../../widgets/backend_panel.dart';
import '../../widgets/museum_ui.dart';

String _formatComplaintBody(String text) {
  return text
      .replaceAll(RegExp(r'^\[Loại:[^\]]*\]\s*', multiLine: true), '')
      .replaceAllMapped(
        RegExp(r'\[Mã đơn(?: hàng)?:\s*#?([0-9a-fA-F]{8})-[0-9a-fA-F-]+\]'),
        (m) => '[Mã đơn: #${m[1]}]',
      )
      .trim();
}

class SupportRefundScreen extends StatefulWidget {
  const SupportRefundScreen({
    super.key,
    this.initialCategory = 'refund',
    this.initialSubject,
    this.initialBody,
  });
  final String initialCategory;
  final String? initialSubject;
  final String? initialBody;
  @override
  State<SupportRefundScreen> createState() => _SupportRefundScreenState();
}

class _SupportRefundScreenState extends State<SupportRefundScreen> {
  final _subject = TextEditingController();
  final _body = TextEditingController();
  final _form = GlobalKey<FormState>();

  bool _busy = false;
  late String _category = const {'refund', 'service', 'technical'}
          .contains(widget.initialCategory)
      ? widget.initialCategory
      : 'refund';
  String _statusFilter = 'all';
  String? _selectedOrderId;

  @override
  void initState() {
    super.initState();
    if (widget.initialSubject != null && widget.initialSubject!.trim().isNotEmpty) {
      _subject.text = widget.initialSubject!.trim();
    }
    if (widget.initialBody != null && widget.initialBody!.trim().isNotEmpty) {
      _body.text = widget.initialBody!.trim();
    }
    if (AppServices.catalog.museums.isEmpty) {
      AppServices.catalog.load().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  String _museumNameForOrder(Map<String, dynamic> order) {
    final explicit = (order['museumName'] ?? '').toString().trim();
    if (explicit.isNotEmpty) return explicit;
    final museumId = (order['museumId'] ?? '').toString().trim();
    if (museumId.isEmpty) return '';
    return AppServices.catalog.museums
            .where((m) => m.id == museumId)
            .firstOrNull
            ?.name ??
        'Bảo tàng #$museumId';
  }

  late Future<List<Map<String, dynamic>>> _tickets = BackendApi.list(
    'complaints/me',
  );
  late Future<List<Map<String, dynamic>>> _orders = BackendApi.list(
    'commerce/orders/me',
  ).catchError((_) => <Map<String, dynamic>>[]);

  @override
  void dispose() {
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  void _reloadAll() {
    setState(() {
      _tickets = BackendApi.list('complaints/me');
      _orders = BackendApi.list(
        'commerce/orders/me',
      ).catchError((_) => <Map<String, dynamic>>[]);
    });
  }

  String _complaintStatusLabel(dynamic rawStatus, bool isEn) {
    switch ((rawStatus?.toString() ?? '').trim().toLowerCase()) {
      case 'new':
      case 'open':
        return isEn ? 'New' : 'Mới tiếp nhận';
      case 'inprogress':
      case 'in_progress':
        return isEn ? 'In Progress' : 'Đang xử lý';
      case 'resolved':
      case 'completed':
        return isEn ? 'Resolved' : 'Đã giải quyết';
      case 'closed':
        return isEn ? 'Closed' : 'Đã đóng';
      default:
        return backendStatus(rawStatus);
    }
  }

  String _shortOrderId(String rawId) {
    final clean = rawId.trim();
    if (clean.isEmpty) return '';
    return clean.split('-').first;
  }

  String _formatVisitDate(dynamic raw) {
    final clean = raw?.toString().trim() ?? '';
    if (clean.isEmpty) return '';
    final parsed = DateTime.tryParse(clean);
    if (parsed == null) return clean;
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    return '$d/$m/${parsed.year}';
  }

  void _selectCategory(String category, bool isEn) {
    setState(() {
      _category = category;
      if (category != 'refund') {
        _selectedOrderId = null;
      }
      if (_subject.text.trim().isEmpty ||
          _subject.text == 'Yêu cầu kiểm tra & hoàn tiền đơn hàng' ||
          _subject.text == 'Phản ánh chất lượng dịch vụ / thuyết minh' ||
          _subject.text == 'Báo lỗi ứng dụng hoặc AI hướng dẫn' ||
          _subject.text == 'Order refund request' ||
          _subject.text == 'Service or guide feedback' ||
          _subject.text == 'App or AI issue report') {
        _subject.text = switch (category) {
          'refund' =>
            isEn
                ? 'Order refund request'
                : 'Yêu cầu kiểm tra & hoàn tiền đơn hàng',
          'technical' =>
            isEn
                ? 'App or AI issue report'
                : 'Báo lỗi ứng dụng hoặc AI hướng dẫn',
          _ =>
            isEn
                ? 'Service or guide feedback'
                : 'Phản ánh chất lượng dịch vụ / thuyết minh',
        };
      }
    });
  }

  int? _daysBeforeVisit(Map<String, dynamic> order) {
    final raw = order['visitDate']?.toString().trim() ?? '';
    if (raw.isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final visit = DateTime(parsed.year, parsed.month, parsed.day);
    return visit.difference(today).inDays;
  }

  bool _isOrderRefundCandidate(Map<String, dynamic> o) {
    final status = (o['status']?.toString() ?? '').trim().toLowerCase();
    if (status != 'paid' || o['cancelledAt'] != null || o['digitalCancelledAt'] != null) {
      return false;
    }
    final amount = (o['amount'] as num?)?.toDouble() ?? 0;
    final refunded = (o['refundedAmount'] as num?)?.toDouble() ?? 0;
    return amount > 0 && refunded < amount;
  }

  bool _hasPendingRefundComplaint(String orderId, List<Map<String, dynamic>> tickets) {
    final full = orderId.trim().toLowerCase();
    final shortId = _shortOrderId(full).toLowerCase();
    if (shortId.isEmpty) return false;
    for (final t in tickets) {
      final st = (t['status']?.toString() ?? '').trim().toLowerCase();
      if (st == 'resolved' || st == 'closed' || st == 'completed') continue;
      final body = (t['body']?.toString() ?? '').toLowerCase();
      if (body.contains(full) || (body.contains('[mã đơn') && body.contains(shortId))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _showWarningDialog({
    required String title,
    required String message,
  }) {
    final isEn = context.l10n.isEn;
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.antiqueIvory,
        title: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFB45309),
              size: 24,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: AppTextStyles.cardTitle.copyWith(fontSize: 16),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.darkBrown,
            height: 1.45,
          ),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.deepBurgundy,
              foregroundColor: AppColors.antiqueIvory,
            ),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(isEn ? 'Understood' : 'Đã hiểu'),
          ),
        ],
      ),
    );
  }

  Future<void> _showPolicyDialog(bool isEn) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.antiqueIvory,
        title: Text(
          isEn ? 'Refund Policy & Terms' : 'Chính sách & điều khoản hoàn tiền',
          style: AppTextStyles.cardTitle.copyWith(fontSize: 16),
        ),
        content: Text(
          isEn
              ? '• ≥ 3 days before visit: 100% refund to SMGS wallet.\n'
                '• Exactly 2 days before visit: 50% refund to SMGS wallet.\n'
                '• Under 2 days (< 2 days), already used, or cancelled orders: Not eligible for refund.\n'
                '• For service or technical/AI issues, please switch to Service complaint or App / AI bug.'
              : '• Trước ≥ 3 ngày tham quan: Hoàn 100% vào ví SMGS.\n'
                '• Trước đúng 2 ngày tham quan: Hoàn 50% vào ví SMGS.\n'
                '• Dưới 2 ngày (< 2 ngày), đơn đã sử dụng hoặc đã hủy: Không hỗ trợ hoàn tiền.\n'
                '• Nếu gặp sự cố dịch vụ hoặc lỗi kỹ thuật / AI, vui lòng chọn mục Khiếu nại dịch vụ hoặc Lỗi kỹ thuật / AI.',
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.darkBrown,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              isEn ? 'Close' : 'Đóng',
              style: const TextStyle(color: AppColors.deepBurgundy),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_form.currentState!.validate()) return;
    final isEn = context.l10n.isEn;
    setState(() {
      _busy = true;
    });
    if (_category == 'refund') {
      if (_selectedOrderId == null || _selectedOrderId!.trim().isEmpty) {
        setState(() => _busy = false);
        await _showWarningDialog(
          title: isEn ? 'No order selected' : 'Chưa chọn đơn hàng',
          message: isEn
              ? 'Please select an order to submit a refund request.'
              : 'Vui lòng chọn một đơn hàng để gửi yêu cầu hoàn tiền.',
        );
        return;
      }
      final orders = await _orders;
      if (!mounted) return;
      final selected = orders
          .where((o) => o['id']?.toString() == _selectedOrderId)
          .firstOrNull;
      final days = selected != null ? _daysBeforeVisit(selected) : null;
      if (selected == null || !_isOrderRefundCandidate(selected) || days == null || days < 2) {
        setState(() => _busy = false);
        await _showWarningDialog(
          title: isEn ? 'Not eligible for refund' : 'Không đủ điều kiện hoàn tiền',
          message: isEn
              ? 'This order is under 2 days before the visit date and is not eligible for a refund under our policy (refunds require ≥ 2 days notice). For service or AI issues, please choose Service complaint or App / AI bug.'
              : 'Đơn hàng này còn dưới 2 ngày trước ngày tham quan nên không đủ điều kiện hoàn tiền theo chính sách (chỉ hỗ trợ hoàn trước ≥ 2 ngày).\n\nNếu gặp sự cố dịch vụ hoặc lỗi kỹ thuật, vui lòng chọn mục Khiếu nại dịch vụ hoặc Lỗi kỹ thuật / AI.',
        );
        return;
      }
    }
    try {
      final rawBody = _body.text.trim();
      final orderRef = _category == 'refund' && _selectedOrderId != null
          ? _selectedOrderId!.trim()
          : '';
      final payloadBody = switch (_category) {
        'refund' => '[Loại: Hoàn tiền]\n[Mã đơn: #$orderRef]\n$rawBody',
        'technical' => '[Loại: Lỗi kỹ thuật / AI]\n$rawBody',
        _ => '[Loại: Khiếu nại dịch vụ]\n$rawBody',
      };
      await BackendApi.request(
        'complaints',
        method: 'POST',
        body: {'subject': _subject.text.trim(), 'body': payloadBody},
      );
      if (!mounted) return;
      _subject.clear();
      _body.clear();
      setState(() {
        _selectedOrderId = null;
        _tickets = BackendApi.list('complaints/me');
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.l10n.isEn
                ? 'Support request submitted.'
                : 'Đã gửi yêu cầu tới bộ phận hỗ trợ.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        await _showWarningDialog(
          title: isEn ? 'Could not submit request' : 'Không thể gửi yêu cầu',
          message: BackendApi.formatErrorMessage(e),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Widget _buildStatusBadge(dynamic rawStatus, bool isEn) {
    final status = (rawStatus?.toString() ?? '').trim().toLowerCase();
    final Color bg;
    final Color fg;
    final IconData icon;
    if (status == 'resolved' || status == 'completed' || status == 'closed') {
      bg = const Color(0xFFE8F5E9);
      fg = const Color(0xFF2E7D32);
      icon = Icons.check_circle_rounded;
    } else if (status == 'inprogress' || status == 'in_progress') {
      bg = const Color(0xFFFFF8E1);
      fg = const Color(0xFFB45309);
      icon = Icons.sync_rounded;
    } else {
      bg = AppColors.softSand;
      fg = AppColors.deepBurgundy;
      icon = Icons.mark_chat_unread_outlined;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(VisitorRadius.full),
        border: Border.all(color: fg.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Text(
            _complaintStatusLabel(rawStatus, isEn),
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPolicyCard(bool isEn) {
    return Material(
      color: AppColors.antiqueIvory,
      borderRadius: BorderRadius.circular(VisitorRadius.lg),
      child: InkWell(
        onTap: () => _showPolicyDialog(isEn),
        borderRadius: BorderRadius.circular(VisitorRadius.lg),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(VisitorRadius.lg),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.account_balance_wallet_outlined,
                size: 18,
                color: AppColors.deepBurgundy,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEn
                      ? 'Refund Policy & Terms'
                      : 'Chính sách hoàn tiền vào ví SMGS',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.deepBurgundy,
                  ),
                ),
              ),
              Text(
                isEn ? 'View' : 'Xem chi tiết',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.deepBurgundy,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: AppColors.deepBurgundy,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isEn = l10n.isEn;

    return MuseumPage(
      back: true,
      eyebrow: isEn ? 'CUSTOMER CARE & REFUNDS' : 'TRUNG TÂM CSKH & HOÀN TIỀN',
      title: isEn ? 'Support & Refunds' : 'Hỗ trợ & khiếu nại',
      subtitle: isEn
          ? 'Submit order refund requests, report issues, and track staff review progress.'
          : 'Gửi yêu cầu hoàn tiền đơn hàng, phản ánh dịch vụ và theo dõi tiến độ xử lý trực tiếp từ nhân viên.',
      children: [
        _buildPolicyCard(isEn),
        const SizedBox(height: 18),

        // Form tạo yêu cầu mới
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(VisitorRadius.xl),
            border: Border.all(color: AppColors.border),
          ),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isEn ? 'New support ticket' : 'Tạo yêu cầu hỗ trợ mới',
                  style: AppTextStyles.cardTitle.copyWith(fontSize: 16),
                ),
                const SizedBox(height: 12),

                // Phân loại nhanh yêu cầu
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final entry in [
                      ('refund', isEn ? 'Refund request' : 'Hoàn tiền đơn hàng'),
                      ('service', isEn ? 'Service complaint' : 'Khiếu nại dịch vụ'),
                      ('technical', isEn ? 'App / AI bug' : 'Lỗi kỹ thuật / AI'),
                    ])
                      ChoiceChip(
                        label: Text(entry.$2),
                        selected: _category == entry.$1,
                        onSelected: (_) => _selectCategory(entry.$1, isEn),
                        selectedColor: AppColors.softSand,
                        backgroundColor: Colors.white,
                        side: BorderSide(
                          color: _category == entry.$1
                              ? AppColors.deepBurgundy
                              : AppColors.border,
                        ),
                        labelStyle: AppTextStyles.caption.copyWith(
                          fontWeight: _category == entry.$1
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: _category == entry.$1
                              ? AppColors.deepBurgundy
                              : AppColors.darkBrown,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

                // Chọn đơn hàng (hiển thị 3 nhóm đơn còn hạn: sát ngày < 2 ngày, đủ 50%, đủ 100%)
                if (_category == 'refund')
                  FutureBuilder<List<List<Map<String, dynamic>>>>(
                    future: Future.wait([
                      _orders,
                      _tickets.catchError((_) => <Map<String, dynamic>>[]),
                    ]),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: LinearProgressIndicator(color: AppColors.deepBurgundy),
                        );
                      }
                      final orders = snapshot.data?[0] ?? const [];
                      final tickets = snapshot.data?[1] ?? const [];
                      final paidOpenOrders = orders.where(_isOrderRefundCandidate).toList();
                      final selectableOrders = <Map<String, dynamic>>[];

                      for (final o in paidOpenOrders) {
                        final days = _daysBeforeVisit(o);
                        if (days == null || days < 0) continue;
                        final id = o['id']?.toString() ?? '';
                        if (_hasPendingRefundComplaint(id, tickets)) continue;
                        selectableOrders.add(o);
                      }

                      final effectiveSelected = selectableOrders.any((o) => o['id']?.toString() == _selectedOrderId)
                          ? _selectedOrderId
                          : null;

                      String orderLabel(Map<String, dynamic> o) {
                        final visitDateText = _formatVisitDate(o['visitDate']);
                        final museumName = _museumNameForOrder(o);
                        final fallbackName = o['productName']?.toString() ?? 'Đơn hàng';
                        return [
                          if (visitDateText.isNotEmpty) visitDateText,
                          if (museumName.isNotEmpty) museumName else fallbackName,
                        ].join(' · ');
                      }

                      final chooseText = isEn
                          ? '-- Choose an order --'
                          : '-- Chọn đơn hàng cần hoàn --';

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DropdownButtonFormField<String?>(
                          key: ValueKey('refund_orders_${effectiveSelected ?? 'none'}_${selectableOrders.length}'),
                          initialValue: effectiveSelected,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: isEn
                                ? 'Select order for refund'
                                : 'Chọn đơn hàng cần hoàn tiền',
                          ),
                          hint: Text(
                            selectableOrders.isEmpty
                                ? (isEn ? 'No orders available' : 'Chưa có đơn hàng cần hoàn')
                                : chooseText,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selectedItemBuilder: selectableOrders.isEmpty
                              ? null
                              : (context) => [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        chooseText,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    ...selectableOrders.map(
                                      (o) => Align(
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          orderLabel(o),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                          items: selectableOrders.isEmpty
                              ? null
                              : [
                                  DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text(
                                      chooseText,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ...selectableOrders.map((o) {
                                    final id = o['id']?.toString() ?? '';
                                    return DropdownMenuItem<String?>(
                                      value: id,
                                      child: Text(
                                        orderLabel(o),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  }),
                                ],
                          onChanged: selectableOrders.isEmpty
                              ? null
                              : (value) {
                                  setState(() {
                                    _selectedOrderId = value;
                                  });
                                },
                        ),
                      );
                    },
                  ),

                TextFormField(
                  controller: _subject,
                  maxLength: 300,
                  decoration: InputDecoration(
                    counterText: '',
                    labelText: isEn ? 'Subject' : 'Tiêu đề vấn đề',
                    hintText: isEn
                        ? 'Summary of your request...'
                        : 'Ví dụ: Yêu cầu hoàn tiền đơn vé chưa sử dụng…',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? (isEn ? 'Enter subject' : 'Vui lòng nhập tiêu đề')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _body,
                  maxLength: 5000,
                  maxLines: 4,
                  decoration: InputDecoration(
                    counterText: '',
                    alignLabelWithHint: true,
                    labelText: isEn ? 'Details' : 'Mô tả chi tiết',
                    hintText: isEn
                        ? 'Describe the issue so staff can resolve it quickly...'
                        : 'Mô tả lý do hoặc sự cố để nhân viên đối soát nhanh nhất…',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? (isEn ? 'Enter details' : 'Vui lòng nhập nội dung')
                      : null,
                ),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: _busy
                      ? (isEn ? 'Sending...' : 'Đang gửi yêu cầu…')
                      : (isEn ? 'Submit Request' : 'Gửi yêu cầu hỗ trợ'),
                  icon: Icons.send_rounded,
                  onPressed: _busy ? null : _submit,
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                isEn ? 'Submitted requests' : 'Yêu cầu đã gửi',
                style: AppTextStyles.sectionTitle,
              ),
            ),
            TextButton.icon(
              onPressed: _reloadAll,
              icon: const Icon(
                Icons.sync_rounded,
                size: 16,
                color: AppColors.deepBurgundy,
              ),
              label: Text(
                isEn ? 'Refresh' : 'Tải lại',
                style: const TextStyle(
                  color: AppColors.deepBurgundy,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Lọc danh sách theo trạng thái
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in [
                ('all', isEn ? 'All' : 'Tất cả'),
                ('open', isEn ? 'In progress' : 'Đang xử lý'),
                ('resolved', isEn ? 'Resolved' : 'Đã giải quyết'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(f.$2),
                    selected: _statusFilter == f.$1,
                    onSelected: (_) {
                      setState(() {
                        _statusFilter = f.$1;
                      });
                    },
                    selectedColor: AppColors.deepBurgundy,
                    backgroundColor: AppColors.card,
                    side: BorderSide(
                      color: _statusFilter == f.$1
                          ? AppColors.deepBurgundy
                          : AppColors.border,
                    ),
                    labelStyle: AppTextStyles.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: _statusFilter == f.$1
                          ? Colors.white
                          : AppColors.darkBrown,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        FutureBuilder<List<Map<String, dynamic>>>(
          future: _tickets,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Notice(BackendApi.formatErrorMessage(snapshot.error!)),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _reloadAll,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(isEn ? 'Retry' : 'Thử lại'),
                    ),
                  ],
                ),
              );
            }

            final allTickets = snapshot.data ?? const [];
            final visibleTickets = allTickets.where((t) {
              final st = (t['status']?.toString() ?? '').toLowerCase();
              final done =
                  st == 'resolved' || st == 'closed' || st == 'completed';
              if (_statusFilter == 'open') return !done;
              if (_statusFilter == 'resolved') return done;
              return true;
            }).toList();

            if (visibleTickets.isEmpty) {
              return Panel(
                child: Notice(
                  allTickets.isEmpty
                      ? (isEn
                            ? 'You have not submitted any requests yet.'
                            : 'Bạn chưa gửi yêu cầu hỗ trợ hoặc hoàn tiền nào.')
                      : (isEn
                            ? 'No requests match this status filter.'
                            : 'Không có yêu cầu nào ở trạng thái này.'),
                ),
              );
            }

            return Column(
              children: visibleTickets
                  .map(
                    (t) => Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(VisitorRadius.xl),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  t['subject']?.toString() ?? '',
                                  style: AppTextStyles.cardTitle.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _buildStatusBadge(t['status'], isEn),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _formatComplaintBody(t['body']?.toString() ?? ''),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.darkBrown.withValues(
                                alpha: 0.8,
                              ),
                            ),
                          ),
                          if (t['resolutionNote'] != null &&
                              t['resolutionNote'].toString().trim().isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F5E9),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFF81C784),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.check_circle_outline_rounded,
                                    size: 16,
                                    color: Color(0xFF2E7D32),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      t['resolutionNote'].toString(),
                                      style: AppTextStyles.caption.copyWith(
                                        color: const Color(0xFF1B5E20),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => openPage(
                                  context,
                                  ComplaintDetailScreen(id: t['id'] as int),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(
                                    color: AppColors.deepBurgundy,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.visibility_outlined,
                                  size: 15,
                                  color: AppColors.deepBurgundy,
                                ),
                                label: Text(
                                  isEn
                                      ? 'Track progress'
                                      : 'Xem quá trình xử lý',
                                  style: const TextStyle(
                                    color: AppColors.deepBurgundy,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
      ],
    );
  }
}

class ComplaintDetailScreen extends StatelessWidget {
  const ComplaintDetailScreen({super.key, required this.id});
  final int id;

  String _formatDateTime(dynamic raw) {
    final clean = raw?.toString().trim() ?? '';
    if (clean.isEmpty) return '';
    final dt = DateTime.tryParse(clean);
    if (dt == null) return clean;
    final local = dt.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year} · ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  String _statusLabel(dynamic raw) {
    switch ((raw?.toString() ?? '').trim().toLowerCase()) {
      case 'new':
      case 'open':
        return 'Mới tiếp nhận';
      case 'inprogress':
      case 'in_progress':
        return 'Đang xử lý';
      case 'resolved':
      case 'completed':
        return 'Đã giải quyết';
      case 'closed':
        return 'Đã đóng';
      default:
        return backendStatus(raw);
    }
  }

  Widget _buildStepNode({
    required String title,
    required String subtitle,
    required bool isDone,
    required bool isActive,
    bool isLast = false,
  }) {
    final color = isDone
        ? const Color(0xFF2E7D32)
        : (isActive
              ? AppColors.deepBurgundy
              : AppColors.darkBrown.withValues(alpha: 0.3));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDone
                    ? const Color(0xFFE8F5E9)
                    : (isActive ? AppColors.antiqueIvory : Colors.transparent),
                border: Border.all(color: color, width: 2),
              ),
              child: Center(
                child: isDone
                    ? const Icon(
                        Icons.check,
                        size: 16,
                        color: Color(0xFF2E7D32),
                      )
                    : (isActive
                          ? Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.deepBurgundy,
                              ),
                            )
                          : null),
              ),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 36,
                color: isDone ? const Color(0xFF81C784) : AppColors.border,
              ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w700,
                  color: isDone || isActive
                      ? AppColors.darkBrown
                      : AppColors.darkBrown.withValues(alpha: 0.4),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.darkBrown.withValues(alpha: 0.65),
                ),
              ),
              if (!isLast) const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => MuseumPage(
    back: true,
    eyebrow: 'TIẾN TRÌNH XỬ LÝ KHIẾU NẠI',
    title: 'Chi tiết yêu cầu #$id',
    subtitle: 'Theo dõi các bước đối soát và phản hồi chính thức từ bảo tàng.',
    children: [
      BackendPanel(
        resourceKey: 'complaint:$id',
        load: () => BackendApi.request('complaints/me/$id'),
        builder: (data, reload) {
          final stLower = (data['status']?.toString() ?? '').trim().toLowerCase();
          final isResolved =
              stLower == 'resolved' ||
              stLower == 'closed' ||
              stLower == 'completed';
          final rawHistories = data['statusHistories'];
          final histories = rawHistories is List
              ? rawHistories.whereType<Map>().toList()
              : <Map>[];

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '#REQ-$id',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppColors.mutedGold,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isResolved
                                ? const Color(0xFFE8F5E9)
                                : const Color(0xFFFFF8E1),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isResolved
                                  ? const Color(0xFF2E7D32)
                                  : const Color(0xFFF57F17),
                            ),
                          ),
                          child: Text(
                            _statusLabel(data['status']),
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.w700,
                              color: isResolved
                                  ? const Color(0xFF2E7D32)
                                  : const Color(0xFFF57F17),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      data['subject']?.toString() ?? '',
                      style: AppTextStyles.cardTitle.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          size: 14,
                          color: AppColors.darkBrown.withValues(alpha: 0.5),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Gửi lúc: ${_formatDateTime(data['createdAt'])}',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.darkBrown.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              const SectionHeading('Quy trình xử lý'),
              const SizedBox(height: 12),

              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: histories.isNotEmpty
                      ? List.generate(histories.length, (idx) {
                          final h = histories[idx];
                          final toStatus = h['toStatus']?.toString() ?? '';
                          final fromStatus = h['fromStatus']?.toString();
                          final note = h['note']?.toString() ?? '';
                          final changedAt = h['changedAt']?.toString() ?? '';
                          final isLast = idx == histories.length - 1;
                          final stepDone = !isLast || isResolved;
                          final stepTitle =
                              fromStatus == null || fromStatus.isEmpty
                              ? '${idx + 1}. ${_statusLabel(toStatus)}'
                              : '${idx + 1}. ${_statusLabel(fromStatus)} → ${_statusLabel(toStatus)}';
                          final stepSubtitle = [
                            if (note.isNotEmpty) note,
                            if (changedAt.isNotEmpty) _formatDateTime(changedAt),
                          ].join(' • ');
                          return _buildStepNode(
                            title: stepTitle,
                            subtitle: stepSubtitle.isEmpty
                                ? 'Đã ghi nhận thay đổi trạng thái.'
                                : stepSubtitle,
                            isDone: stepDone,
                            isActive: !stepDone,
                            isLast: isLast,
                          );
                        })
                      : [
                          _buildStepNode(
                            title: '1. Đã tiếp nhận yêu cầu',
                            subtitle: 'Hệ thống đã ghi nhận phản ánh của bạn.',
                            isDone: true,
                            isActive: false,
                          ),
                          _buildStepNode(
                            title: '2. Nhân viên CSKH kiểm tra & xác minh',
                            subtitle:
                                'Đội ngũ phụ trách đang đối soát thông tin đơn hàng.',
                            isDone: isResolved,
                            isActive: !isResolved,
                          ),
                          _buildStepNode(
                            title: '3. Phản hồi & giải quyết khiếu nại',
                            subtitle: isResolved
                                ? 'Đã có kết luận giải quyết từ ban quản lý.'
                                : 'Đang chờ xử lý hoàn tất.',
                            isDone: isResolved,
                            isActive: false,
                            isLast: true,
                          ),
                        ],
                ),
              ),

              const SizedBox(height: 24),
              const SectionHeading('Nội dung phản ánh gốc'),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.antiqueIvory,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  _formatComplaintBody(data['body']?.toString() ?? ''),
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.darkBrown,
                    height: 1.5,
                  ),
                ),
              ),

              if (data['resolutionNote'] != null &&
                  data['resolutionNote'].toString().trim().isNotEmpty) ...[
                const SizedBox(height: 24),
                const SectionHeading('Kết luận phản hồi từ bảo tàng'),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8F5E9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF81C784)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        size: 20,
                        color: Color(0xFF2E7D32),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PHẢN HỒI CHÍNH THỨC',
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1B5E20),
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              data['resolutionNote'].toString(),
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: const Color(0xFF1B5E20),
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: reload,
                  icon: const Icon(
                    Icons.sync_rounded,
                    size: 16,
                    color: AppColors.deepBurgundy,
                  ),
                  label: const Text(
                    'Cập nhật tiến độ',
                    style: TextStyle(
                      color: AppColors.deepBurgundy,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ],
  );
}
