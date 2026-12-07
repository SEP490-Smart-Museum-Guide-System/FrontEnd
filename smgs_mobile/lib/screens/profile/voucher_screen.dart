import 'package:flutter/material.dart';
import '../../services/backend_api.dart';
import '../../services/app_services.dart';
import '../../services/discovery_api_service.dart';
import '../../services/visitor_experience_api.dart';
import '../../widgets/museum_ui.dart';

class VoucherScreen extends StatefulWidget {
  const VoucherScreen({
    super.key,
    this.museumId,
    this.ticketEligible = false,
    this.digitalEligible = false,
  });

  final String? museumId;
  final bool ticketEligible;
  final bool digitalEligible;

  @override
  State<VoucherScreen> createState() => _VoucherScreenState();
}

class _VoucherScreenState extends State<VoucherScreen> {
  late Future<List<dynamic>> _data = _load();
  final _requests = <int, String>{};
  bool _busy = false;
  String? _error;

  Future<List<dynamic>> _load() => Future.wait([
    BackendApi.request('gamification/me/points'),
    BackendApi.list('vouchers/me'),
    BackendApi.list('vouchers'),
  ]);

  bool _eligible(Map<String, dynamic> voucher) =>
      widget.museumId == null ||
      (voucher['target'] == 'ticket'
          ? widget.ticketEligible &&
                voucher['museumId'].toString() == widget.museumId
          : widget.digitalEligible);

  String _vietnamTime(DateTime value) {
    final vn = value.toUtc().add(const Duration(hours: 7));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(vn.day)}/${two(vn.month)}/${vn.year} ${two(vn.hour)}:${two(vn.minute)} (GMT+7)';
  }

  Future<void> _redeem(Map<String, dynamic> offer) async {
    final days = offer['validDays'] as int?;
    final preview = days == null ? '' : '\nNếu đổi ngay, hạn dùng dự kiến là ${_vietnamTime(DateTime.now().toUtc().add(Duration(days: days)))}.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Xác nhận đổi voucher'),
        content: Text("Dùng ${offer['pointsCost']} điểm để đổi ${offer['name']}?$preview"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Xác nhận đổi')),
        ],
      ),
    );
    if (!mounted || confirmed != true || _busy) return;
    final id = offer['id'] as int;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await BackendApi.request(
        'vouchers/$id/redeem',
        method: 'POST',
        body: {'requestId': _requests.putIfAbsent(id, ScanRequest.uuid)},
      );
      _requests.remove(id);
      if (mounted) setState(() => _data = _load());
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = apiErrorMessage(
            error,
            'Không thể đổi voucher. Vui lòng thử lại.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _tile(
    Map<String, dynamic> voucher, {
    required bool owned,
    required int points,
  }) {
    final value = voucher['discountValue'];
    final amount = voucher['discountType'] == 'percent'
        ? '$value%'
        : '$value đồng';
    final target = voucher['target'] == 'ticket'
        ? 'Vé · ${AppServices.catalog.museumName(voucher['museumId'].toString())}'
        : 'Phí dịch vụ của app';
    final cost = voucher['pointsCost'] as int;
    final expires = DateTime.tryParse(voucher['expiresAt'] as String? ?? '');
    final expired = expires != null && !DateTime.now().isBefore(expires);
    final through = voucher['redeemThrough'] as String?;
    final days = voucher['validDays'] as int?;
    final details = [
      '$target · Giảm $amount${owned ? '' : ' · $cost điểm'}',
      if (!owned && through != null) 'Đổi đến hết ngày ${through.split('-').reversed.join('/')} (giờ Việt Nam)',
      if (!owned && days != null) 'Dùng trong $days ngày sau khi đổi',
      if (owned && expires != null) '${expired ? 'Đã hết hạn' : 'Hạn dùng'}: ${_vietnamTime(expires)}',
    ];
    return ListTile(
      title: Text(voucher['name'] as String),
      subtitle: Text(details.join('\n')),
      trailing: owned
          ? (widget.museumId == null
                ? null
                : TextButton(
                    onPressed: _busy || expired
                        ? null
                        : () => Navigator.pop(context, voucher),
                    child: const Text('Áp dụng'),
                  ))
          : TextButton(
              onPressed: _busy || points < cost ? null : () => _redeem(voucher),
              child: const Text('Đổi điểm'),
            ),
    );
  }

  @override
  Widget build(BuildContext context) => MuseumPage(
    title: 'Voucher',
    back: true,
    children: [
      if (_error != null) Notice(_error!),
      FutureBuilder<List<dynamic>>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Column(
              children: [
                Notice(
                  apiErrorMessage(
                    snapshot.error!,
                    'Không thể tải voucher. Vui lòng thử lại.',
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _data = _load()),
                  child: const Text('Thử lại'),
                ),
              ],
            );
          }
          final data = snapshot.data!;
          final points = data[0]['points'] as int;
          final owned = (data[1] as List<Map<String, dynamic>>).where(
            _eligible,
          );
          final offers = (data[2] as List<Map<String, dynamic>>).where(
            _eligible,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Điểm có thể đổi: $points'),
              const Text('Voucher của bạn'),
              if (owned.isEmpty) const Notice('Chưa có voucher phù hợp.'),
              for (final voucher in owned)
                _tile(voucher, owned: true, points: points),
              const Text('Voucher có thể đổi'),
              if (offers.isEmpty) const Notice('Hiện chưa có voucher mở đổi.'),
              for (final offer in offers)
                _tile(offer, owned: false, points: points),
            ],
          );
        },
      ),
    ],
  );
}
