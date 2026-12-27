import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smgs_mobile/models/experience.dart';
import 'package:smgs_mobile/screens/profile/order_detail_screen.dart';
import 'package:smgs_mobile/screens/profile/services_screen.dart';
import 'package:smgs_mobile/services/app_services.dart';
import 'package:smgs_mobile/services/group_key_store.dart';
import 'support/fake_services.dart';
import 'widget_test.dart' show host, tapText;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppServices.auth = MockAuthService();
    AppServices.catalog = MockCatalogService();
  });

  group('Admission Ticket & Combo Purchasing (ServicesScreen)', () {
    testWidgets('renders combo purchase view with admission tickets and optional digital guide', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(host(const ServicesScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Vé tham quan tiêu chuẩn'), findsOneWidget);
        expect(find.text('40.000 VND'), findsWidgets);
        expect(find.text('1 người · 1 mã QR'), findsOneWidget);
        expect(find.text('Thuyết minh AI & Hiện vật 3D'), findsOneWidget);
        expect(find.text('Đặt vé ngay'), findsOneWidget);

        // Verify counter: starts at 1
        expect(find.text('1'), findsWidgets);
        await tester.tap(find.byIcon(Icons.add).first);
        await tester.pumpAndSettle();
        expect(find.text('2'), findsOneWidget);

        // Subtotal: 2 * 40k = 80k + 50k = 130k
        expect(find.text('130.000 VND'), findsOneWidget);

        // Toggle off digital package: total becomes 80k
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(find.text('80.000 VND'), findsWidgets);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/api/museums')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': '1', 'name': 'Bảo tàng Lịch sử Quốc gia'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/admission-offers')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 101, 'name': 'Vé tham quan tiêu chuẩn', 'price': 40000, 'isActive': true},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/products')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 201,
                  'name': 'Gói thuyết minh AI & 3D',
                  'price': 50000,
                  'kind': 'digital',
                  'seats': 1,
                  'validityHours': 24,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets('allows selecting different digital packages via visual tier cards when multiple exist', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(host(const ServicesScreen()));
        await tester.pumpAndSettle();

        // Starts with hihi (20.000 VND): 40.000 ticket + 20.000 digital = 60.000 VND
        expect(find.text('60.000 VND'), findsOneWidget);
        expect(find.text('hihi'), findsOneWidget);
        expect(find.text('Combo 3 người'), findsOneWidget);

        // Tap visual tier card to pick Combo 3 người (50.000 VND)
        await tester.tap(find.text('Combo 3 người'));
        await tester.pumpAndSettle();

        // New total: 40.000 ticket + 50.000 digital = 90.000 VND
        expect(find.text('90.000 VND'), findsOneWidget);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/api/museums')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': '1', 'name': 'Bảo tàng Lịch sử Quốc gia'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/admission-offers')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 101, 'name': 'Vé tham quan tiêu chuẩn', 'price': 40000, 'isActive': true},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/products')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 201,
                  'name': 'hihi',
                  'price': 20000,
                  'kind': 'digital',
                  'seats': 1,
                  'validityHours': 24,
                },
                {
                  'id': 202,
                  'name': 'Combo 3 người',
                  'price': 50000,
                  'kind': 'digital',
                  'seats': 3,
                  'validityHours': 24,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets('supports custom digital user count in combo dropdown and formats VND cleanly in digital-only mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      AppServices.auth = MockAuthService(
        initialUser: const VisitorUser(name: 'Khách test', email: 'visitor@smgs.vn'),
      );

      Map<String, dynamic>? submittedBody;

      await http.runWithClient(() async {
        await tester.pumpWidget(host(const ServicesScreen()));
        await tester.pumpAndSettle();

        // Switch to digital-only mode via top segmented control and verify clean pass list
        await tapText(tester, 'Chỉ Audio & 3D');
        expect(find.text('70.000 VND'), findsWidgets);
        expect(find.text('150.000 VND'), findsWidgets);
        expect(find.text('70000.0 VND'), findsNothing);
        expect(find.text('Tư liệu số & Thuyết minh'), findsNothing);
        expect(find.text('Quyền lợi'), findsNothing);
        expect(find.text('Mua gói ngay'), findsOneWidget);

        // Return to combo mode via top segmented control
        await tapText(tester, 'Vé tham quan');

        // Select custom group tile
        await tapText(tester, 'Đoàn tùy chỉnh');

        // Enter 6 custom digital users: 40.000 ticket + 6 * 35.000 (210.000) = 250.000 VND
        await tester.enterText(find.byKey(const ValueKey('combo-custom-seats-input')), '6');
        await tester.pumpAndSettle();
        expect(find.text('35.000 × 6 = 210.000 VND'), findsOneWidget);
        expect(find.text('250.000 VND'), findsOneWidget);

        // Proceed to checkout and submit admission order
        final bookBtn = find.text('Đặt vé ngay');
        await tester.ensureVisible(bookBtn);
        await tester.pumpAndSettle();
        await tester.tap(bookBtn);
        await tester.pumpAndSettle();
        expect(find.text('210.000 VND'), findsOneWidget);
        expect(find.text('250.000 VND'), findsWidgets);

        await tapText(tester, 'Tạo đơn và yêu cầu thanh toán');
        expect(submittedBody, isNotNull);
        expect(submittedBody!['digitalProductId'], 201);
        expect(submittedBody!['customSeats'], 6);
        expect(submittedBody!['quantity'], 1);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/api/museums')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': '1', 'name': 'Bảo tàng Lịch sử Quốc gia'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/admission-offers')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 101, 'name': 'Vé tham quan tiêu chuẩn', 'price': 40000, 'isActive': true},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/products')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 201,
                  'name': 'Gói cá nhân',
                  'price': 35000.0,
                  'currency': 'VND',
                  'kind': 'digital',
                  'seats': 1,
                  'validityHours': 24,
                  'resourceIds': [1, 2],
                },
                {
                  'id': 202,
                  'name': 'Gói Bạn Thân',
                  'price': 70000.0,
                  'currency': 'VND',
                  'kind': 'digital',
                  'seats': 2,
                  'validityHours': 24,
                },
                {
                  'id': 203,
                  'name': 'Gói Bạn Bè',
                  'price': 150000.0,
                  'currency': 'VND',
                  'kind': 'digital',
                  'seats': 5,
                  'validityHours': 24,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/commerce/wallet/me')) {
          return http.Response(
            jsonEncode({'data': {'balances': []}}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.endsWith('/admission-orders')) {
          submittedBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'data': {
                'id': 'order-combo-custom',
                'amount': 250000,
                'currency': 'VND',
                'status': 'pending',
              },
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/commerce/orders/order-combo-custom/payments/sepay') {
          return http.Response(
            jsonEncode({'data': {'status': 'pending'}}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });
  });

  group('Admission Ticket QR & Boarding Pass (OrderDetailScreen)', () {
    testWidgets('displays Boarding Pass with QrImageView and item breakdown', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(host(const OrderDetailScreen(orderId: '99')));
        await tester.pumpAndSettle();

        expect(find.text('VÉ VÀO CỔNG ĐIỆN TỬ'), findsOneWidget);
        expect(find.text('Hợp lệ vào cổng'), findsOneWidget);
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.textContaining('TICK-MUSEUM-ABC123XYZ'), findsOneWidget);

        // Verify item breakdown and cancel button
        expect(find.text('CHI TIẾT MÓN TRONG ĐƠN'), findsOneWidget);
        expect(find.text('Hủy vé vào cổng'), findsOneWidget);
        expect(find.text('Hủy gói thuyết minh'), findsOneWidget);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/commerce/orders/me')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': 99,
                  'productName': 'Vé vào cổng + Gói thuyết minh AI',
                  'amount': 90000,
                  'currency': 'VND',
                  'status': 'paid',
                  'seats': 1,
                  'visitDate': '2026-12-10',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/transactions')) {
          return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (path.contains('/admission-ticket')) {
          return http.Response(
            jsonEncode({
              'data': {
                'code': 'TICK-MUSEUM-ABC123XYZ',
                'visitDate': '2026-12-10',
                'museumId': 1,
                'quantity': 1,
                'used': 0,
                'remaining': 1,
                'canCheckIn': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/items')) {
          return http.Response(
            jsonEncode({
              'data': {
                'ticketAmount': 40000,
                'digitalAmount': 50000,
                'ticketCancelledAt': null,
                'digitalCancelledAt': null,
                'ticketRefundedAmount': 0,
                'digitalRefundedAmount': 0,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets('PaymentSuccessScreen and OrderDetailScreen render UUID order and invoice without overflow at 320px', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Verify PaymentSuccessScreen does not overflow on long UUID order ID
      await http.runWithClient(() async {
        await tester.pumpWidget(
          host(
            const PaymentSuccessScreen(
              museumId: '1',
              order: {
                'id': '4868fd8e-b6c1-4ca9-ad47-041564c798be',
                'productName': 'Gói test trải nghiệm dài',
                'amount': 100000.0,
                'currency': 'VND',
                'productKind': 'admission_and_digital',
                'seats': 1,
                'validityHours': 24,
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('100.000 VND'), findsOneWidget);
        expect(find.text('#4868FD8E'), findsOneWidget);
      }, () => MockClient((request) async => http.Response(jsonEncode({'data': []}), 200)));

      // 2. Verify OrderDetailScreen renders cleanly without Invoice/Transactions clutter or overflow
      await http.runWithClient(() async {
        await tester.pumpWidget(host(const OrderDetailScreen(orderId: '4868fd8e-b6c1-4ca9-ad47-041564c798be')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('VÉ VÀO CỔNG ĐIỆN TỬ'), findsOneWidget);
        expect(find.text('HÓA ĐƠN ĐIỆN TỬ'), findsNothing);
        expect(find.text('Các lần thanh toán'), findsNothing);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/commerce/orders/me')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': '4868fd8e-b6c1-4ca9-ad47-041564c798be',
                  'productName': 'Gói test',
                  'productKind': 'admission_and_digital',
                  'amount': 100000,
                  'currency': 'VND',
                  'status': 'paid',
                  'seats': 1,
                  'visitDate': '2026-11-29',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/admission-ticket')) {
          return http.Response(
            jsonEncode({
              'data': {
                'code': '457DCEB02ADFB8D1D7CDA1CF01F8D22D06AF91757386E5761F87823D7EC24938',
                'visitDate': '2026-11-29',
                'museumId': 1,
                'quantity': 1,
                'used': 0,
                'remaining': 1,
                'canCheckIn': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));

      // 3. Verify PurchasedServicesScreen ("Vé của tôi") renders QR ticket directly without wallet or crash at 320px
      await http.runWithClient(() async {
        await tester.pumpWidget(host(const PurchasedServicesScreen()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Vé của tôi'), findsOneWidget);
        expect(find.text('QR vé & Mã nhóm'), findsOneWidget);
        expect(find.text('Ví điện tử của tôi'), findsNothing);
        expect(find.byType(QrImageView), findsOneWidget);
        expect(find.text('Nhập mã nhóm'), findsOneWidget);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/commerce/orders/me')) {
          return http.Response(
            jsonEncode({
              'data': [
                {
                  'id': '4868fd8e-b6c1-4ca9-ad47-041564c798be',
                  'productName': 'Gói test',
                  'productKind': 'admission_and_digital',
                  'amount': 100000,
                  'currency': 'VND',
                  'status': 'paid',
                  'seats': 1,
                  'visitDate': '2026-11-29',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/admission-ticket')) {
          return http.Response(
            jsonEncode({
              'data': {
                'code': '457DCEB02ADFB8D1D7CDA1CF01F8D22D06AF91757386E5761F87823D7EC24938',
                'visitDate': '2026-11-29',
                'museumId': 1,
                'quantity': 1,
                'used': 0,
                'remaining': 1,
                'canCheckIn': true,
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets(
      'PurchasedServicesScreen shows cached group key inline, shows pending orders, and collapses expired tickets',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await GroupKeyStore.save(
          'order-active-group',
          key: '684B0E50F89B1BD000312BA93955A01122B474AA82AB5934261C1BF1A4464A1F',
          remainingClaims: 3,
        );

        await http.runWithClient(() async {
          await tester.pumpWidget(host(const PurchasedServicesScreen()));
          await tester.pumpAndSettle();

          // Active combo order shows QR + inline cached group key, no wallet.
          expect(find.text('Ví điện tử của tôi'), findsNothing);
          expect(find.byType(QrImageView), findsOneWidget);
          expect(find.text('Mã vé nhóm (4 người)'), findsOneWidget);
          expect(
            find.text('684B0E50F89B1BD000312BA93955A01122B474AA82AB5934261C1BF1A4464A1F'),
            findsOneWidget,
          );

          // Pending orders are shown so users can resume payment or cancel to release wallet holds (B11).
          expect(find.text('Đơn hàng chờ thanh toán'), findsOneWidget);
          expect(find.text('Đơn test lỗi chưa thanh toán'), findsOneWidget);

          // Expired/used tickets are collapsed initially.
          expect(find.text('Vé đã hết hạn / Đã sử dụng (2)'), findsOneWidget);
          expect(find.text('Vé đã quét hết'), findsNothing);
          expect(find.text('Vé quá hạn'), findsNothing);

          // Tap collapsible header to expand expired tickets list.
          final expiredHeader = find.text('Vé đã hết hạn / Đã sử dụng (2)');
          await tester.ensureVisible(expiredHeader);
          await tester.pumpAndSettle();
          await tester.tap(expiredHeader);
          await tester.pumpAndSettle();

          expect(find.text('Vé đã quét hết'), findsOneWidget);
          expect(find.text('Vé quá hạn'), findsOneWidget);
          expect(find.text('Đã dùng hết'), findsOneWidget);
          expect(find.text('Hết hạn'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/commerce/orders/me')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'order-active-group',
                    'productName': 'Combo Gia Đình',
                    'productKind': 'admission_and_digital',
                    'amount': 150000,
                    'currency': 'VND',
                    'status': 'paid',
                    'seats': 4,
                    'visitDate': '2099-12-31',
                  },
                  {
                    'id': 'order-pending-test',
                    'productName': 'Đơn test lỗi chưa thanh toán',
                    'productKind': 'admission',
                    'amount': 50000,
                    'currency': 'VND',
                    'status': 'pending',
                    'seats': 1,
                    'visitDate': '2099-12-31',
                  },
                  {
                    'id': 'order-used-up',
                    'productName': 'Vé đã quét hết',
                    'productKind': 'admission',
                    'amount': 50000,
                    'currency': 'VND',
                    'status': 'paid',
                    'seats': 1,
                    'visitDate': '2099-12-31',
                  },
                  {
                    'id': 'order-past-date',
                    'productName': 'Vé quá hạn',
                    'productKind': 'admission',
                    'amount': 50000,
                    'currency': 'VND',
                    'status': 'paid',
                    'seats': 1,
                    'visitDate': '2020-01-01',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/order-active-group/admission-ticket')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'code': '457DCEB02ADFB8D1D7CDA1CF01F8D22D06AF91757386E5761F87823D7EC24938',
                  'visitDate': '2099-12-31',
                  'museumId': 1,
                  'quantity': 4,
                  'used': 0,
                  'remaining': 4,
                  'canCheckIn': true,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/order-used-up/admission-ticket')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'code': '1111111111111111111111111111111111111111111111111111111111111111',
                  'visitDate': '2099-12-31',
                  'museumId': 1,
                  'quantity': 1,
                  'used': 1,
                  'remaining': 0,
                  'canCheckIn': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/order-past-date/admission-ticket')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'code': '2222222222222222222222222222222222222222222222222222222222222222',
                  'visitDate': '2020-01-01',
                  'museumId': 1,
                  'quantity': 1,
                  'used': 0,
                  'remaining': 1,
                  'canCheckIn': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }));
      },
    );

    testWidgets(
      'PurchasedServicesScreen distinguishes future scheduled passes from active passes',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await http.runWithClient(() async {
          await tester.pumpWidget(host(const PurchasedServicesScreen()));
          await tester.pumpAndSettle();

          expect(find.text('Gói bạn B đặt trước'), findsOneWidget);
          expect(find.text('Gói dùng hôm nay'), findsOneWidget);
          expect(find.text('Chưa đến hiệu lực'), findsOneWidget);
          expect(find.text('Đang có hiệu lực'), findsOneWidget);
          expect(find.textContaining('Hiệu lực từ:'), findsNWidgets(2));
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/commerce/passes/me')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'pass-future-1',
                    'orderId': 'order-future-1',
                    'museumId': 1,
                    'productName': 'Gói bạn B đặt trước',
                    'claimedAt': '2099-12-14T17:00:00Z',
                    'expiresAt': '2099-12-15T17:00:00Z',
                    'isValid': true,
                  },
                  {
                    'id': 'pass-active-1',
                    'orderId': 'order-active-1',
                    'museumId': 1,
                    'productName': 'Gói dùng hôm nay',
                    'claimedAt': '2020-01-01T00:00:00Z',
                    'expiresAt': '2099-12-31T17:00:00Z',
                    'isValid': true,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }));
      },
    );

    testWidgets(
      'PurchasedServicesScreen shows museum name on redeemed passes, moves expired-by-time passes to history, and does not open friend OrderDetail on tap',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await http.runWithClient(() async {
          await tester.pumpWidget(host(const PurchasedServicesScreen()));
          await tester.pumpAndSettle();

          // Active redeemed pass resolves museum name from catalog and displays it cleanly.
          expect(find.text('Gói Bạn Thân'), findsOneWidget);
          expect(find.text('Bảo tàng Lịch sử Quốc gia'), findsOneWidget);
          expect(find.text('Đang có hiệu lực'), findsOneWidget);

          // Expired-by-time redeemed pass moves to collapsed history section even if isValid was true.
          expect(find.text('Gói Hết Giờ'), findsNothing);
          final expiredHeader = find.text('Vé đã hết hạn / Đã sử dụng (1)');
          expect(expiredHeader, findsOneWidget);
          await tester.ensureVisible(expiredHeader);
          await tester.pumpAndSettle();
          await tester.tap(expiredHeader);
          await tester.pumpAndSettle();

          expect(find.text('Gói Hết Giờ'), findsOneWidget);
          expect(find.textContaining('Bảo tàng Lịch sử Quốc gia · Hết hạn:'), findsOneWidget);

          // Tapping expired redeemed pass must NOT open OrderDetailScreen (Friend B does not own Friend A's order).
          await tester.tap(find.text('Gói Hết Giờ'));
          await tester.pumpAndSettle();
          expect(find.text('Chi tiết đơn hàng'), findsNothing);
          expect(find.text('Không tìm thấy đơn hàng của bạn.'), findsNothing);
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/commerce/passes/me')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'pass-redeem-active',
                    'orderId': 'friend-a-order-1',
                    'museumId': 'museum_national',
                    'productName': 'Gói Bạn Thân',
                    'claimedAt': '2020-01-01T00:00:00Z',
                    'expiresAt': '2099-12-31T17:00:00Z',
                    'isValid': true,
                  },
                  {
                    'id': 'pass-redeem-expired',
                    'orderId': 'friend-a-order-2',
                    'museumId': 'museum_national',
                    'productName': 'Gói Hết Giờ',
                    'claimedAt': '2020-01-01T00:00:00Z',
                    'expiresAt': '2020-01-01T23:59:59Z',
                    'isValid': true,
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }));
      },
    );

    testWidgets(
      'OrderDetailScreen shows Sắp tới on future admission-only order and cancels via /cancel endpoint',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        String? cancelPath;

        await http.runWithClient(() async {
          await tester.pumpWidget(host(const OrderDetailScreen(orderId: 'admission-only-1')));
          await tester.pumpAndSettle();

          expect(find.text('Sắp tới'), findsOneWidget);
          expect(find.text('Đã dùng hết'), findsNothing);
          expect(find.text('Vé vào cổng (2 người)'), findsOneWidget);

          await tapText(tester, 'Hủy vé vào cổng');
          expect(find.textContaining('Hoàn 100% (80.000 VND)'), findsOneWidget);
          await tapText(tester, 'Xác nhận hủy');

          expect(cancelPath, '/api/commerce/orders/admission-only-1/cancel');
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/commerce/orders/me')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'admission-only-1',
                    'productName': 'Vé vào cổng tiêu chuẩn',
                    'productKind': 'admission',
                    'amount': 80000,
                    'currency': 'VND',
                    'status': 'paid',
                    'seats': 2,
                    'visitDate': '2099-12-15',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/admission-ticket')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'code': 'TICK-FUTURE-2',
                  'visitDate': '2099-12-15',
                  'museumId': 1,
                  'quantity': 2,
                  'used': 0,
                  'remaining': 2,
                  'canCheckIn': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/items') && request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'data': {
                  'ticketAmount': 80000,
                  'digitalAmount': 0,
                  'ticketCancelledAt': null,
                  'digitalCancelledAt': null,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.endsWith('/cancel') && request.method == 'POST') {
            cancelPath = path;
            return http.Response(jsonEncode({'data': {'message': 'Đã hủy đơn.'}}), 200);
          }
          return http.Response(jsonEncode({'data': []}), 200);
        }));
      },
    );

    testWidgets(
      'OrderDetailScreen allows cancelling paid digital-only orders and uses ticket quantity on custom-seat combo',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(420, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        String? cancelPath;

        // 1. Paid digital-only order
        await http.runWithClient(() async {
          await tester.pumpWidget(host(const OrderDetailScreen(orderId: 'digital-only-1')));
          await tester.pumpAndSettle();

          expect(find.text('Hủy đơn'), findsOneWidget);
          await tapText(tester, 'Hủy đơn');
          expect(find.textContaining('Hoàn 100% (70.000 VND)'), findsOneWidget);
          await tapText(tester, 'Xác nhận hủy');
          expect(cancelPath, '/api/commerce/orders/digital-only-1/cancel');
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/commerce/orders/me')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'digital-only-1',
                    'productName': 'Gói Bạn Thân',
                    'productKind': 'digital',
                    'amount': 70000,
                    'currency': 'VND',
                    'status': 'paid',
                    'seats': 2,
                    'visitDate': '2099-12-15',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/admission-ticket') || path.contains('/items')) {
            return http.Response(jsonEncode({'message': 'Not found'}), 404);
          }
          if (path.endsWith('/cancel') && request.method == 'POST') {
            cancelPath = path;
            return http.Response(jsonEncode({'data': {'message': 'Đã hủy gói số.'}}), 200);
          }
          return http.Response(jsonEncode({'data': []}), 200);
        }));

        // 2. Combined order with 2 admission tickets and 6 custom digital seats
        await http.runWithClient(() async {
          await tester.pumpWidget(host(const OrderDetailScreen(orderId: 'combo-custom-1')));
          await tester.pumpAndSettle();

          expect(find.text('Vé vào cổng (2 người)'), findsOneWidget);
          await tapText(tester, 'Hủy gói thuyết minh');
          expect(find.textContaining('Hoàn 100% (210.000 VND)'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, () => MockClient((request) async {
          final path = request.url.path;
          if (path.contains('/commerce/orders/me')) {
            return http.Response(
              jsonEncode({
                'data': [
                  {
                    'id': 'combo-custom-1',
                    'productName': 'Vé tiêu chuẩn + Gói số',
                    'productKind': 'admission_and_digital',
                    'amount': 290000,
                    'currency': 'VND',
                    'status': 'paid',
                    'seats': 6,
                    'visitDate': '2099-12-15',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/admission-ticket')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'code': 'TICK-COMBO-2',
                  'visitDate': '2099-12-15',
                  'museumId': 1,
                  'quantity': 2,
                  'used': 0,
                  'remaining': 2,
                  'canCheckIn': false,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (path.contains('/items')) {
            return http.Response(
              jsonEncode({
                'data': {
                  'ticketAmount': 80000,
                  'digitalAmount': 210000,
                  'ticketCancelledAt': null,
                  'digitalCancelledAt': null,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode({'data': []}), 200);
        }));
      },
    );
  });

  group('Checkout Idempotency & Error Handling (ServiceCheckoutScreen)', () {
    testWidgets('sends checkoutRequestId on admission order without voucher and reuses same ID after timeout retry', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final checkoutIds = <String>[];
      var orderAttempt = 0;
      final uuidPattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

      await http.runWithClient(() async {
        await tester.pumpWidget(
          host(
            ServiceCheckoutScreen(
              museumId: '1',
              isAdmissionOrder: true,
              admissionProductId: 21,
              quantity: 2,
              ticketName: 'Vé tiêu chuẩn',
              ticketPrice: 40000,
              visitDate: DateTime(2026, 12, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tapText(tester, 'Tạo đơn và yêu cầu thanh toán');

        expect(find.textContaining('Mã phiên được giữ nguyên'), findsOneWidget);

        await tapText(tester, 'Thử lại tạo đơn');

        expect(checkoutIds, hasLength(2));
        expect(checkoutIds[0], matches(uuidPattern));
        expect(checkoutIds[1], equals(checkoutIds[0]));
        expect(find.textContaining('ứng dụng chưa kích hoạt dịch vụ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/commerce/wallet/me')) {
          return http.Response(jsonEncode({'data': {'balances': []}}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (path.endsWith('/admission-orders')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          checkoutIds.add(body['checkoutRequestId'] as String);
          expect(body['productId'], 21);
          expect(body['quantity'], 2);
          orderAttempt++;
          if (orderAttempt == 1) {
            throw TimeoutException('Timed out');
          }
          return http.Response(
            jsonEncode({
              'data': {
                'id': 'order-admission-1',
                'amount': 80000,
                'currency': 'VND',
                'status': 'pending',
              },
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/commerce/orders/order-admission-1/payments/sepay') {
          return http.Response(
            jsonEncode({'data': {'status': 'pending'}}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets('handles 409 Conflict without auto-retry and resets checkoutRequestId only on user refresh at 320px width', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final checkoutIds = <String>[];
      var orderAttempt = 0;

      await http.runWithClient(() async {
        await tester.pumpWidget(
          host(
            ServiceCheckoutScreen(
              museumId: '1',
              product: const {
                'id': 12,
                'name': 'Gói thuyết minh AI',
                'price': 50000,
                'seats': 1,
                'validityHours': 24,
              },
              visitDate: DateTime(2026, 12, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tapText(tester, 'Tạo đơn và yêu cầu thanh toán');

        // Must not auto-retry with a new ID in background
        expect(checkoutIds, hasLength(1));
        expect(find.textContaining('Mã checkout này đã được dùng cho nội dung đơn hàng khác.'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tapText(tester, 'Khởi tạo phiên đặt đơn mới');

        // Reset unlocks checkout with fresh state and zero auto-submit
        expect(checkoutIds, hasLength(1));
        expect(find.textContaining('Mã checkout này đã được dùng'), findsNothing);

        await tapText(tester, 'Tạo đơn và yêu cầu thanh toán');

        expect(checkoutIds, hasLength(2));
        expect(checkoutIds[1], isNot(equals(checkoutIds[0])));
        expect(find.textContaining('ứng dụng chưa kích hoạt dịch vụ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/commerce/wallet/me')) {
          return http.Response(jsonEncode({'data': {'balances': []}}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (path.endsWith('/commerce/orders')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          checkoutIds.add(body['checkoutRequestId'] as String);
          orderAttempt++;
          if (orderAttempt == 1) {
            return http.Response(
              jsonEncode({'message': 'Mã checkout này đã được dùng cho nội dung đơn hàng khác.'}),
              409,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(
            jsonEncode({
              'data': {
                'id': 'order-digital-2',
                'amount': 50000,
                'currency': 'VND',
                'status': 'pending',
              },
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/commerce/orders/order-digital-2/payments/sepay') {
          return http.Response(
            jsonEncode({'data': {'status': 'pending'}}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets('rotates checkoutRequestId when visitDate is modified', (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final checkoutIds = <String>[];
      var orderAttempt = 0;

      await http.runWithClient(() async {
        await tester.pumpWidget(
          host(
            ServiceCheckoutScreen(
              museumId: '1',
              product: const {
                'id': 12,
                'name': 'Gói thuyết minh AI',
                'price': 50000,
                'seats': 1,
                'validityHours': 24,
              },
              visitDate: DateTime(2026, 12, 20),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tapText(tester, 'Tạo đơn và yêu cầu thanh toán');

        expect(checkoutIds, hasLength(1));

        // Change visitDate via date picker to the next day (21)
        await tapText(tester, 'Đổi ngày');

        await tester.tap(find.text('21'));
        await tester.tap(find.text('CHỌN NGÀY'));
        await tester.pumpAndSettle();

        await tapText(tester, 'Tạo đơn và yêu cầu thanh toán');

        expect(checkoutIds, hasLength(2));
        expect(checkoutIds[1], isNot(equals(checkoutIds[0])));
        expect(tester.takeException(), isNull);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/commerce/wallet/me')) {
          return http.Response(jsonEncode({'data': {'balances': []}}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
        }
        if (path.endsWith('/commerce/orders')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          checkoutIds.add(body['checkoutRequestId'] as String);
          orderAttempt++;
          if (orderAttempt == 1) {
            throw TimeoutException('Timed out');
          }
          return http.Response(
            jsonEncode({
              'data': {
                'id': 'order-digital-3',
                'amount': 50000,
                'currency': 'VND',
                'status': 'pending',
              },
            }),
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path == '/api/commerce/orders/order-digital-3/payments/sepay') {
          return http.Response(
            jsonEncode({'data': {'status': 'pending'}}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });

    testWidgets('suggests buying 1 5-person ticket when selecting quantity 5 for 1-person ticket and switches on tap', (tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await http.runWithClient(() async {
        await tester.pumpWidget(host(const ServicesScreen()));
        await tester.pumpAndSettle();

        // Initially 1 x 1-person ticket: no suggestion
        expect(find.byKey(const ValueKey('admission-group-suggestion')), findsNothing);

        // Tap + four times to reach quantity 5 (5 x 40k = 200k)
        final addBtn = find.byIcon(Icons.add).first;
        for (var i = 0; i < 4; i++) {
          await tester.tap(addBtn);
          await tester.pumpAndSettle();
        }

        // Suggestion banner appears for 1 x Vé nhóm 5 người (180k, saving 20k)
        final banner = find.byKey(const ValueKey('admission-group-suggestion'));
        expect(banner, findsOneWidget);
        expect(
          find.descendant(
            of: banner,
            matching: find.textContaining('Mua 1 Vé nhóm 5 người (5 người) với 180.000 VND — tiết kiệm 20.000 VND'),
          ),
          findsOneWidget,
        );

        // Tap "Chọn" inside the suggestion banner
        await tester.tap(find.descendant(of: banner, matching: find.text('Chọn')));
        await tester.pumpAndSettle();

        // Switched to 1 x Vé nhóm 5 người: suggestion disappears and total is 180k
        expect(find.byKey(const ValueKey('admission-group-suggestion')), findsNothing);
        expect(find.text('1 vé nhóm (5 người)'), findsOneWidget);
        expect(find.text('180.000 VND'), findsWidgets);
      }, () => MockClient((request) async {
        final path = request.url.path;
        if (path.contains('/api/museums')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': '1', 'name': 'Bảo tàng Lịch sử Quốc gia'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/admission-offers')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 101, 'name': 'Vé 1 người', 'price': 40000, 'seats': 1, 'isActive': true},
                {'id': 102, 'name': 'Vé nhóm 5 người', 'price': 180000, 'seats': 5, 'isActive': true},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (path.contains('/products')) {
          return http.Response(
            jsonEncode({'data': []}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(jsonEncode({'data': []}), 200, headers: {'content-type': 'application/json; charset=utf-8'});
      }));
    });
  });
}
