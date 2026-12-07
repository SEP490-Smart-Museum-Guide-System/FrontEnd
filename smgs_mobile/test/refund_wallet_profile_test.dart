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
import 'package:smgs_mobile/widgets/visit_complete_feedback_dialog.dart';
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

String _viDate(int daysFromToday) {
  final now = DateTime.now();
  final d = DateTime(now.year, now.month, now.day).add(Duration(days: daysFromToday));
  final mm = d.month.toString().padLeft(2, '0');
  final dd = d.day.toString().padLeft(2, '0');
  return '$dd/$mm/${d.year}';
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
      expect(find.text('Đã hoàn tiền'), findsNWidgets(2));
      expect(find.textContaining('Đã hoàn 50.000 VND vào ví'), findsOneWidget);
      expect(find.textContaining('Đã hoàn 70.000 VND vào ví'), findsOneWidget);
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

  testWidgets('SupportRefundScreen lists 3 order types, opens policy modal, blocks <2-day with modal popup, and submits 50%/100% cleanly', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String? postedBody;
    var postCount = 0;
    final submittedTickets = <Map<String, dynamic>>[];

    await http.runWithClient(() async {
      await tester.pumpWidget(host(const SupportRefundScreen()));
      await tester.pumpAndSettle();

      // Policy card is compact and opens full terms modal on tap
      expect(find.text('Chính sách & điều khoản hoàn tiền'), findsNothing);
      await tester.tap(find.text('Chính sách hoàn tiền vào ví SMGS'));
      await tester.pumpAndSettle();
      expect(find.text('Chính sách & điều khoản hoàn tiền'), findsOneWidget);
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();

      // Open order dropdown — shows visit date + museum name (no ID / secondary clutter), while filtering out cancelled/refunded orders
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();

      expect(find.text('${_viDate(4)} · Bảo tàng Lịch sử Quốc gia'), findsWidgets);
      expect(find.text('${_viDate(2)} · Bảo tàng Lịch sử Quốc gia'), findsWidgets);
      expect(find.text('${_viDate(1)} · Bảo tàng Lịch sử Quốc gia'), findsWidgets);
      expect(find.text('${_viDate(5)} · Bảo tàng Lịch sử Quốc gia'), findsNothing);
      expect(find.textContaining('Đơn Đủ Điều Kiện'), findsNothing);
      expect(find.textContaining('#bbbbbbbb'), findsNothing);
      expect(find.textContaining('#aaaaaaaa'), findsNothing);

      // Case 1: Select <2-day order -> submit -> warning modal blocks submission
      await tester.tap(find.text('${_viDate(1)} · Bảo tàng Lịch sử Quốc gia').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Đủ điều kiện hoàn'), findsNothing);
      expect(find.textContaining('Lưu ý:'), findsNothing);

      await tester.enterText(find.byType(TextFormField).first, 'Yêu cầu hoàn vé');
      await tester.enterText(find.byType(TextFormField).last, 'Đổi kế hoạch');
      await tester.tap(find.text('Gửi yêu cầu hỗ trợ'));
      await tester.pumpAndSettle();

      expect(find.text('Không đủ điều kiện hoàn tiền'), findsOneWidget);
      expect(postCount, 0);
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();

      // Case 2: Select 100% eligible order -> no green box, submits cleanly with SnackBar
      await tester.tap(find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('${_viDate(4)} · Bảo tàng Lịch sử Quốc gia').last);
      await tester.pumpAndSettle();

      expect(find.textContaining('Đủ điều kiện hoàn 100%'), findsNothing);

      await tester.tap(find.text('Gửi yêu cầu hỗ trợ'));
      await tester.pumpAndSettle();

      expect(postCount, 1);
      expect(postedBody, isNotNull);
      expect(postedBody!, startsWith('[Loại: Hoàn tiền]\n[Mã đơn: #aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa]\n'));
      expect(find.text('Đã gửi yêu cầu tới bộ phận hỗ trợ.'), findsOneWidget);
      expect(find.textContaining('[Loại:'), findsNothing);
      expect(find.textContaining('#REQ-'), findsNothing);
      expect(find.textContaining('[Mã đơn: #aaaaaaaa]'), findsOneWidget);
    }, () => MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/commerce/orders/me')) {
        return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'cccccccc-cccc-cccc-cccc-cccccccccccc',
                'museumId': 'museum_national',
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
                'museumId': 'museum_national',
                'productName': 'Đơn Sát Ngày',
                'amount': 80000,
                'refundedAmount': 0,
                'currency': 'VND',
                'status': 'paid',
                'visitDate': _isoDate(1),
              },
              {
                'id': 'dddddddd-dddd-dddd-dddd-dddddddddddd',
                'museumId': 'museum_national',
                'productName': 'Đơn Hoàn 50%',
                'amount': 100000,
                'refundedAmount': 0,
                'currency': 'VND',
                'status': 'paid',
                'visitDate': _isoDate(2),
              },
              {
                'id': 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
                'museumId': 'museum_national',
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
        postCount++;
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

  testWidgets('SupportRefundScreen ignores expired or digitalCancelled orders and omits inline orange/red notice clutter', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await http.runWithClient(() async {
      await tester.pumpWidget(host(const SupportRefundScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Chưa có đơn hàng cần hoàn'), findsOneWidget);
      expect(
        find.text('Đơn hàng đủ điều kiện của bạn đang có yêu cầu hoàn tiền chờ duyệt bên dưới.'),
        findsNothing,
      );
      expect(find.textContaining('còn dưới 2 ngày'), findsNothing);
      expect(
        find.textContaining('Hiện bạn chưa có đơn hàng đã thanh toán nào đủ điều kiện hoàn tiền'),
        findsNothing,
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

  testWidgets('SupportRefundScreen supports pre-selected service category and artifact subject', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        host(
          const SupportRefundScreen(
            initialCategory: 'service',
            initialSubject: 'Góp ý về hiện vật: Trống đồng',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Góp ý về hiện vật: Trống đồng'), findsOneWidget);
      expect(find.text('Chọn đơn hàng cần hoàn tiền'), findsNothing);
    }, () => MockClient((_) async => http.Response(jsonEncode({'data': []}), 200)));
  });

  testWidgets('FeedbackScreen shows hidden moderation notice and reason when hidden', (tester) async {
    await tester.pumpWidget(
      host(
        const FeedbackScreen(
          targetType: 'visit',
          targetId: '42',
          targetName: 'Bảo tàng Lịch sử',
          existingFeedback: {
            'id': 9,
            'overallRating': 3,
            'contentRating': 4,
            'tourRating': 3,
            'chatbotRating': 5,
            'comment': 'Nội dung cần kiểm duyệt',
            'moderationStatus': 'Hidden',
            'moderationNote': 'Ngôn từ chưa phù hợp',
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Đánh giá này đã bị ẩn do vi phạm tiêu chuẩn cộng đồng.'), findsOneWidget);
    expect(find.text('Lý do kiểm duyệt: Ngôn từ chưa phù hợp'), findsOneWidget);
  });

  testWidgets('ProfileScreen moves notification bell to top bar and SettingsAndSupportScreen omits general feedback', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(host(const ProfileScreen()));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
      expect(find.text('Cài đặt & Hỗ trợ'), findsNothing);
      expect(find.text('Tin nhắn hệ thống và thông báo mới'), findsNothing);

      await tester.pumpWidget(host(const SettingsAndSupportScreen()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Hỗ trợ & hoàn tiền'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Hỗ trợ & hoàn tiền'), findsOneWidget);
      expect(find.text('Góp ý trải nghiệm'), findsNothing);
      expect(find.text('Nhập mã xác thực email'), findsNothing);
      expect(find.text('Gửi lại email xác thực'), findsNothing);
      expect(find.text('Đổi mật khẩu'), findsNothing);
    }, () => MockClient((_) async => http.Response(jsonEncode({'data': []}), 200)));
  });

  testWidgets('VisitCompleteFeedbackDialog with startAtFeedback opens 4-criteria rating form directly', (tester) async {
    Map<String, dynamic>? submitted;
    await http.runWithClient(() async {
      await tester.pumpWidget(
        host(
          const VisitCompleteFeedbackDialog(
            visitId: 55,
            museumName: 'Bảo tàng Mỹ thuật',
            startAtFeedback: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Đánh giá trải nghiệm'), findsOneWidget);
      expect(find.text('Đánh giá chung chuyến tham quan *'), findsOneWidget);
      expect(find.text('Hỗ trợ của Trợ lý AI Di sản'), findsOneWidget);

      await tester.ensureVisible(find.text('Gửi đánh giá'));
      await tester.tap(find.text('Gửi đánh giá'));
      await tester.pumpAndSettle();

      expect(find.text('Cảm ơn bạn rất nhiều!'), findsOneWidget);
      expect(submitted?['visitId'], 55);
      expect(submitted?['overallRating'], 5);
      expect(submitted?['contentRating'], 5);
      expect(submitted?['tourRating'], 5);
      expect(submitted?['chatbotRating'], 5);
    }, () => MockClient((request) async {
      if (request.url.path.endsWith('/feedbacks') && request.method == 'POST') {
        submitted = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode({'data': {'id': 101}}), 200);
      }
      return http.Response(jsonEncode({'data': []}), 200);
    }));
  });
}
