import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smgs_mobile/models/museum.dart';
import 'package:smgs_mobile/services/app_services.dart';
import 'package:smgs_mobile/services/visitor_experience_api.dart';
import 'package:smgs_mobile/screens/tours/personalized_tour_screen.dart';
import 'package:smgs_mobile/screens/tours/published_tours_screen.dart';
import 'package:smgs_mobile/widgets/curated_tour_recommendation_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'support/fake_services.dart';
import 'widget_test.dart' show host, screenSize, tapText;

class TestTourCatalog extends MockCatalogService {
  @override
  List<Museum> get museums => [super.museums.first.copyWith(id: '7')];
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
          if (path.endsWith('/interests') || path.endsWith('/me')) {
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
          expect(find.text('v1'), findsOneWidget);
          expect(find.textContaining('TRẠM TIẾP THEO #0'), findsNothing);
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
}
