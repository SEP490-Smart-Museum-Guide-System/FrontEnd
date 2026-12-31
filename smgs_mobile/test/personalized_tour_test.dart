import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smgs_mobile/models/artifact.dart';
import 'package:smgs_mobile/models/auth_session.dart';
import 'package:smgs_mobile/models/museum.dart';
import 'package:smgs_mobile/models/notification_item.dart';
import 'package:smgs_mobile/screens/notification/notification_center_screen.dart';
import 'package:smgs_mobile/screens/profile/history_screen.dart';
import 'package:smgs_mobile/services/token_manager.dart';
import 'package:smgs_mobile/services/app_services.dart';
import 'package:smgs_mobile/services/visitor_experience_api.dart';
import 'package:smgs_mobile/screens/museum/visit_progress_screen.dart';
import 'package:smgs_mobile/screens/tours/personalized_tour_screen.dart';
import 'package:smgs_mobile/screens/tours/published_tours_screen.dart';
import 'package:smgs_mobile/widgets/curated_tour_recommendation_card.dart';
import 'package:smgs_mobile/widgets/tour_pass_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/fake_services.dart';
import 'widget_test.dart' show host, screenSize, tapText;

class TestTourCatalog extends MockCatalogService {
  @override
  List<Museum> get museums => [super.museums.first.copyWith(id: '7')];

  @override
  List<Artifact> get artifacts => [
    ...super.artifacts,
    const Artifact(
      id: '1',
      exhibition: 'Di sản Việt cổ',
      museumId: '7',
      name: 'Vòng đeo tay',
      category: 'Khảo cổ',
      imageUrl: '',
      modelUrl: '',
      period: 'Văn hóa cổ',
      location: 'Thiên nhiên – Khảo cổ',
      summary: 'Hiện vật kiểm thử.',
      story: 'Câu chuyện hiện vật kiểm thử.',
      aiGuide: 'Gợi ý hiện vật kiểm thử.',
      quizPrompt: 'Câu hỏi kiểm thử?',
    ),
  ];
}

http.Response response(dynamic value, {int status = 200}) => http.Response(
  jsonEncode(
    status == 200 ? {'data': value} : {'message': 'Dịch vụ tạm ngừng'},
  ),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppServices.catalog = TestTourCatalog();
    VisitorSession.clear();
  });

  testWidgets(
    'Personalization is opt-in; preview does not save or start a visit',
    (tester) async {
      final writes = <String>[];
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(host(const PersonalizedTourBuilder()));
          await tester.pumpAndSettle();
          expect(find.byType(PersonalizedTourDetailScreen), findsNothing);
          expect(writes, isEmpty);
          await tapText(tester, 'Tạo lộ trình AI');
          expect(writes, isEmpty);
          expect(
            find.text('Vui lòng chọn ít nhất một chủ đề bạn quan tâm.'),
            findsOneWidget,
          );
          await tapText(tester, 'Gốm sứ');
          await tapText(tester, 'Tạo lộ trình AI');
          expect(find.byType(PersonalizedTourDetailScreen), findsOneWidget);
          expect(writes, ['/api/personalized-tours/recommendations']);
          await tapText(tester, 'Lưu để đi sau');
          expect(writes, [
            '/api/personalized-tours/recommendations',
            '/api/personalized-tours',
          ]);
          expect(find.text('Đã lưu vào hành trình của bạn'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (request.method == 'POST') writes.add(path);
          if (path.endsWith('/interests') ||
              path.endsWith('/me') ||
              path.endsWith('/products') ||
              path.endsWith('/saved-routes')) {
            return response([]);
          }
          if (path.endsWith('/recommendations')) {
            final body = jsonDecode(request.body);
            expect(body['museumId'], 7);
            expect(body['interests'], ['Gốm sứ']);
          } else if (path == '/api/personalized-tours') {
            expect(jsonDecode(request.body), {
              'recommendationId': 'preview-id',
            });
          } else {
            throw StateError('Unexpected request $path');
          }
          return response({
            'id': 'preview-id',
            'museumId': 7,
            'museumName': 'Bảo tàng kiểm thử',
            'interests': ['Gốm sứ'],
            'availableMinutes': 60,
            'estimatedMinutes': 6,
            'isSaved': path == '/api/personalized-tours',
            'notice': 'Thời gian ước tính.',
            'stops': [
              {
                'artifactId': 42,
                'orderNo': 1,
                'name': 'Bình gốm',
                'galleryName': 'Phòng Gốm',
                'visitMinutes': 4,
                'walkMinutes': 2,
                'reason': 'Phù hợp sở thích: Gốm sứ.',
              },
            ],
          });
        }),
      );
    },
  );

  testWidgets(
    'Failure of saved-list API is handled before scrolling into view',
    (tester) async {
      await http.runWithClient(() async {
        await screenSize(tester, const Size(320, 680));
        await tester.pumpWidget(
          host(const PersonalizedTourBuilder(), scale: 1.2),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Hành trình đã lưu'), findsOneWidget);
        expect(find.text('Chưa có lộ trình nào được lưu'), findsOneWidget);
      }, () => MockClient((request) async => response(null, status: 503)));
    },
  );

  testWidgets(
    'PersonalizedTourDetailScreen handles long gallery names without overflow and renders AI elements',
    (tester) async {
      await screenSize(tester, const Size(320, 680));
      await tester.pumpWidget(
        host(
          const PersonalizedTourDetailScreen(
            isNewlyGenerated: true,
            plan: {
              'id': 'ai-1',
              'museumId': 7,
              'museumName': 'Bảo tàng Chứng tích Chiến tranh và Di sản Lịch sử',
              'interests': ['Gốm sứ', 'Quân sự'],
              'availableMinutes': 60,
              'estimatedMinutes': 14,
              'isSaved': false,
              'stops': [
                {
                  'artifactId': 1,
                  'orderNo': 1,
                  'name': 'Mõ tre',
                  'galleryName': 'Đấu tranh cách mạng giai đoạn 1954 - 1975',
                  'visitMinutes': 5,
                  'walkMinutes': 0,
                  'reason': 'Phù hợp sở thích: Dụng cụ thông tin liên lạc.',
                },
                {
                  'artifactId': 2,
                  'orderNo': 2,
                  'name': 'Tượng sư tử',
                  'galleryName': 'Kinh tế Sài Gòn – Thành phố Hồ Chí Minh (Giai đoạn Đổi mới và Hội nhập Quốc tế)',
                  'visitMinutes': 7,
                  'walkMinutes': 2,
                  'reason': 'Phù hợp sở thích: Tượng và điêu khắc.',
                },
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('LỘ TRÌNH AI CÁ NHÂN HÓA'), findsOneWidget);
      expect(find.text('Sơ đồ bảo tàng số'), findsOneWidget);
      expect(find.textContaining('AI đã thiết kế xong lộ trình 2 trạm'), findsOneWidget);
    },
  );

  test(
    'Personal itinerary starts with its saved ID and no public tour ID',
    () async {
      await http.runWithClient(
        () async {
          await VisitorExperienceApi.startVisit(
            7,
            personalizedTourId: 'saved-id',
          );
          expect(VisitorSession.activeVisit?['id'], 23);
        },
        () => MockClient((request) async {
          expect(jsonDecode(request.body), {
            'museumId': 7,
            'tourId': null,
            'personalizedTourId': 'saved-id',
          });
          return response({'id': 23, 'personalizedTourId': 'saved-id'});
        }),
      );
    },
  );

  testWidgets(
    'Active trip hub shows pinned version title and handles all-maintenance stops without #0 bug',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(host(const PersonalizedTourBuilder()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Hành trình Di sản v1'), findsOneWidget);
          expect(find.text('v1'), findsNothing);
          expect(find.textContaining('TRẠM TIẾP THEO · #0'), findsNothing);
          expect(
            find.textContaining('Hiện không còn trạm dừng khả dụng'),
            findsOneWidget,
          );
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/visits/me')) {
            return response([
              {
                'id': 88,
                'museumId': 7,
                'tourId': 12,
                'tourVersionId': 1201,
                'status': 'InProgress',
                'startedAt': '2026-12-20T05:00:00Z',
              },
            ]);
          }
          if (path.endsWith('/visits/88/progress')) {
            return response({
              'visitId': 88,
              'tourId': 12,
              'tourVersionId': 1201,
              'tourVersionNo': 1,
              'tourTitle': 'Hành trình Di sản v1',
              'status': 'InProgress',
              'nextArtifactId': null,
              'unavailableStopCount': 2,
              'stops': [
                {
                  'artifactId': 1,
                  'orderNo': 1,
                  'artifactName': 'Trống đồng',
                  'isAvailable': false,
                  'stopStatus': 'unavailable',
                },
                {
                  'artifactId': 2,
                  'orderNo': 2,
                  'artifactName': 'Bình gốm',
                  'isAvailable': false,
                  'stopStatus': 'unavailable',
                },
              ],
            });
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'PersonalizedTourDetailScreen displays backend notice and AI transparency disclaimer',
    (tester) async {
      await screenSize(tester, const Size(390, 844));
      await tester.pumpWidget(
        host(
          const PersonalizedTourDetailScreen(
            isNewlyGenerated: true,
            plan: {
              'id': 'ai-notice-1',
              'museumId': 7,
              'museumName': 'Bảo tàng Kiểm thử',
              'interests': ['Gốm sứ'],
              'availableMinutes': 30,
              'estimatedMinutes': 10,
              'isSaved': false,
              'usedFallback': false,
              'notice': 'Thời gian gồm tham quan và di chuyển ước tính.',
              'stops': [
                {
                  'artifactId': 1,
                  'orderNo': 1,
                  'name': 'Bình gốm',
                  'galleryName': 'Phòng 1',
                  'visitMinutes': 8,
                  'walkMinutes': 2,
                  'reason': 'Khớp chủ đề Gốm sứ.',
                },
              ],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text('Thời gian gồm tham quan và di chuyển ước tính.'),
        findsNothing,
      );
      expect(
        find.textContaining('Lộ trình AI được tổng hợp từ tư liệu đã xuất bản'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'PublishedTourDetailScreen handles withdrawn SavedRoute gracefully on 404',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            host(
              const PublishedTourDetailScreen(
                tourId: 99,
                savedRoute: {
                  'id': 501,
                  'museumId': 7,
                  'tourId': 99,
                  'tourVersionId': 9901,
                  'versionNo': 1,
                  'title': 'Tuyến Cổ vật đã thu hồi',
                  'description': 'Mô tả cũ v1',
                  'estimatedMinutes': 30,
                  'artifactIds': [1],
                  'versionStatus': 'withdrawn',
                  'tourOperationalStatus': 'active',
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Phiên bản đã lưu đã bị thu hồi'), findsOneWidget);
          expect(find.text('Tuyến Cổ vật đã thu hồi'), findsOneWidget);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/tours/99')) {
            return response(null, status: 404);
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'Loads real museum topics from paginated API and displays official museum route subtitle',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(host(const PersonalizedTourBuilder()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('1 tuyến tham quan chính thức của bảo tàng'), findsOneWidget);
          expect(find.textContaining('do giám tuyển biên soạn'), findsNothing);
          expect(find.text('Công cụ lao động'), findsOneWidget);
          expect(find.text('Đồ gốm'), findsOneWidget);
          expect(find.text('Khoa học'), findsNothing);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/museums/7/topics')) {
            return response({
              'items': [
                {'id': 2, 'museumId': 7, 'name': 'Công cụ lao động', 'isActive': true},
                {'id': 3, 'museumId': 7, 'name': 'Đồ gốm', 'isActive': true},
              ],
              'page': 1,
              'pageSize': 50,
              'totalCount': 2,
              'totalPages': 1,
            });
          }
          if (path.endsWith('/tours')) {
            return response([
              {
                'id': 27,
                'museumId': 7,
                'title': 'Điểm nhấn Nghệ thuật & Tín ngưỡng',
                'description': 'Hành trình ngắn gọn 15 phút.',
                'estimatedMinutes': 15,
                'items': [
                  {'artifactId': 6, 'orderNo': 1},
                ],
              },
            ]);
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'CuratedTourRecommendationCard renders clean editorial insights without awkward fallback wording',
    (tester) async {
      var refreshTapped = false;
      await screenSize(tester, const Size(320, 740));
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: CuratedTourRecommendationCard(
              recommendationResult: {
                'recommendations': [
                  {
                    'tourId': 27,
                    'tourVersionId': 2701,
                    'title': 'Điểm nhấn Nghệ thuật & Tín ngưỡng',
                    'description':
                        'Hành trình ngắn gọn khám phá các hiện vật tiêu biểu.',
                    'estimatedMinutes': 15,
                    'totalScore': 0.75,
                    'artifactIds': [1, 2, 3],
                    'matchedTopicIds': [],
                    'explanation':
                        'Phù hợp cho khách chưa chọn chủ đề cụ thể. Thời lượng ước tính 15/60 phút (3 điểm dừng).',
                  },
                  {
                    'tourId': 28,
                    'tourVersionId': 2801,
                    'title': 'Hành trình Gốm cổ',
                    'estimatedMinutes': 30,
                    'totalScore': 0.68,
                    'artifactIds': [4, 5],
                    'matchedTopicIds': [],
                  },
                ],
              },
              availableMinutes: 60,
              selectedTopicIds: const {},
              selectedTopicLabels: const {'Gốm sứ', 'Nghệ thuật'},
              topicsCatalog: const [],
              resolveCoverUrl: (_) => '',
              isSelectionDirty: true,
              onRefresh: () => refreshTapped = true,
              onStartRoute: (_, _) async {},
              onOpenDetails: (_) async {},
              onSaveRoute: (_, _) async {},
              onReset: () {},
              onGenerateAi: () {},
            ),
          ),
          scale: 1.3,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Đề xuất hàng đầu'), findsOneWidget);
      expect(find.text('Khớp 75%'), findsOneWidget);
      expect(find.text('Điểm nhấn Nghệ thuật & Tín ngưỡng'), findsOneWidget);
      expect(find.text('15 phút'), findsOneWidget);
      expect(find.text('3 điểm dừng'), findsOneWidget);
      expect(find.text('Vừa quỹ 60p'), findsOneWidget);
      expect(find.text('Quay lại chọn chủ đề khác'), findsOneWidget);
      expect(find.textContaining('chưa chọn chủ đề cụ thể'), findsNothing);
      expect(find.text('Lựa chọn phù hợp khác (1)'), findsOneWidget);
      expect(find.text('Cập nhật'), findsOneWidget);

      await tester.tap(find.text('Cập nhật'));
      await tester.pump();
      expect(refreshTapped, isTrue);
    },
  );

  testWidgets(
    'CuratedTourRecommendationCard renders matched topic tags and fallback state cleanly in landscape',
    (tester) async {
      await screenSize(tester, const Size(844, 390));
      await tester.pumpWidget(
        host(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                CuratedTourRecommendationCard(
                  recommendationResult: {
                    'recommendations': [
                      {
                        'tourId': 10,
                        'tourVersionId': 101,
                        'title': 'Tinh hoa Gốm sứ',
                        'estimatedMinutes': 45,
                        'totalScore': 0.92,
                        'artifactIds': [1, 2, 3, 4],
                        'matchedTopicIds': [2, 3],
                      },
                    ],
                  },
                  availableMinutes: 60,
                  selectedTopicIds: const {2, 3},
                  selectedTopicLabels: const {'Đồ gốm', 'Nghệ thuật'},
                  topicsCatalog: const [
                    {'id': 2, 'name': 'Đồ gốm'},
                    {'id': 3, 'name': 'Nghệ thuật'},
                  ],
                  resolveCoverUrl: (_) => '',
                  isSaved: (id) => id == 101,
                  onStartRoute: (_, _) async {},
                  onOpenDetails: (_) async {},
                  onSaveRoute: (_, _) async {},
                ),
                const SizedBox(height: 16),
                CuratedTourRecommendationCard(
                  recommendationResult: {
                    'recommendations': [],
                    'fallbackCode': 'TIME_TOO_SHORT',
                    'fallbackExplanation':
                        'Không có tour nào vừa với 15 phút. Tour ngắn nhất là "Hành trình Di sản" (30 phút, cần thêm 15 phút).',
                    'fallbackSuggestion': {
                      'tourId': 30,
                      'tourVersionId': 301,
                      'title': 'Hành trình Di sản',
                      'estimatedMinutes': 30,
                      'artifactIds': [7, 8],
                    },
                  },
                  availableMinutes: 15,
                  selectedTopicIds: const {2},
                  topicsCatalog: const [
                    {'id': 2, 'name': 'Đồ gốm'},
                  ],
                  resolveCoverUrl: (_) => '',
                  onStartRoute: (_, _) async {},
                  onOpenDetails: (_) async {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Đồ gốm'), findsOneWidget);
      expect(find.text('Nghệ thuật'), findsOneWidget);
      expect(find.text('Đã lưu'), findsOneWidget);
      expect(find.text('Quỹ thời gian hiện hơi ngắn'), findsOneWidget);
      expect(find.text('Hành trình Di sản'), findsOneWidget);
    },
  );

  testWidgets(
    'VisitProgressScreen shows withdrawal popup and switches to latest tour on ended_by_museum',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(320, 680));
          await tester.pumpWidget(
            host(const VisitProgressScreen(visitId: 77), scale: 1.2),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Hành trình đã được cập nhật'), findsOneWidget);
          expect(find.text('Cheems 4 - Bản mới nhất'), findsOneWidget);
          expect(find.text('Chuyển sang bản mới nhất'), findsWidgets);

          await tester.tap(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.text('Chuyển sang bản mới nhất'),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(PublishedTourDetailScreen), findsOneWidget);
          expect(find.text('Cheems 4 - Bản mới nhất'), findsOneWidget);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/visits/77')) {
            return response({
              'id': 77,
              'museumId': 7,
              'tourId': 99,
              'tourVersionId': 9903,
              'status': 'Cancelled',
              'endReason': 'ended_by_museum',
              'startedAt': '2026-12-23T05:00:00Z',
            });
          }
          if (path.endsWith('/visits/77/progress')) {
            return response({
              'visitId': 77,
              'tourId': 99,
              'tourVersionId': 9903,
              'tourTitle': 'Cheems 3',
              'status': 'Cancelled',
              'endReason': 'ended_by_museum',
              'stops': [
                {
                  'artifactId': 1,
                  'orderNo': 1,
                  'artifactName': 'Vòng đeo tay',
                  'stopStatus': 'pending',
                },
              ],
            });
          }
          if (path.endsWith('/tours/99')) {
            return response({
              'id': 99,
              'museumId': 7,
              'title': 'Cheems 4 - Bản mới nhất',
              'description': 'Hành trình đã chỉnh sửa',
              'estimatedMinutes': 45,
              'operationalStatus': 'active',
              'items': [
                {'artifactId': 1, 'orderNo': 1, 'isAvailable': true},
              ],
            });
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'PublishedTourDetailScreen shows update popup and enabled switch CTA for withdrawn saved route when latest version exists',
    (tester) async {
      await http.runWithClient(
        () async {
          // Seed a stale cached activeVisit from before museum withdrawal
          VisitorSession.activeVisit = {
            'id': 77,
            'museumId': 7,
            'tourId': 99,
            'tourVersionId': 9903,
            'status': 'InProgress',
          };
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            host(
              const PublishedTourDetailScreen(
                tourId: 99,
                savedRoute: {
                  'id': 502,
                  'museumId': 7,
                  'tourId': 99,
                  'tourVersionId': 9903,
                  'versionNo': 3,
                  'title': 'Cheems 3',
                  'description': 'Bản cũ đã thu hồi',
                  'estimatedMinutes': 60,
                  'artifactIds': [1],
                  'versionStatus': 'withdrawn',
                  'tourOperationalStatus': 'active',
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(VisitorSession.activeVisit, isNull);
          expect(find.text('Tiếp tục hành trình đang đi'), findsNothing);
          expect(find.text('Hành trình đã có bản cập nhật mới'), findsOneWidget);
          expect(find.text('Cheems 4 - Bản mới nhất'), findsOneWidget);

          // Dismiss popup and confirm screen + sticky bottom CTA still let user switch
          await tester.tap(find.text('Đóng'));
          await tester.pumpAndSettle();
          expect(find.text('Phiên bản đã lưu đã bị thu hồi'), findsOneWidget);
          expect(find.text('Chuyển sang bản mới nhất'), findsOneWidget);

          await tester.tap(find.text('Chuyển sang bản mới nhất'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Cheems 4 - Bản mới nhất'), findsOneWidget);
          expect(find.text('Bắt đầu chuyến tham quan'), findsOneWidget);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/tours/99')) {
            return response({
              'id': 99,
              'museumId': 7,
              'title': 'Cheems 4 - Bản mới nhất',
              'description': 'Hành trình đã chỉnh sửa',
              'estimatedMinutes': 45,
              'operationalStatus': 'active',
              'items': [
                {'artifactId': 1, 'orderNo': 1, 'isAvailable': true},
              ],
            });
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'Saved routes card renders clean elevated single-row card without overflow on narrow screens',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(320, 680));
          await tester.pumpWidget(
            host(const PersonalizedTourBuilder(), scale: 1.3),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Hành trình đã lưu'), findsOneWidget);
          expect(find.text('Gần nhất: Cheems 3'), findsOneWidget);
          expect(find.text('LƯU GẦN NHẤT'), findsNothing);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/tours/saved-routes')) {
            return response([
              {
                'id': 501,
                'museumId': 7,
                'tourId': 99,
                'tourVersionId': 9903,
                'title': 'Cheems 3',
                'estimatedMinutes': 60,
                'artifactIds': [1, 2],
                'versionStatus': 'approved',
                'tourOperationalStatus': 'active',
              },
            ]);
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'HistoryScreen translates Abandoned visits with endReason instead of showing raw English status',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(host(const HistoryScreen()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Abandoned'), findsNothing);
          expect(find.text('Bảo tàng tạm dừng'), findsOneWidget);
          expect(find.text('Đã hủy'), findsOneWidget);
          expect(find.text('Đã hết hạn'), findsOneWidget);
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/visits/me')) {
            return response([
              {
                'id': 1,
                'museumId': 7,
                'status': 'Abandoned',
                'endReason': 'ended_by_museum',
                'startedAt': '2026-12-23T05:00:00Z',
              },
              {
                'id': 2,
                'museumId': 7,
                'status': 'Abandoned',
                'endReason': 'visitor_cancelled',
                'startedAt': '2026-12-23T04:00:00Z',
              },
              {
                'id': 3,
                'museumId': 7,
                'status': 'Abandoned',
                'endReason': 'pass_expired',
                'startedAt': '2026-12-23T03:00:00Z',
              },
            ]);
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'PublishedTourDetailScreen shows non-blocking update notice for older non-withdrawn saved route',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            host(
              const PublishedTourDetailScreen(
                tourId: 99,
                savedRoute: {
                  'id': 503,
                  'museumId': 7,
                  'tourId': 99,
                  'tourVersionId': 9901,
                  'versionNo': 1,
                  'title': 'Cheems 1',
                  'description': 'Bản cũ vẫn duyệt',
                  'estimatedMinutes': 30,
                  'artifactIds': [1],
                  'versionStatus': 'approved',
                  'tourOperationalStatus': 'active',
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Tuyến đã có bản cập nhật mới'), findsOneWidget);
          expect(find.text('Xem bản mới nhất'), findsOneWidget);
          expect(find.text('Bắt đầu chuyến tham quan'), findsOneWidget);
        },
        () => MockClient((request) async {
          if (request.url.path.endsWith('/tours/99')) {
            return response({
              'id': 99,
              'museumId': 7,
              'title': 'Cheems 3',
              'description': 'Bản mới nhất',
              'estimatedMinutes': 45,
              'operationalStatus': 'active',
              'versions': [
                {'id': 9903, 'versionNo': 3, 'status': 'approved'},
              ],
              'items': [
                {'artifactId': 1, 'orderNo': 1, 'isAvailable': true},
              ],
            });
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'NotificationCenterScreen deep-links TOUR_WITHDRAWN notification to VisitProgressScreen',
    (tester) async {
      addTearDown(TokenManager.clearSession);
      await http.runWithClient(
        () async {
          await TokenManager.saveSession(
            AuthSession(
              accessToken: 'test-jwt',
              expiresAt: DateTime.now().toUtc().add(const Duration(hours: 2)),
              email: 'visitor@test.vn',
              fullName: 'Khách kiểm thử',
              role: 'Visitor',
            ),
          );
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(host(const NotificationCenterScreen()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Cập nhật hành trình: Cheems 3'), findsOneWidget);

          await tester.tap(find.text('Cập nhật hành trình: Cheems 3'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byType(VisitProgressScreen), findsOneWidget);
          expect(find.text('Hành trình đã được cập nhật'), findsOneWidget);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/notifications')) {
            return response({
              'items': [
                NotificationItem(
                  id: 901,
                  museumId: 7,
                  type: 'TOUR_WITHDRAWN',
                  title: 'Cập nhật hành trình: Cheems 3',
                  body: 'Hành trình đã được bảo tàng tạm dừng.',
                  referenceType: 'TourVersion',
                  referenceId: '9903',
                  actionUrl: '/visits/77',
                  isRead: false,
                  createdAt: DateTime(2026, 12, 23, 15, 0),
                ).toJson(),
              ],
              'page': 1,
              'pageSize': 20,
              'totalCount': 1,
              'totalPages': 1,
            });
          }
          if (path.endsWith('/notifications/unread-count')) {
            return response({'unreadCount': 1});
          }
          if (path.endsWith('/visits/77')) {
            return response({
              'id': 77,
              'museumId': 7,
              'tourId': 99,
              'tourVersionId': 9903,
              'status': 'Abandoned',
              'endReason': 'ended_by_museum',
              'startedAt': '2026-12-23T05:00:00Z',
            });
          }
          if (path.endsWith('/visits/77/progress')) {
            return response({
              'visitId': 77,
              'tourId': 99,
              'tourVersionId': 9903,
              'tourTitle': 'Cheems 3',
              'status': 'Abandoned',
              'endReason': 'ended_by_museum',
              'stops': [
                {
                  'artifactId': 1,
                  'orderNo': 1,
                  'artifactName': 'Vòng đeo tay',
                  'stopStatus': 'pending',
                },
              ],
            });
          }
          if (path.endsWith('/tours/99')) {
            return response({
              'id': 99,
              'museumId': 7,
              'title': 'Cheems 4',
              'description': 'Bản mới nhất',
              'estimatedMinutes': 45,
              'operationalStatus': 'active',
              'items': [
                {'artifactId': 1, 'orderNo': 1, 'isAvailable': true},
              ],
            });
          }
          return response({});
        }),
      );
    },
  );

  test(
    'TourPassGate fails closed (checkFailed=true, isUnlocked=false) on network/API errors',
    () async {
      await http.runWithClient(
        () async {
          final status = await TourPassGate.fetchStatus(7);
          expect(status.checkFailed, isTrue);
          expect(status.isUnlocked, isFalse);
        },
        () => MockClient((request) async => response(null, status: 503)),
      );
    },
  );

  testWidgets(
    'PersonalizedTourDetailScreen does not falsely claim saved when save API fails',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(
            host(
              const PersonalizedTourDetailScreen(
                isNewlyGenerated: true,
                plan: {
                  'id': 'ai-fail-save',
                  'museumId': 7,
                  'museumName': 'Bảo tàng Kiểm thử',
                  'interests': ['Gốm sứ'],
                  'availableMinutes': 30,
                  'estimatedMinutes': 10,
                  'isSaved': false,
                  'stops': [
                    {
                      'artifactId': 1,
                      'orderNo': 1,
                      'name': 'Vòng đeo tay',
                      'galleryName': 'Phòng 1',
                      'visitMinutes': 8,
                      'walkMinutes': 2,
                      'reason': 'Khớp chủ đề Gốm sứ.',
                    },
                  ],
                },
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tapText(tester, 'Lưu để đi sau');
          expect(find.text('Đã lưu vào hành trình của bạn'), findsNothing);
          expect(find.text('Dịch vụ tạm ngừng'), findsOneWidget);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/products')) return response([]);
          if (path == '/api/personalized-tours') {
            return response(null, status: 503);
          }
          return response([]);
        }),
      );
    },
  );

  testWidgets(
    'PersonalizedTourBuilder stays unlocked for selected museum when an active visit belongs to another museum and scopes saved routes',
    (tester) async {
      await http.runWithClient(
        () async {
          await screenSize(tester, const Size(390, 844));
          await tester.pumpWidget(host(const PersonalizedTourBuilder()));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          // Builder for museum 7 remains accessible (not hijacked by museum 99's active visit)
          expect(find.text('Tạo lộ trình AI'), findsOneWidget);
          expect(find.textContaining('Đang có chuyến đi tại'), findsOneWidget);
          expect(find.text('Tiếp tục ›'), findsOneWidget);
          // Only museum 7's saved route is counted/displayed, not museum 99's
          expect(find.text('Gần nhất: Tuyến Bảo tàng 7'), findsOneWidget);
          expect(find.textContaining('Tuyến Bảo tàng 99'), findsNothing);
        },
        () => MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/visits/me')) {
            return response([
              {
                'id': 888,
                'museumId': 99,
                'tourId': 12,
                'status': 'InProgress',
                'startedAt': '2026-12-31T02:00:00Z',
              },
            ]);
          }
          if (path.endsWith('/tours/saved-routes')) {
            return response([
              {
                'id': 701,
                'museumId': 99,
                'tourId': 12,
                'tourVersionId': 1201,
                'title': 'Tuyến Bảo tàng 99',
                'estimatedMinutes': 45,
                'artifactIds': [1],
                'versionStatus': 'approved',
              },
              {
                'id': 702,
                'museumId': 7,
                'tourId': 34,
                'tourVersionId': 3401,
                'title': 'Tuyến Bảo tàng 7',
                'estimatedMinutes': 30,
                'artifactIds': [1],
                'versionStatus': 'approved',
              },
            ]);
          }
          return response([]);
        }),
      );
    },
  );
}
