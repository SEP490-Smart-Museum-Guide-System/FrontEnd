import 'dart:convert';
import 'package:flutter/material.dart' show BottomSheet;
import 'package:flutter/widgets.dart' show Size, SizedBox;
import 'package:smgs_mobile/models/indoor_map.dart';
import 'package:smgs_mobile/screens/museum/crowd_routing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:smgs_mobile/screens/museum/visitor_indoor_map_screen.dart';
import 'visitor_directory_test.dart' show data, frames, mapJson, nodeA, nodeB;
import 'widget_test.dart' show host, screenSize;

void main() {
  test('rank distinct rooms by density then walking distance', () {
    final plan = mapJson();
    for (final (id, x) in [
      (4, .8),
      (5, .5),
      (6, .3),
      (7, .2),
      (8, .15),
      (9, .12),
      (4, .65),
    ]) {
      final node = '$id-$x';
      (plan['nodes'] as List).add({'id': node, 'x': x, 'y': .2});
      (plan['edges'] as List).add({
        'id': node,
        'fromNodeId': nodeA,
        'toNodeId': node,
      });
      (plan['markers'] as List).add({
        'id': node,
        'nodeId': node,
        'galleryId': id,
        'isActive': true,
        'isDestination': true,
      });
    }
    final routing = CrowdRouting(
      PublishedIndoorMap.fromJson(plan),
      [],
      [],
      false,
    );
    final choices = routing.options(
      {4: 'low', 5: 'low', 6: 'medium', 7: 'none', 8: 'high', 9: 'low'},
      9,
      nodeA,
      false,
    );
    expect(choices.map((o) => o.marker.galleryId), [5, 4, 6]);
    expect(choices[1].marker.nodeId, '4-0.65');
    final closed = CrowdRouting(
      PublishedIndoorMap.fromJson({...plan, 'closedGalleryIds': [4]}),
      [], [], false,
    );
    expect(closed.options({4: 'low', 5: 'low'}, 9, nodeA, false)
        .map((o) => o.gallery), [5]);
    int first() => routing
        .options({4: 'low', 5: 'low'}, 9, nodeA, false)
        .first
        .marker
        .galleryId!;
    routing.visited.add(5);
    expect(first(), 4);
    routing.visited.clear();
    routing.incoming[5] = 2;
    expect(first(), 4);
  });
  for (final scenario in [
    'detour',
    'maintenance',
    'closedRoom',
    'maintenanceAfterOpen',
    'maintenanceAfterOffer',
    'maintenanceWhileAway',
    'continue',
    'same',
    'unknown',
    'unavailable',
    'blocked',
    'nearby',
    'later',
    'floors',
    'failed',
    'tour',
    'tourBusy',
    'tourWait',
    'tourCancel',
    'tourCross',
    'tourVisited',
    'tourUnavailable',
    'forecast',
    'race',
  ]) {
    testWidgets('crowd routing $scenario', (tester) async {
      await screenSize(
        tester,
        Size(
          ['nearby', 'tourBusy', 'tourWait'].contains(scenario) ? 320 : 390,
          844,
        ),
      );
      final routes = <Map>[];
      final tour = scenario.startsWith('tour');
      final registered = <String>[];
      final floors = scenario == 'floors';
      var level = 'high';
      var expected = '2026-12-20T18:15:00Z';
      final crowded = [
        'tourBusy',
        'tourCross',
        'tourWait',
        'tourCancel',
      ].contains(scenario);
      var alternateLevel = crowded ? 'high' : 'low';
      final plan = mapJson();
      plan['imageKey'] = null;
      if (scenario == 'closedRoom') plan['closedGalleryIds'] = [4];
      plan['roomZones'] = [
        for (final (id, x, y) in [(3, 0.7, 0.6), (4, 0.4, 0.3)])
          {
            'galleryId': id,
            'roomNumber': id == 3 ? 7 : 5,
            'galleryName': id == 3
                ? 'Kỷ vật kháng chiến'
                : 'Đấu tranh cách mạng giai đoạn 1930–1954',
            'points': [
              {'x': x - .05, 'y': y - .05},
              {'x': x + .05, 'y': y - .05},
              {'x': x + .05, 'y': y + .05},
              {'x': x - .05, 'y': y + .05},
            ],
          },
      ];
      if (scenario == 'nearby') {
        (plan['roomZones'] as List).last['points'] = [
          for (final (x, y) in [
            (.13567, .08247),
            (.27650, .08772),
            (.26251, .49535),
            (.23276, .49535),
            (.22839, .86450),
            (.13654, .85400),
            (.13742, .79627),
          ])
            {'x': x, 'y': y},
        ];
      }
      (plan['nodes'] as List).add({
        'id': 'c',
        'x': scenario == 'nearby' ? 0.29662 : 0.4,
        'y': scenario == 'nearby' ? 0.50407 : 0.3,
        'type': 'corridor',
        'label': 'C',
      });
      if (scenario != 'blocked') {
        (plan['edges'] as List).add({
          'id': 'ac',
          'fromNodeId': nodeA,
          'toNodeId': 'c',
        });
      }
      if (scenario != 'nearby') {
        (plan['markers'] as List).add({
          'id': 'pot',
          'underMaintenance': scenario == 'maintenance',
          'nodeId': 'c',
          'galleryId': 4,
          'artifactId': 12,
          'x': .4,
          'y': .3,
          'label': 'Bình gốm',
          'isActive': true,
          'isDestination': true,
        });
      }
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(
              VisitorIndoorMapScreen(
                mapId: 5,
                targetArtifactId: 11,
                visitId: tour ? 9 : null,
                directory: scenario == 'tourCross'
                    ? {
                        'artifacts': [
                          {
                            'id': 11,
                            'maps': [
                              {'id': 5},
                            ],
                          },
                          {
                            'id': 12,
                            'maps': [
                              {'id': 6},
                            ],
                          },
                        ],
                      }
                    : null,
              ),
            ),
          );
          await frames(tester);
          if (scenario == 'closedRoom') {
            await tester.tap(find.text('Đang bảo trì · Xem giờ dự kiến'));
            await tester.pumpAndSettle();
            expect(find.textContaining('01:15 · 21/12/2026'), findsOneWidget);
            expected = '2026-12-20T19:45:00Z';
            await tester.pump(const Duration(seconds: 30));
            await frames(tester);
            expect(find.textContaining('02:45 · 21/12/2026'), findsOneWidget);
            await tester.tapAt(const Offset(10, 10));
            await tester.pumpAndSettle();
            expect(find.textContaining('5 · Đang bảo trì'), findsOneWidget);
            expected = '2026-12-20T12:00:00Z';
            await tester.tap(find.textContaining('5 · Đang bảo trì'));
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pumpAndSettle();
            expect(find.textContaining('Đã quá giờ dự kiến'), findsOneWidget);
            await tester.tapAt(const Offset(10, 10));
            await tester.pumpAndSettle();
          }
          if (scenario == 'maintenanceAfterOpen') {
            (plan['markers'] as List).firstWhere(
              (marker) => marker['artifactId'] == 11,
            )['underMaintenance'] = true;
          }
          await tester.tap(find.text('Chỉ đường đến điểm này'));
          await frames(tester);
          if (scenario == 'maintenanceAfterOpen') {
            expect(find.textContaining('Hiện vật đang bảo trì'), findsOneWidget);
            expect(find.text('Chỉ đường đến điểm này'), findsNothing);
            expect(registered, isEmpty);
            expect(routes, isEmpty);
            return;
          }
          if (['same', 'unknown', 'unavailable'].contains(scenario)) {
            expect(routes.single['artifactId'], 11);
            return;
          }
          const original = 'Phòng 7: Kỷ vật kháng chiến';
          const alternative =
              'Phòng 5: Đấu tranh cách mạng giai đoạn 1930–1954';
          expect(find.text(original), findsOneWidget);
          expect(
            find.textContaining(
              scenario == 'forecast' ? 'Dự kiến đông' : 'Đang đông',
            ),
            findsOneWidget,
          );
          if (scenario == 'closedRoom') {
            expect(find.descendant(of: find.byType(BottomSheet), matching: find.text(alternative)), findsNothing);
            expect(registered, isEmpty);
            return;
          }
          if (scenario == 'maintenance') {
            expect(find.text(alternative), findsNothing);
            expect(find.textContaining('hành lang gần phòng'), findsNothing);
            await tester.tapAt(const Offset(10, 10));
            await tester.pumpAndSettle();
            await tester.tap(find.byTooltip('Bình gốm · Đang bảo trì'));
            await frames(tester);
            expect(find.textContaining('Hiện vật đang bảo trì'), findsOneWidget);
            expect(find.text('Chỉ đường đến điểm này'), findsNothing);
            expect(registered, isEmpty);
            expect(routes, isEmpty);
            return;
          }
          if (crowded) {
            expect(find.textContaining('Khoảng 18 khách'), findsOneWidget);
            if (scenario == 'tourWait' || scenario == 'tourCancel') {
              expect(find.text(alternative), findsNothing);
              await tester.tap(find.text('Chờ thông báo khi bớt đông'));
              await frames(tester);
              expect(registered, isEmpty);
              expect(find.text('Hủy chờ'), findsOneWidget);
              if (scenario == 'tourCancel') {
                await tester.tap(find.text('Hủy chờ'));
                await frames(tester);
              }
              alternateLevel = 'none';
              await tester.pump(const Duration(seconds: 15));
              await frames(tester);
              expect(find.text('Chỉ đường'), findsNothing);
              alternateLevel = 'medium';
              await tester.pump(const Duration(seconds: 15));
              await frames(tester);
              expect(registered, isEmpty);
              if (scenario == 'tourCancel') {
                expect(find.text('Chỉ đường'), findsNothing);
                return;
              }
              expect(find.text(alternative), findsOneWidget);
              await tester.tap(find.text('Chỉ đường'));
              await frames(tester);
              expect(routes.last['artifactId'], 12);
              return;
            }
            expect(find.textContaining('Khoảng 12 khách'), findsOneWidget);
            await tester.tap(find.text(alternative));
            await frames(tester);
            expect(registered.single, '4');
            expect(routes.last['artifactId'], 12);
            if (scenario == 'tourCross') expect(routes.last['mapId'], 6);
            await tester.pumpWidget(host(const SizedBox.shrink()));
            return;
          }
          if (tour && scenario != 'tour') {
            expect(find.text(alternative), findsNothing);
            await tester.tap(find.text('Vẫn đến phòng 7'));
            await frames(tester);
            expect(routes.single['artifactId'], 11);
            return;
          }
          if (tour) expect(find.textContaining('Trạm 2'), findsOneWidget);
          if (!floors) expect(routes, isEmpty);
          if (scenario == 'continue' || scenario == 'blocked') {
            if (scenario == 'blocked') {
              expect(find.text(alternative), findsNothing);
            }
            await tester.tap(find.text('Vẫn đến phòng 7'));
            await frames(tester);
            expect(routes.single['artifactId'], 11);
            return;
          }
          if (scenario == 'nearby') {
            expect(
              find.textContaining('Chỉ đường tới hành lang gần phòng'),
              findsOneWidget,
            );
          }
          expect(find.textContaining('Đấu tranh cách mạng'), findsOneWidget);
          if (scenario == 'maintenanceAfterOffer') {
            (plan['markers'] as List).last['underMaintenance'] = true;
          }
          await tester.tap(find.text(alternative));
          await frames(tester);
          if (scenario == 'maintenanceAfterOffer') {
            expect(find.textContaining('Đang bảo trì'), findsWidgets);
            expect(registered, isEmpty);
            expect(routes, isEmpty);
            return;
          }
          expect(registered.first, '4');
          if (scenario == 'race') {
            expect(routes, isEmpty);
            expect(find.textContaining('không còn phù hợp'), findsOneWidget);
            return;
          }
          expect(routes.last['targetNodeId'], 'c');
          if (floors) expect(find.text('Đoạn tiếp'), findsOneWidget);
          if (scenario == 'failed') {
            expect(find.text('Trống đồng'), findsWidgets);
            await tester.pump(const Duration(seconds: 16));
            expect(find.text('Quay lại'), findsNothing);
            return;
          }
          level = 'none';
          await tester.pump(const Duration(seconds: 15));
          await frames(tester);
          expect(find.text('Quay lại'), findsNothing);
          level = 'medium';
          if (scenario == 'maintenanceWhileAway') {
            (plan['markers'] as List).firstWhere(
              (marker) => marker['artifactId'] == 11,
            )['underMaintenance'] = true;
          }
          await tester.pump(const Duration(seconds: 15));
          await frames(tester);
          if (scenario == 'maintenanceWhileAway') {
            expect(find.text('Quay lại'), findsNothing);
            return;
          }
          expect(find.text(original), findsOneWidget);
          await tester.tap(
            find.text(scenario == 'later' ? 'Để sau' : 'Quay lại'),
          );
          await frames(tester);
          if (scenario == 'later') {
            expect(routes.length, 1);
            expect(find.text('Quay lại'), findsNothing);
          } else {
            expect(routes.last['artifactId'], 11);
          }
        },
        () => MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/progress')) {
            return data({
              'tourId': 8,
              'nextArtifactId': 11,
              'stops': [
                {'artifactId': 11, 'orderNo': 1},
                {
                  'artifactId': 12,
                  'orderNo': 2,
                  'stopStatus': scenario == 'tourVisited'
                      ? 'visited'
                      : scenario == 'tourUnavailable'
                      ? 'unavailable'
                      : 'pending',
                },
              ],
            });
          }
          if (path.contains('/intent/') && req.method == 'POST') {
            registered.add(req.url.pathSegments.last);
            return data({
              'token': scenario == 'race' ? null : 'token-${registered.length}',
            });
          }
          if (path.endsWith('/published')) {
            final mapId = int.parse(req.url.pathSegments.reversed.elementAt(1));
            return data({
              ...plan,
              if (scenario == 'tourCross')
                'markers': (plan['markers'] as List)
                    .where(
                      (m) => mapId == 5
                          ? m['artifactId'] != 12
                          : m['artifactId'] == 12,
                    )
                    .toList(),
              'id': mapId,
            });
          }
          if (path.endsWith('/presence')) {
            return data({
              'mapId': floors ? 6 : 5,
              'source': 'checkpoint_qr',
              'nodeId': nodeA,
              'markerId': 'start',
              'galleryId': scenario == 'same' ? 3 : 1,
              'isFresh': true,
              'confirmedAt': DateTime.now().toUtc().toIso8601String(),
            });
          }
          if (path.endsWith('/closed-galleries')) {
            if (scenario != 'closedRoom') return data({'closedGalleryIds': []});
            return data({
              'now': '2026-12-20T16:15:00Z',
              'closedGalleryIds': [4],
              'closures': [{'galleryId': 4, 'expectedEnd': expected}],
            });
          }
          if (path.endsWith('/density')) {
            if (scenario == 'unavailable') return http.Response('', 503);
            return data({
              'rooms': [
                {
                  'galleryId': 3,
                  'count': 18,
                  'high': 11,
                  'level': scenario == 'unknown'
                      ? 'none'
                      : scenario == 'forecast' && level == 'high'
                      ? 'medium'
                      : level,
                  if (scenario == 'forecast') 'projectedLevel': level,
                },
                {
                  'galleryId': 4,
                  'level': alternateLevel,
                  'high': 11,
                  'count': alternateLevel == 'medium'
                      ? 8
                      : scenario == 'tourWait' || scenario == 'tourCancel'
                      ? 17
                      : 12,
                },
              ],
            });
          }
          if (path.endsWith('/presence/route')) {
            final body = jsonDecode(req.body);
            routes.add(body);
            if (scenario == 'failed') return http.Response('', 422);
            if (floors) {
              return data({
                'segments': [
                  {
                    'mapId': 6,
                    'mapName': 'Tầng 1',
                    'revision': 3,
                    'nodeIds': [nodeA, nodeB],
                    'connectorLabel': 'Cầu thang A',
                  },
                  {
                    'mapId': 5,
                    'mapName': 'Tầng 2',
                    'revision': 3,
                    'nodeIds': [nodeA, body['targetNodeId']],
                  },
                ],
              });
            }
            return data({
              'revision': 3,
              'route': {
                'nodeIds': [nodeA, body['targetNodeId'] ?? nodeB],
              },
            });
          }
          return data({});
        }),
      );
    });
  }
}
