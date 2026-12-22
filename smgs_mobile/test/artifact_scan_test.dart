import 'package:shared_preferences/shared_preferences.dart';
import 'package:smgs_mobile/models/auth_session.dart';
import 'package:smgs_mobile/services/token_manager.dart';
import 'package:flutter/material.dart';
import 'package:smgs_mobile/models/artifact.dart';
import 'package:smgs_mobile/screens/artifact/artifact_detail_screen.dart';
import 'package:smgs_mobile/screens/artifact/artifact_qr_scanner.dart';
import 'package:smgs_mobile/screens/scan/scan_screen.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smgs_mobile/core/network/api_config.dart';
import 'package:smgs_mobile/services/artifact_scan_service.dart';

void main() {
  test('maintenance QR is distinct from a missing artifact', () async {
    await http.runWithClient(
      () => expectLater(
        ArtifactScanService.scan('maintenance'),
        throwsA(isA<ArtifactMaintenanceException>().having(
          (error) => error.toString(), 'message', contains('đang bảo trì'),
        )),
      ),
      () => MockClient((_) async => http.Response('{}', 409)),
    );
  });
  testWidgets('scan tab opens the QR camera directly', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: ScanScreen()));
    await tester.pumpAndSettle();

    expect(find.byType(MobileScanner), findsOneWidget);
    expect(find.byType(DropdownButtonFormField<int>), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Xem thông tin hiện vật'), findsNothing);
  });

  testWidgets('manual QR displays backend details without mock catalog', (
    tester,
  ) async {
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: ArtifactQrScanner()));
        await tester.enterText(find.byType(TextField), 'qr-live');
        await tester.tap(find.text('Xem thông tin hiện vật'));
        await tester.pumpAndSettle();
        expect(find.text('Hiện vật từ API'), findsWidgets);
        expect(find.textContaining('Bảo tàng từ API'), findsOneWidget);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
        await tester.pumpAndSettle();
        expect(find.text('Mô tả xuất bản'), findsOneWidget);
        expect(find.text('Hỏi'), findsOneWidget);
        expect(find.text('Trống đồng Ngọc Lũ'), findsNothing);
      },
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'data': {
              'name': 'Hiện vật từ API',
              'museumName': 'Bảo tàng từ API',
              'contents': [
                {
                  'title': 'Câu chuyện',
                  'languageCode': 'vi',
                  'description': 'Mô tả xuất bản',
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
  });
  test('premium QR lookups send the visitor token only to the configured BE', () async {
    SharedPreferences.setMockInitialValues({});
    await TokenManager.saveSession(AuthSession.fromJson({
      'accessToken': 'visitor-test-token', 'email': 'visitor@example.invalid', 'fullName': 'Khách kiểm thử', 'roles': ['Visitor'],
      'accessTokenExpiration': DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String(),
    }));
    try {
      await http.runWithClient(() => ArtifactScanService.scan('https://untrusted.test/api/artifacts/scan/premium-qr'), () => MockClient((request) async {
        expect(request.url.toString(), '${ApiConfig.baseUrl}/artifacts/scan/premium-qr');
        expect(request.headers['Authorization'], 'Bearer visitor-test-token');
        return http.Response(jsonEncode({'data': {'id': 11, 'name': 'Purchased content', 'contents': []}}), 200);
      }));
    } finally { await TokenManager.clearSession(); }
  });
  test('accept raw codes and backend QR URLs; reject unrelated URLs', () {
    expect(ArtifactScanService.extractCode(' abc '), 'abc');
    expect(
      ArtifactScanService.extractCode(
        'https://museum.test/api/artifacts/scan/a%20b',
      ),
      'a b',
    );
    for (final input in [
      '',
      'https://other.test/page',
      'javascript:alert(1)',
      '/bad/path',
    ]) {
      expect(
        () => ArtifactScanService.extractCode(input),
        throwsFormatException,
      );
    }
  });
  test('scan uses configured API and returns published content', () async {
    await http.runWithClient(
      () async {
        final result = await ArtifactScanService.scan(
          'https://untrusted.test/api/artifacts/scan/qr-1',
        );
        expect(result['name'], 'Trống đồng');
        expect(result['contents'][0]['description'], 'Nội dung thật');
      },
      () => MockClient((request) async {
        expect(
          request.url.toString(),
          '${ApiConfig.baseUrl}/artifacts/scan/qr-1',
        );
        return http.Response(
          jsonEncode({
            'data': {
              'name': 'Trống đồng',
              'contents': [
                {'description': 'Nội dung thật'},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });
  test('not found propagates backend message', () async {
    await http.runWithClient(
      () async {
        await expectLater(
          ArtifactScanService.scan('missing'),
          throwsA(predicate((e) => e.toString().contains('Không tìm thấy'))),
        );
      },
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({'message': 'Không tìm thấy'}),
          404,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
  });

  testWidgets(
    'unpaid premium artifact highlights locked audio and 3D upgrade above story while keeping free preview visible',
    (tester) async {
      final artifact = Artifact.fromBackendJson({
        'id': 6,
        'museumId': 3,
        'code': 'HV006',
        'name': 'Tượng sư tử',
        'museumName': 'Bảo tàng Thành phố Hồ Chí Minh',
        'accessLevel': 'premium',
        'model3D': null,
        'media': [
          {
            'id': 11,
            'artifactId': 6,
            'mediaType': 'image',
            'fileUrl': '/api/artifacts/6/media/11/file',
            'sortOrder': 0,
          },
        ],
        'contents': [
          {
            'languageCode': 'vi',
            'title': 'Tượng sư tử',
            'description': 'Tượng sư tử được làm bằng gỗ thế kỷ 20.',
            'audioUrl': null,
          },
        ],
      });

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: ArtifactDetailScreen(
                artifact: artifact,
                museumName: 'Bảo tàng Thành phố Hồ Chí Minh',
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Tượng sư tử'), findsWidgets);
          expect(find.text('PREMIUM'), findsOneWidget);
          expect(find.text('Trải nghiệm nâng cao'), findsOneWidget);
          expect(find.text('Thuyết minh AI'), findsOneWidget);
          expect(find.text('Mô hình 3D'), findsOneWidget);
          expect(find.text('Mở khóa Audio & 3D'), findsOneWidget);
          expect(find.text('Nghe thuyết minh'), findsNothing);
          expect(find.text('Xem 3D'), findsNothing);
          expect(
            find.text('Chưa tải được nội dung thuyết minh. Vui lòng thử lại.'),
            findsNothing,
          );
          expect(find.text('Làm Quiz ngay'), findsNothing);

          await tester.tap(find.text('Mô hình 3D'));
          await tester.pumpAndSettle();

          expect(find.text('Mở khóa Mô hình 3D 360°'), findsOneWidget);
          expect(find.text('BẢN MIỄN PHÍ (ĐANG XEM)'), findsOneWidget);
          expect(find.text('GÓI DỊCH VỤ SỐ (NÂNG CẤP)'), findsOneWidget);

          await tester.tap(find.text('Để sau, tiếp tục xem miễn phí'));
          await tester.pumpAndSettle();

          await tester.drag(find.byType(CustomScrollView), const Offset(0, -350));
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Tượng sư tử được làm bằng gỗ thế kỷ 20.'),
            findsOneWidget,
          );
        },
        () => MockClient((request) async {
          if (request.url.path == '/api/artifacts/6/contents/published') {
            return http.Response(
              jsonEncode({
                'data': {
                  'id': 6,
                  'artifactId': 6,
                  'languageCode': 'vi',
                  'title': 'Tượng sư tử',
                  'description': 'Tượng sư tử được làm bằng gỗ thế kỷ 20.',
                  'audioUrl': null,
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.url.path == '/api/artifacts/6') {
            return http.Response(
              jsonEncode({
                'data': {
                  'id': 6,
                  'museumId': 3,
                  'name': 'Tượng sư tử',
                  'accessLevel': 'premium',
                  'model3D': null,
                  'media': [
                    {
                      'id': 11,
                      'artifactId': 6,
                      'mediaType': 'image',
                      'fileUrl': '/api/artifacts/6/media/11/file',
                    },
                  ],
                },
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode({'data': []}), 200);
        }),
      );
    },
  );

  testWidgets(
    'keeps scanned description visible when published-content refresh returns 403',
    (tester) async {
      final artifact = Artifact.fromBackendJson({
        'id': 6,
        'museumId': 3,
        'code': 'HV006',
        'name': 'Tượng sư tử',
        'accessLevel': 'premium',
        'media': [],
        'contents': [
          {
            'languageCode': 'vi',
            'title': 'Tượng sư tử',
            'description': 'Mô tả gỗ thế kỷ 20 từ QR scan.',
          },
        ],
      });

      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            MaterialApp(
              home: ArtifactDetailScreen(
                artifact: artifact,
                museumName: 'Bảo tàng Thành phố Hồ Chí Minh',
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.textContaining('Mô tả gỗ thế kỷ 20 từ QR scan.'),
            findsOneWidget,
          );
          expect(
            find.text('Chưa tải được nội dung thuyết minh. Vui lòng thử lại.'),
            findsNothing,
          );
          expect(find.text('Trải nghiệm nâng cao'), findsOneWidget);
          expect(find.text('Mở khóa Audio & 3D'), findsOneWidget);
        },
        () => MockClient((request) async {
          if (request.url.path == '/api/artifacts/6/contents/published') {
            return http.Response(
              jsonEncode({
                'message': 'Cần pass còn hiệu lực cho nội dung premium này.',
              }),
              403,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response(jsonEncode({'data': {}}), 200);
        }),
      );
    },
  );
}
