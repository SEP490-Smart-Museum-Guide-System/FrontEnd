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
  bool _showExpired = false;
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
    final preview = days == null
        ? ''
        : '\nNếu đổi ngay, hạn dùng dự kiến là ${_vietnamTime(DateTime.now().toUtc().add(Duration(days: days)))}.';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Xác nhận đổi voucher'),
        content: Text(
          "Dùng ${offer['pointsCost']} điểm để đổi ${offer['name']}?$preview",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Xác nhận đổi'),
          ),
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

  static const wine = Color(0xff702c2a);
  static const ink = Color(0xff352326);
  static const cream = Color(0xfffaf5ef);

  TextStyle _type(double size, {Color color = ink, FontWeight? weight}) =>
      TextStyle(
        fontFamily: 'NotoSerif',
        fontSize: size,
        color: color,
        fontWeight: weight,
      );

  Widget _tile(
    Map<String, dynamic> voucher, {
    required bool owned,
    required int points,
    required bool expired,
    required int index,
  }) {
    final value = voucher['discountValue'];
    final amount = voucher['discountType'] == 'percent'
        ? '$value%'
        : value is num && value >= 1000 && value % 1000 == 0
        ? '${value ~/ 1000}K'
        : '$value';
    final target = voucher['target'] == 'ticket'
        ? 'vé bảo tàng · ${AppServices.catalog.museumName(voucher['museumId'].toString())}'
        : 'phí dịch vụ của app';
    final cost = voucher['pointsCost'] as int;
    final expires = DateTime.tryParse(voucher['expiresAt'] as String? ?? '');
    final through = voucher['redeemThrough'] as String?;
    final days = voucher['validDays'];
    final validity = owned && expires != null
        ? expired
              ? 'Hết hạn · ${_vietnamTime(expires).split(' ').first}'
              : 'Còn ${(expires.difference(DateTime.now()).inSeconds / 86400).ceil()} ngày'
        : !owned && through != null
        ? 'Đổi đến ${through.split('-').reversed.join('/')}'
        : !owned && days != null
        ? 'Dùng trong $days ngày'
        : null;
    final rose = index.isEven;
    final label = expired
        ? 'Hết hạn'
        : owned
        ? (widget.museumId == null ? 'Đã đổi' : 'Áp dụng')
        : 'Đổi';
    final muted = const Color(0xff8c7d78);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: expired ? const Color(0xfff3efeb) : const Color(0xfffcf7f1),
        border: Border.all(color: Colors.white),
        borderRadius: BorderRadius.circular(23),
        boxShadow: const [
          BoxShadow(
            color: Color(0x187d462f),
            blurRadius: 9,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          CustomPaint(
            painter: _TicketPainter(
              expired
                  ? const Color(0xffeae4df)
                  : rose
                  ? const Color(0xfff8dfd9)
                  : const Color(0xfff9ebd9),
            ),
            child: SizedBox(
              width: 86,
              height: 74,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: FittedBox(
                      child: Text(
                        amount,
                        style: _type(
                          26,
                          color: expired
                              ? muted
                              : rose
                              ? wine
                              : const Color(0xff885134),
                          weight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    'Giảm ngay',
                    style: _type(11, color: expired ? muted : ink),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  voucher['name'] as String,
                  style: _type(
                    14,
                    color: expired ? muted : ink,
                    weight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Áp dụng cho $target',
                  style: _type(12, color: expired ? muted : wine),
                ),
                if (validity != null) const SizedBox(height: 5),
                if (validity != null)
                  Row(
                    children: [
                      Icon(
                        Icons.calendar_month_outlined,
                        size: 13,
                        color: muted,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(validity, style: _type(11, color: muted)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed:
                _busy ||
                    expired ||
                    (owned ? widget.museumId == null : points < cost)
                ? null
                : owned
                ? () => Navigator.pop(context, voucher)
                : () => _redeem(voucher),
            style: TextButton.styleFrom(
              backgroundColor: wine,
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0xffe8ded8),
              disabledForegroundColor: muted,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: _type(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label),
                if (!expired && !owned)
                  const Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tab(bool expired, String label) {
    final selected = _showExpired == expired;
    final color = selected ? Colors.white : ink;
    return Expanded(
      child: Semantics(
        selected: selected,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            backgroundColor: selected ? wine : Colors.transparent,
            foregroundColor: color,
            minimumSize: const Size(0, 44),
          ),
          onPressed: () => setState(() => _showExpired = expired),
          icon: Icon(expired ? Icons.schedule : Icons.sell, size: 18),
          label: Text(label, style: _type(13, color: color)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: cream,
    body: CustomPaint(
      painter: const _PagePainter(),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton.filledTonal(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).backButtonTooltip,
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xfffcf8f2),
                        foregroundColor: ink,
                        elevation: 2,
                      ),
                      onPressed: () => Navigator.maybePop(context),
                      icon: const Icon(Icons.chevron_left),
                    ),
                  ),
                  Text('Voucher', style: _type(25, weight: FontWeight.bold)),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<dynamic>>(
                future: _data,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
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
                      ),
                    );
                  }
                  final data = snapshot.data!;
                  final points = data[0]['points'] as int;
                  final owned = (data[1] as List<Map<String, dynamic>>)
                      .where(_eligible)
                      .toList();
                  final offers = (data[2] as List<Map<String, dynamic>>).where(
                    _eligible,
                  );
                  final now = DateTime.now();
                  bool expired(Map<String, dynamic> v) {
                    final end = DateTime.tryParse(
                      v['expiresAt'] as String? ?? '',
                    );
                    return end != null && !now.isBefore(end);
                  }

                  final visible = owned
                      .where((v) => expired(v) == _showExpired)
                      .toList();
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 54),
                    children: [
                      Container(
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: const LinearGradient(
                            colors: [Color(0xff793532), Color(0xff542220)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            const Positioned(
                              right: -27,
                              top: -17,
                              bottom: -17,
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: DecoratedBox(
                                  decoration: ShapeDecoration(
                                    shape: CircleBorder(
                                      side: BorderSide(
                                        color: Color(0xffb58058),
                                        width: .7,
                                      ),
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      '✦',
                                      style: TextStyle(
                                        fontSize: 70,
                                        color: Color(0xffdfb17d),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 20,
                              ),
                              child: Row(
                                children: [
                                  Transform.rotate(
                                    angle: -.32,
                                    child: const Icon(
                                      Icons.confirmation_number_rounded,
                                      color: Color(0xffedc796),
                                      size: 46,
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Số voucher của bạn',
                                          style: _type(14, color: Colors.white),
                                        ),
                                        Text(
                                          '${owned.length}',
                                          style: _type(
                                            39,
                                            color: Colors.white,
                                            weight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 15),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xfff2e3d5),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Row(
                          children: [
                            _tab(false, 'Có thể dùng'),
                            _tab(
                              true,
                              'Đã hết hạn (${owned.where(expired).length})',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_error != null) Notice(_error!),
                      for (var i = 0; i < visible.length; i++)
                        _tile(
                          visible[i],
                          owned: true,
                          points: points,
                          expired: _showExpired,
                          index: i,
                        ),
                      if (!_showExpired)
                        for (final entry in offers.indexed)
                          _tile(
                            entry.$2,
                            owned: false,
                            points: points,
                            expired: false,
                            index: visible.length + entry.$1,
                          ),
                      if (visible.isEmpty && (_showExpired || offers.isEmpty))
                        Notice(
                          _showExpired
                              ? 'Chưa có voucher hết hạn.'
                              : 'Chưa có voucher phù hợp.',
                        ),
                      const Center(
                        child: Text(
                          '───────  ✦  ───────',
                          style: TextStyle(color: Color(0xffd6ae86)),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.info_outline, size: 14, color: wine),
                          const SizedBox(width: 6),
                          Text('Điểm có thể đổi: $points', style: _type(12)),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TicketPainter extends CustomPainter {
  const _TicketPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - 3, h = size.height;
    final ticket = Path()
      ..moveTo(9, 0)
      ..lineTo(w - 9, 0)
      ..quadraticBezierTo(w - 8, 8, w, 9)
      ..lineTo(w, h - 9)
      ..quadraticBezierTo(w - 8, h - 8, w - 9, h)
      ..lineTo(9, h)
      ..quadraticBezierTo(8, h - 8, 0, h - 9)
      ..lineTo(0, 9)
      ..quadraticBezierTo(8, 8, 9, 0)
      ..close();
    canvas.drawPath(ticket, Paint()..color = color);
    final gold = Paint()..color = const Color(0xffd5b794);
    canvas.drawPath(
      Path()
        ..moveTo(12, 6)
        ..quadraticBezierTo(12, 11, 16, 12)
        ..quadraticBezierTo(12, 12, 12, 17)
        ..quadraticBezierTo(12, 12, 8, 12)
        ..quadraticBezierTo(12, 11, 12, 6),
      gold,
    );
    for (double y = 1; y < h; y += 7) {
      canvas.drawLine(Offset(size.width, y), Offset(size.width, y + 4), gold);
    }
  }

  @override
  bool shouldRepaint(_TicketPainter old) => old.color != color;
}

class _PagePainter extends CustomPainter {
  const _PagePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()..color = const Color(0xff682a29);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(w * .34, 0)
        ..cubicTo(w * .29, 52, w * .1, 24, 0, 60)
        ..close(),
      paint,
    );
    Path wave(double offset) => Path()
      ..moveTo(0, h - 43 + offset)
      ..cubicTo(
        w * .26,
        h + 25 + offset,
        w * .30,
        h - 48 + offset,
        w * .53,
        h - 20 + offset,
      )
      ..cubicTo(
        w * .78,
        h + 7 + offset,
        w * .87,
        h - 18 + offset,
        w,
        h - 46 + offset,
      )
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(wave(-12), Paint()..color = const Color(0xfff3e4d4));
    canvas.drawPath(wave(3), paint);
    canvas.drawPath(
      wave(10),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = const Color(0xffc99e70),
    );
    final x = w - 39;
    canvas.drawPath(
      Path()
        ..moveTo(x, 62)
        ..quadraticBezierTo(x, 69, x + 8, 70)
        ..quadraticBezierTo(x, 70, x, 79)
        ..quadraticBezierTo(x, 71, x - 8, 70)
        ..quadraticBezierTo(x, 69, x, 62),
      Paint()..color = const Color(0xffd3a375),
    );
  }

  @override
  bool shouldRepaint(_PagePainter old) => false;
}
