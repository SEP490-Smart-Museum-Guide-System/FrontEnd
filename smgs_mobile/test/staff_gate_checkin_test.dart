import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smgs_mobile/models/experience.dart';
import 'package:smgs_mobile/screens/auth/auth_screen.dart';
import 'package:smgs_mobile/screens/staff/staff_gate_workspace.dart';
import 'package:smgs_mobile/services/app_services.dart';
import 'package:smgs_mobile/services/backend_auth_service.dart';
import 'package:smgs_mobile/services/staff_admission_service.dart';
import 'package:smgs_mobile/services/token_manager.dart';
import 'support/fake_services.dart';
import 'widget_test.dart' show host;

const _sampleCode =
    '457DCEB02ADFB8D1D7CDA1CF01F8D22D06AF91757386E5761F87823D7EC24938';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TokenManager.init();
    AppServices.auth = MockAuthService();
    AppServices.catalog = MockCatalogService();
  });

  group('StaffAdmissionService.normalizeTicketCode', () {
    test('normalizes lowercase and whitespace 64-hex ticket code', () {
      final raw = '  ${_sampleCode.toLowerCase().substring(0, 32)} ${_sampleCode.toLowerCase().substring(32)}  ';
      expect(StaffAdmissionService.normalizeTicketCode(raw), _sampleCode);
    });

    test('rejects non-ticket QR codes such as artifact URLs', () {
      expect(
        StaffAdmissionService.normalizeTicketCode(
          'https://smgs-web.vercel.app/artifacts/12',
        ),
        isNull,
      );
      expect(StaffAdmissionService.normalizeTicketCode('SHORT123'), isNull);
    });
  });

  group('BackendAuthService Museum Staff gating', () {
    test('accepts Museum Staff login and still rejects Admin on mobile', () async {
      await http.runWithClient(() async {
        final auth = BackendAuthService();
        await auth.login('staff@gmail.com', 'secret123');
        expect(auth.user?.role, UserRole.museumStaff);
        expect(auth.user?.email, 'staff@gmail.com');

        await expectLater(
          auth.login('admin@smgs.vn', 'secret123'),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('cổng nghiệp vụ web'),
            ),
          ),
        );
      }, () => MockClient((request) async {
        if (request.url.path.endsWith('/auth/login')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final email = body['email'] as String;
          final role = email == 'staff@gmail.com' ? 'Museum Staff' : 'Admin';
          return http.Response(
            jsonEncode({
              'data': {
                'accessToken': 'jwt-token-test',
                'accessTokenExpiration': DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 2))
                    .toIso8601String(),
                'email': email,
                'fullName': email == 'staff@gmail.com' ? 'Gate Staff' : 'Admin',
                'roles': [role],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{}', 404);
      }));
    });
  });

  group('StaffGateWorkspace', () {
    testWidgets('AuthGate routes Museum Staff to StaffGateWorkspace', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      AppServices.auth = MockAuthService(
        initialUser: const VisitorUser(
          name: 'Nhân viên Cổng',
          email: 'staff@gmail.com',
          role: UserRole.museumStaff,
        ),
      );

      await http.runWithClient(() async {
        await tester.pumpWidget(host(const AuthGate()));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();

        expect(find.byType(StaffGateWorkspace), findsOneWidget);
        expect(find.text('CỔNG KIỂM SOÁT VÉ'), findsOneWidget);
        expect(find.text('Bảo tàng Lịch sử'), findsOneWidget);
      }, () => MockClient((request) async {
        if (request.url.path.endsWith('/me/museums')) {
          return http.Response(
            jsonEncode({
              'data': [
                {'id': 3, 'name': 'Bảo tàng Lịch sử', 'address': 'TP.HCM'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{"data": []}', 200);
      }));
    });

    testWidgets(
      'inspects group ticket, checks in partial count, preserves operationId on retry and records shift history',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 740));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        AppServices.auth = MockAuthService(
          initialUser: const VisitorUser(
            name: 'Nhân viên Cổng',
            email: 'staff@gmail.com',
            role: UserRole.museumStaff,
          ),
        );

        final capturedOperations = <({int quantity, String operationId})>[];
        var failFirstCheckIn = true;

        await tester.pumpWidget(
          host(
            StaffGateWorkspace(
              enableCamera: false,
              loadMuseums: () async => const [
                StaffMuseum(id: 3, name: 'Bảo tàng Lịch sử'),
                StaffMuseum(id: 5, name: 'Bảo tàng Mỹ thuật'),
              ],
              inspectTicket: (museumId, code) async => AdmissionTicketInfo(
                orderId: '4868fd8e-b6c1-4ca9-ad47-041564c798be',
                museumId: museumId,
                visitDate: '2026-11-30',
                code: code,
                quantity: 5,
                used: 1,
                remaining: 4,
                canCheckIn: true,
              ),
              checkInTicket: ({
                required museumId,
                required code,
                required quantity,
                required operationId,
              }) async {
                capturedOperations.add((
                  quantity: quantity,
                  operationId: operationId,
                ));
                if (failFirstCheckIn) {
                  failFirstCheckIn = false;
                  throw Exception('Mạng chập chờn.');
                }
                return AdmissionCheckInReceipt(
                  operationId: operationId,
                  quantity: quantity,
                  checkedInAt: DateTime(2026, 11, 30, 9, 30, 15),
                  ticket: AdmissionTicketInfo(
                    orderId: '4868fd8e-b6c1-4ca9-ad47-041564c798be',
                    museumId: museumId,
                    visitDate: '2026-11-30',
                    code: code,
                    quantity: 5,
                    used: 1 + quantity,
                    remaining: 4 - quantity,
                    canCheckIn: (4 - quantity) > 0,
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'initial build at 320px');

        // Enter invalid code first -> shows validation error cleanly.
        await tester.enterText(find.byType(TextField).first, 'INVALID');
        final checkButton = find.text('Kiểm tra vé');
        await tester.ensureVisible(checkButton);
        await tester.pumpAndSettle();
        await tester.tap(checkButton);
        await tester.pumpAndSettle();
        expect(find.textContaining('64 ký tự hex'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'after invalid error');

        // Enter valid 64-hex code -> opens inspection sheet.
        await tester.enterText(find.byType(TextField).first, _sampleCode);
        await tester.ensureVisible(checkButton);
        await tester.pumpAndSettle();
        await tester.tap(checkButton);
        await tester.pumpAndSettle();

        expect(find.text('HỢP LỆ VÀO CỔNG'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'inspection sheet open');
        expect(find.text('1 / 5'), findsOneWidget);
        expect(find.text('4 lượt'), findsOneWidget);
        // Defaults to full remaining quantity (4).
        expect(find.text('Xác nhận 4 người vào cổng'), findsOneWidget);

        // Change to 2 guests via stepper (-).
        final minusButton = find.byTooltip('Giảm 1 người');
        await tester.ensureVisible(minusButton);
        await tester.pumpAndSettle();
        await tester.tap(minusButton);
        await tester.pumpAndSettle();
        await tester.tap(minusButton);
        await tester.pumpAndSettle();
        expect(find.text('Xác nhận 2 người vào cổng'), findsOneWidget);

        // First confirm fails -> error shown inside sheet.
        final confirmButton = find.text('Xác nhận 2 người vào cổng');
        await tester.ensureVisible(confirmButton);
        await tester.pumpAndSettle();
        await tester.tap(confirmButton);
        await tester.pumpAndSettle();
        expect(find.text('Mạng chập chờn.'), findsOneWidget);

        // Retry with same quantity -> must reuse exact same operationId!
        await tester.ensureVisible(confirmButton);
        await tester.pumpAndSettle();
        await tester.tap(confirmButton);
        await tester.pumpAndSettle();
        expect(capturedOperations.length, 2);
        expect(capturedOperations[0].quantity, 2);
        expect(capturedOperations[1].quantity, 2);
        expect(
          capturedOperations[1].operationId,
          capturedOperations[0].operationId,
        );

        expect(
          find.text('ĐÃ XÁC NHẬN 2 NGƯỜI VÀO CỔNG'),
          findsOneWidget,
        );
        expect(find.text('3 / 5'), findsOneWidget);
        expect(find.text('2 lượt'), findsOneWidget);

        // Close sheet via primary button.
        final nextScanButton = find.text('Quét vé tiếp theo');
        await tester.ensureVisible(nextScanButton);
        await tester.pumpAndSettle();
        await tester.tap(nextScanButton);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'after closing sheet');

        // Switch to History & Account tab -> log entry is shown.
        await tester.tap(find.text('Lịch sử & Tài khoản'));
        await tester.pumpAndSettle();
        expect(find.text('staff@gmail.com'), findsOneWidget);
        await tester.drag(find.byType(ListView).last, const Offset(0, -320));
        await tester.pumpAndSettle();
        expect(find.text('Lịch sử check-in trên máy (1)'), findsOneWidget);
        expect(find.text('+2 người vào'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows rejected banner when inspect fails (wrong museum/unpaid)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      AppServices.auth = MockAuthService(
        initialUser: const VisitorUser(
          name: 'Nhân viên Cổng',
          email: 'staff@gmail.com',
          role: UserRole.museumStaff,
        ),
      );

      await tester.pumpWidget(
        host(
          StaffGateWorkspace(
            enableCamera: false,
            loadMuseums: () async => const [
              StaffMuseum(id: 3, name: 'Bảo tàng Lịch sử'),
            ],
            inspectTicket: (museumId, code) async =>
                throw Exception('Vé thuộc bảo tàng khác.'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, _sampleCode);
      final checkButton = find.text('Kiểm tra vé');
      await tester.ensureVisible(checkButton);
      await tester.pumpAndSettle();
      await tester.tap(checkButton);
      await tester.pumpAndSettle();

      expect(find.text('VÉ KHÔNG HỢP LỆ'), findsOneWidget);
      expect(find.text('Vé thuộc bảo tàng khác.'), findsOneWidget);
      expect(find.text('Quét vé khác'), findsOneWidget);
      await tester.tap(find.text('Quét vé khác'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('scans ticket QR code decoded from gallery image picker', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      AppServices.auth = MockAuthService(
        initialUser: const VisitorUser(
          name: 'Nhân viên Cổng',
          email: 'staff@gmail.com',
          role: UserRole.museumStaff,
        ),
      );

      var attempt = 0;
      await tester.pumpWidget(
        host(
          StaffGateWorkspace(
            enableCamera: false,
            loadMuseums: () async => const [
              StaffMuseum(id: 3, name: 'Bảo tàng Lịch sử'),
            ],
            pickQrFromImage: () async {
              attempt++;
              return attempt == 1 ? '' : _sampleCode;
            },
            inspectTicket: (museumId, code) async => AdmissionTicketInfo(
              orderId: '4868fd8e-b6c1-4ca9-ad47-041564c798be',
              museumId: museumId,
              visitDate: '2026-11-30',
              code: code,
              quantity: 2,
              used: 0,
              remaining: 2,
              canCheckIn: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final galleryButton = find.text('Chọn ảnh QR từ thư viện');
      await tester.ensureVisible(galleryButton);
      await tester.pumpAndSettle();

      // First image has no QR -> shows clear inline error.
      await tester.tap(galleryButton);
      await tester.pumpAndSettle();
      expect(
        find.text('Không tìm thấy mã QR trong ảnh đã chọn.'),
        findsOneWidget,
      );

      // Second image contains valid ticket QR -> opens inspect sheet.
      await tester.tap(galleryButton);
      await tester.pumpAndSettle();
      expect(find.text('HỢP LỆ VÀO CỔNG'), findsOneWidget);
      expect(find.text('0 / 2'), findsOneWidget);
      expect(find.text('2 lượt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
