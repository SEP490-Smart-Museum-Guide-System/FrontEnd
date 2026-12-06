import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smgs_mobile/models/experience.dart';
import 'package:smgs_mobile/screens/profile/profile_screen.dart';
import 'package:smgs_mobile/screens/profile/services_screen.dart';
import 'package:smgs_mobile/screens/profile/support_refund_screen.dart';
import 'package:smgs_mobile/services/app_services.dart';
import 'support/fake_services.dart';
import 'widget_test.dart' show host;

String _isoDate(int daysFromToday) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month, now.day).add(Duration(days: daysFromToday));
  final mm = d.month.toString().padLeft(2, '0');
  final dd = d.day.toString().padLeft(2, '0');
  return '${d.year}-$mm-$dd';
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppServices.auth = MockAuthService(
      initialUser: const VisitorUser(name: 'Huỳnh Minh Tâm', email: 'visitor@smgs.vn'),
    );
    AppServices.catalog = MockCatalogService();
  });

  testWidgets('ProfileScreen parses WalletResponse.balances VND balance and hides Cấn trừ khi mua badge', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await http.runWithClient(() async {
      await tester.pumpWidget(host(const ProfileScreen()));
      await tester.pumpAndSettle();

      expect(find.text('150.000 đ'), findsOneWidget);
      expect(find.text('Cấn trừ khi mua'), findsNothing);
      expect(find.text('Auto-deduct'), findsNothing);
    }, () => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/commerce/wallet/me')) {
        return http.Response(
          jsonEncode({
            'data': {
              'balances': [
                {'currency': 'VND', 'balance': 150000}
              ],
              'transactions': [],
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/gamification/me/points')) {
        return http.Response(jsonEncode({'data': {'points': 20}}), 200);
      }
      if (path.endsWith('/recognitions/collection')) {
        return http.Response(jsonEncode({'data': {'totalCollected': 0, 'items': []}}), 200);
      }
      return http.Response(jsonEncode({'data': []}), 200);
    }));
  });

  testWidgets('ServicesScreen retains cancelled refunded tickets under expired/cancelled section', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await http.runWithClient(() async {
      await tester.pumpWidget(host(const PurchasedServicesScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Vé đã hết hạn / Đã sử dụng (2)'), findsOneWidget);
      await tester.tap(find.text('Vé đã hết hạn / Đã sử dụng (2)'));
      await tester.pumpAndSettle();

      expect(find.text('Vé cổng Bảo tàng TP.HCM'), findsOneWidget);
      expect(find.text('Gói Bạn Thân'), findsOneWidget);
      expect(find.text('Đã hủy'), findsNWidgets(2));
    }, () => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/commerce/orders/me')) {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': '11111111-1111-1111-1111-111111111111',
                'productName': 'Vé cổng Bảo tàng TP.HCM',
                'productKind': 'admission',
                'amount': 50000,
                'refundedAmount': 50000,
                'currency': 'VND',
                'seats': 1,
                'status': 'cancelled',
                'visitDate': _isoDate(4),
                'paidAt': '2026-12-01T10:00:00Z',
                'cancelledAt': '2026-12-02T10:00:00Z',
              },
              {
                'id': '22222222-2222-2222-2222-222222222222',
                'productName': 'Gói Bạn Thân',
                'productKind': 'digital',
                'amount': 70000,
                'refundedAmount': 70000,
                'currency': 'VND',
                'seats': 1,
                'status': 'cancelled',
                'visitDate': _isoDate(5),
                'paidAt': '2026-12-01T11:00:00Z',
                'cancelledAt': '2026-12-02T11:00:00Z',
              },
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/admission-ticket')) {
        return http.Response(
          jsonEncode({
            'data': {
              'orderId': '11111111-1111-1111-1111-111111111111',
              'code': 'TKT-CANCEL-1',
              'quantity': 1,
              'used': 0,
              'remaining': 1,
              'visitDate': _isoDate(4),
              'canCheckIn': false,
            }
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(jsonEncode({'data': []}), 200);
    }));
  });

  testWidgets('SupportRefundScreen filters out cancelled & <2-day orders, tags [Loại: Hoàn tiền], and hides marker in UI', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String? postedBody;
    final submittedTickets = <Map<String, dynamic>>[];

    await http.runWithClient(() async {
      await tester.pumpWidget(host(const SupportRefundScreen()));
      await tester.pumpAndSettle();

      // Open order dropdown — only the >= 3 days paid order is selectable; cancelled and <2-day are filtered out.
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();

      expect(find.textContaining('Đơn Đủ Điều Kiện'), findsWidgets);
      expect(find.textContaining('Đơn Đã Hoàn'), findsNothing);
      expect(find.textContaining('Đơn Sát Ngày'), findsNothing);

      // Select eligible order
      await tester.tap(find.textContaining('#aaaaaaaa').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Đủ điều kiện hoàn 100%'), findsOneWidget);
      expect(find.textContaining('1 đơn còn dưới 2 ngày'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'Yêu cầu hoàn vé');
      await tester.enterText(find.byType(TextFormField).last, 'Đổi kế hoạch');
      await tester.tap(find.text('Gửi yêu cầu hỗ trợ'));
      await tester.pumpAndSettle();

      expect(postedBody, isNotNull);
      expect(postedBody!, startsWith('[Loại: Hoàn tiền]\n[Mã đơn: #aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa]\n'));
      expect(find.textContaining('[Loại:'), findsNothing);
      expect(find.textContaining('[Mã đơn: #aaaaaaaa]'), findsOneWidget);
    }, () => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/commerce/orders/me')) {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'cccccccc-cccc-cccc-cccc-cccccccccccc',
                'productName': 'Đơn Đã Hoàn',
                'amount': 50000,
                'refundedAmount': 50000,
                'currency': 'VND',
                'status': 'cancelled',
                'visitDate': _isoDate(5),
                'cancelledAt': '2026-12-01T10:00:00Z',
              },
              {
                'id': 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
                'productName': 'Đơn Sát Ngày',
                'amount': 80000,
                'refundedAmount': 0,
                'currency': 'VND',
                'status': 'paid',
                'visitDate': _isoDate(1),
              },
              {
                'id': 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
                'productName': 'Đơn Đủ Điều Kiện',
                'amount': 120000,
                'refundedAmount': 0,
                'currency': 'VND',
                'status': 'paid',
                'visitDate': _isoDate(4),
              },
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/complaints/me')) {
        return http.Response(
          jsonEncode({'data': submittedTickets}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/complaints') && request.method == 'POST') {
        final decoded = jsonDecode(request.body) as Map<String, dynamic>;
        postedBody = decoded['body']?.toString();
        submittedTickets.add({
          'id': 99,
          'subject': decoded['subject'],
          'body': postedBody,
          'status': 'New',
        });
        return http.Response(
          jsonEncode({'data': submittedTickets.last}),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(jsonEncode({'data': []}), 200);
    }));
  });

  testWidgets('SupportRefundScreen ignores expired or digitalCancelled orders when counting pending refunds', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await http.runWithClient(() async {
      await tester.pumpWidget(host(const SupportRefundScreen()));
      await tester.pumpAndSettle();

      expect(find.byType(DropdownButtonFormField<String?>), findsNothing);
      expect(
        find.text('Đơn hàng đủ điều kiện của bạn đang có yêu cầu hoàn tiền chờ duyệt bên dưới.'),
        findsNothing,
      );
      expect(find.textContaining('còn dưới 2 ngày'), findsNothing);
      expect(
        find.textContaining('Hiện bạn chưa có đơn hàng đã thanh toán nào đủ điều kiện hoàn tiền'),
        findsOneWidget,
      );
    }, () => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/commerce/orders/me')) {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': '9426bd35-0438-460d-ba7f-e1d1e7d4b384',
                'productName': 'Đơn cũ quá hạn',
                'amount': 90000,
                'refundedAmount': 0,
                'currency': 'VND',
                'status': 'paid',
                'visitDate': _isoDate(-1),
              },
              {
                'id': 'dddddddd-dddd-dddd-dddd-dddddddddddd',
                'productName': 'Gói số đã hủy phần số',
                'amount': 70000,
                'refundedAmount': 0,
                'digitalCancelledAt': '2026-12-05T10:00:00Z',
                'currency': 'VND',
                'status': 'paid',
                'visitDate': _isoDate(5),
              },
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (path.endsWith('/complaints/me')) {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 3,
                'subject': 'aaaa',
                'body': '[Mã đơn: #9426bd35-0438-460d-ba7f-e1d1e7d4b384]\naaaa',
                'status': 'New',
              },
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(jsonEncode({'data': []}), 200);
    }));
  });
}
