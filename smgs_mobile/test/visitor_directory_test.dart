import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smgs_mobile/screens/museum/visitor_directory_screen.dart';
import 'package:smgs_mobile/screens/museum/visitor_indoor_map_screen.dart';
import 'package:smgs_mobile/widgets/artifact_photo.dart';
import 'widget_test.dart' show host, screenSize;

const nodeA = '11111111-1111-4111-8111-111111111111';
const nodeB = '22222222-2222-4222-8222-222222222222';
Map<String, dynamic> mapJson() => {
  'id': 5,
  'museumId': 7,
  'floorId': 2,
  'name': 'Sơ đồ tầng 1',
  'revision': 3,
  'imageKey': 'floor.png',
  'imageWidth': 600,
  'imageHeight': 400,
  'nodes': [
    {'id': nodeA, 'label': 'Điểm đầu', 'x': 0.1, 'y': 0.2},
    {'id': nodeB, 'label': 'Điểm đích', 'x': 0.7, 'y': 0.6},
  ],
  'markers': [
    {
      'id': 'start',
      'label': 'Hiện vật đầu',
      'artifactId': 10,
      'nodeId': nodeA,
      'x': 0.1,
      'y': 0.2,
      'isActive': true,
      'isDestination': true,
    },
    {
      'id': 'target',
      'label': 'Trống đồng',
      'artifactId': 11,
      'nodeId': nodeB,
      'x': 0.7,
      'y': 0.6,
      'isActive': true,
      'isDestination': true,
    },
  ],
  'edges': [
    {
      'id': 'edge',
      'fromNodeId': nodeA,
      'toNodeId': nodeB,
      'bidirectional': true,
      'isAccessible': true,
    },
  ],
};
Map<String, dynamic> directory() => {
  'museumId': 7,
  'museumName': 'Bảo tàng thử',
  'galleries': [
    {
      'id': 3,
      'name': 'Phòng Đông Sơn',
      'floorId': 2,
      'floorName': 'Tầng 1',
      'levelNo': 1,
      'buildingName': 'Nhà A',
    },
    {
      'id': 4,
      'name': 'Phòng Gốm',
      'floorId': 6,
      'floorName': 'Tầng 2',
      'levelNo': 2,
      'buildingName': 'Nhà A',
    },
  ],
  'maps': [
    {'id': 5, 'name': 'Sơ đồ tầng 1', 'floorId': 2},
  ],
  'artifacts': [
    {
      'id': 11,
      'name': 'Trống đồng',
      'galleryId': 3,
      'galleryName': 'Phòng Đông Sơn',
      'floorId': 2,
      'floorName': 'Tầng 1',
      'buildingName': 'Nhà A',
      'maps': [
        {'id': 5, 'name': 'Sơ đồ tầng 1'},
      ],
    },
    {
      'id': 12,
      'name': 'Bình gốm',
      'galleryId': 4,
      'galleryName': 'Phòng Gốm',
      'floorId': 6,
      'floorName': 'Tầng 2',
      'buildingName': 'Nhà A',
      'maps': [],
    },
  ],
};
http.Response data(dynamic value) => http.Response(
  jsonEncode({'data': value}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Future<void> frames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder get pageScroll => find
    .byWidgetPredicate(
      (widget) =>
          widget is Scrollable &&
          axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
    )
    .first;

void main() {
  for (final count in [1, 12]) {
    testWidgets('one building, $count floors, compact width and large text', (tester) async {
      await screenSize(tester, const Size(320, 700));
      final catalog = directory();
      catalog['maps'] = [
        for (var i = 0; i < count; i++)
          {
            'id': 5 + i, 'floorId': 2 + i, 'levelNo': i,
            'floorName': i == 0 ? 'Tầng trệt' : 'Tầng $i',
            'buildingName': 'Tòa nhà chính',
          },
      ];
      await http.runWithClient(() async {
        await tester.pumpWidget(host(VisitorIndoorMapScreen(
          mapId: 4 + count, directory: catalog,
        ), scale: 1.3));
        await tester.pumpAndSettle();
        expect(find.text('Tòa nhà chính'), findsOneWidget);
        expect(find.byTooltip('Chọn tòa nhà'), findsNothing);
        expect(find.byIcon(Icons.expand_more), findsNothing);
        expect(find.byTooltip('Mật độ khách').hitTestable(), findsOneWidget);
        expect(find.byTooltip('Chú thích và lọc phòng').hitTestable(), findsOneWidget);
        if (count == 1) {
          expect(find.text('Tầng'), findsNothing);
          expect(find.text('0'), findsNothing);
        } else {
          expect(find.text('11').hitTestable(), findsOneWidget);
          await tester.drag(find.text('11'), const Offset(600, 0));
          await tester.pumpAndSettle();
          await tester.tap(find.text('0'));
          await tester.pumpAndSettle();
          expect(find.text('Tầng trệt'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
      }, () => MockClient((req) async => data(req.url.path.endsWith('/published')
        ? {...mapJson(), 'imageKey': null,
            'id': int.parse(req.url.pathSegments.reversed.elementAt(1)),
            'roomZones': [
              {'galleryId': 3, 'roomNumber': 23, 'galleryName': 'Đông Sơn', 'points': [
                {'x': .6, 'y': .5}, {'x': .8, 'y': .5}, {'x': .8, 'y': .7},
              ]}
            ]}
        : {})));
    });
  }

  testWidgets('pan, pinch and return to the last scanned artifact', (tester) async {
    await screenSize(tester, const Size(390, 844));
    await http.runWithClient(() async {
      await tester.pumpWidget(host(const VisitorIndoorMapScreen(mapId: 5)));
      await tester.pumpAndSettle();
      final viewer = find.byType(InteractiveViewer);
      final camera = tester.widget<InteractiveViewer>(viewer).transformationController!;
      final center = tester.getSize(viewer).center(Offset.zero);
      final fit = camera.value.entry(0, 0);
      expect((camera.toScene(center) - const Offset(300, 200)).distance, lessThan(0.01));
      final focal = tester.getCenter(viewer);
      final left = await tester.startGesture(focal - const Offset(30, 0));
      final right = await tester.startGesture(focal + const Offset(30, 0));
      await left.moveBy(const Offset(-40, 0));
      await right.moveBy(const Offset(40, 0));
      await tester.pump();
      await left.up();
      await right.up();
      expect(camera.value.entry(0, 0), greaterThan(fit));
      await tester.tap(find.byTooltip('Căn giữa vừa khung hình'));
      await tester.pumpAndSettle();
      await tester.dragFrom(focal + const Offset(-50, 120), const Offset(45, 65));
      await tester.pumpAndSettle();
      expect((camera.toScene(center) - const Offset(300, 200)).distance, greaterThan(10));
      await tester.tap(find.byTooltip('Về vị trí của bạn'));
      await tester.pumpAndSettle();
      expect((camera.toScene(center) - const Offset(60, 80)).distance, lessThan(0.01));
      expect(find.text('Bạn ở đây'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async => data(
      request.url.path.endsWith('/published')
          ? {...mapJson(), 'imageKey': null}
          : {
              'source': 'artifact_qr', 'mapId': 5, 'markerId': 'start',
              'isFresh': false, 'confirmedAt': '2025-01-01T10:00:00Z',
            },
    )));
  });

  testWidgets('search focuses a numbered room without a linked pin on a small screen', (tester) async {
    await screenSize(tester, const Size(320, 680));
    await http.runWithClient(() async {
      await tester.pumpWidget(host(const VisitorIndoorMapScreen(mapId: 5), scale: 1.25));
      await frames(tester);
      final controller = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
      final before = controller.value.entry(0, 0);
      await tester.tap(find.byTooltip('Tìm hiện vật hoặc phòng'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 284);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextField), 'phòng 12');
      await frames(tester);
      expect(find.text('Đông Sơn').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Đông Sơn'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(controller.value.entry(0, 0), greaterThan(before));
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async => data(
      request.url.path.endsWith('/published')
          ? {...mapJson(), 'imageKey': null, 'roomZones': [
              {'galleryId': 3, 'roomNumber': 12, 'galleryName': 'Đông Sơn', 'points': [
                {'x': .6, 'y': .5}, {'x': .8, 'y': .5}, {'x': .8, 'y': .7},
              ]}
            ]}
          : {})));
  });

  testWidgets('room legend focuses the room and switches map labels', (tester) async {
    await screenSize(tester, const Size(390, 844));
    await http.runWithClient(() async {
      await tester.pumpWidget(host(const VisitorIndoorMapScreen(mapId: 5)));
      await tester.pumpAndSettle();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('Trống đồng'), findsNothing);
      await tester.tap(find.byTooltip('Chú thích và lọc phòng'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.widgetWithText(ListTile, 'Kỷ vật'), matching: find.text('1')), findsOneWidget);
      await tester.tap(find.text('Đông Sơn'));
      await tester.pumpAndSettle();
      expect(find.text('12'), findsNothing);
      expect(find.text('Trống đồng'), findsOneWidget);
      final viewer = find.byType(InteractiveViewer);
      final camera = tester.widget<InteractiveViewer>(viewer).transformationController!;
      final center = camera.toScene(tester.getSize(viewer).center(Offset.zero));
      expect((center - const Offset(420, 240)).distance, lessThan(0.01));
      await tester.tap(find.byTooltip('Căn giữa vừa khung hình'));
      await tester.pumpAndSettle();
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Trống đồng'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async => data(request.url.path.endsWith('/published')
      ? {...mapJson(), 'imageKey': null, 'roomZones': [
          {'galleryId': 4, 'galleryName': 'Kỷ vật', 'points': [
            {'x': .1, 'y': .1}, {'x': .3, 'y': .1}, {'x': .3, 'y': .3},
          ]},
          {'galleryId': 3, 'roomNumber': 12, 'galleryName': 'Đông Sơn', 'points': [
            {'x': .6, 'y': .5}, {'x': .8, 'y': .5}, {'x': .8, 'y': .7}, {'x': .6, 'y': .7},
          ]}
        ]}
      : {})));
  });

  testWidgets('fresh checkpoint on another floor routes without a prompt', (
    tester,
  ) async {
    await screenSize(tester, const Size(390, 844));
    var requests = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          host(const VisitorIndoorMapScreen(mapId: 6, targetArtifactId: 11)),
        );
        await frames(tester);
        expect(find.text('Vị trí hiện tại của bạn'), findsOneWidget);
        await tester.tap(find.text('Chỉ đường đến điểm này'));
        await frames(tester);
        expect(find.text('Kiểm tra điểm xuất phát'), findsNothing);
        expect(requests, 1);
        expect(find.text('Đoạn tiếp'), findsOneWidget);
        expect(find.byIcon(Icons.my_location_rounded), findsWidgets);
        expect(
          find.descendant(
            of: find.byType(ClipOval),
            matching: find.byType(ArtifactPhoto),
          ),
          findsWidgets,
        );
        await tester.tap(find.text('Đoạn tiếp'));
        await frames(tester);
        expect(find.text('Đi theo tuyến xanh đến Trống đồng.'), findsOneWidget);
      },
      () => MockClient((req) async {
        if (req.url.path.endsWith('/published')) {
          final id = int.parse(req.url.pathSegments.reversed.elementAt(1));
          return data({...mapJson(), 'id': id, 'imageKey': null});
        }
        if (req.url.path.endsWith('/presence')) {
          return data({
            'source': 'checkpoint_qr',
            'mapId': 5,
            'nodeId': nodeA,
            'markerId': 'start',
            'isFresh': true,
            'label': 'Lối vào',
            'confirmedAt': DateTime.now().toUtc().toIso8601String(),
          });
        }
        if (req.url.path.endsWith('/presence/route')) {
          requests++;
          expect(jsonDecode(req.body)['mapId'], 6);
          return data({
            'segments': [
              {
                'mapId': 5,
                'mapName': 'Tầng 1',
                'revision': 3,
                'nodeIds': [nodeA, nodeB],
                'connectorLabel': 'Cầu thang A',
              },
              {
                'mapId': 6,
                'mapName': 'Tầng 2',
                'revision': 3,
                'nodeIds': [nodeA, nodeB],
              },
            ],
          });
        }
        return data({});
      }),
    );
  });

  testWidgets(
    'QR floor opens first; picker shows floors by building and switching clears selection',
    (tester) async {
      await screenSize(tester, const Size(390, 844));
      final catalog = directory();
      final maps = catalog['maps'] as List;
      catalog['maps'] = [
        ...maps,
        {
          'id': 6,
          'floorId': 6,
          'name': 'Sơ đồ tầng 2',
          'floorName': 'Tầng 2',
          'buildingName': 'Nhà A',
        },
        {
          'id': 7,
          'floorId': 9,
          'name': 'Sơ đồ sảnh',
          'floorName': 'Sảnh',
          'buildingName': 'Nhà B',
        },
      ];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(const VisitorDirectoryScreen(museumId: 7)),
          );
          await frames(tester);
          expect(find.text('Nhà A'), findsOneWidget);
          expect(find.text('Tầng 2'), findsOneWidget);
          expect(find.byTooltip('Chọn tòa nhà'), findsOneWidget);
          expect(tester.getCenter(find.text('1')).dy, tester.getCenter(find.text('2')).dy);
          await tester.tap(find.text('1'));
          await frames(tester);
          expect(find.text('Tầng 1'), findsOneWidget);
          await tester.tap(find.byTooltip('Trống đồng'));
          await frames(tester);
          expect(find.text('Chỉ đường đến điểm này'), findsOneWidget);
          await screenSize(tester, const Size(844, 390));
          await frames(tester);
          expect(tester.takeException(), isNull);
          await tester.tap(find.text('Nhà A'));
          await tester.pumpAndSettle();
          expect(find.text('Chọn tòa nhà'), findsOneWidget);
          await tester.tap(find.text('Nhà B'));
          await tester.pumpAndSettle();
          expect(find.text('Nhà B'), findsOneWidget);
          expect(find.text('Tầng'), findsNothing);
          expect(find.byTooltip('Chọn tòa nhà'), findsOneWidget);
          expect(find.text('Chỉ đường đến điểm này'), findsNothing);
          expect(find.text('2'), findsNothing);
        },
        () => MockClient((req) async {
          if (req.url.path.endsWith('visitor-directory')) return data(catalog);
          if (req.url.path.endsWith('/presence')) {
            return data({'isFresh': true, 'mapId': 6});
          }
          if (req.url.path.endsWith('/published')) {
            return data({
              ...mapJson(),
              'id': int.parse(req.url.pathSegments.reversed.elementAt(1)),
              'imageKey': null,
            });
          }
          return data({});
        }),
      );
    },
  );
  testWidgets(
    'Directory shows the actual room and opens the actual published map with the chosen destination',
    (tester) async {
      await screenSize(tester, const Size(390, 844));
      final requests = <String>[];
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(
              const VisitorDirectoryScreen(
                museumId: 7,
                museumName: 'Bảo tàng thử',
                initialArtifactId: 11,
              ),
            ),
          );
          await frames(tester);
          expect(find.byType(VisitorIndoorMapScreen), findsOneWidget);
          expect(find.text('Tìm hiện vật & chỉ đường'), findsNothing);
          expect(find.text('Trống đồng'), findsWidgets);
          expect(requests, contains('/api/indoor-maps/5/published'));
          for (final width in [360.0, 375.0, 390.0, 430.0]) {
            await screenSize(tester, Size(width, 800));
            await frames(tester);
            expect(
              find.byTooltip('Quét QR xác định vị trí đang đứng').hitTestable(),
              findsOneWidget,
            );
            expect(tester.takeException(), isNull);
          }
          final viewer = tester.widget<InteractiveViewer>(
            find.byType(InteractiveViewer),
          );
          expect(
            viewer.transformationController!.value.entry(0, 0),
            lessThan(1),
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await frames(tester);
        },
        () => MockClient((request) async {
          requests.add(request.url.path);
          if (request.url.path.endsWith('visitor-directory')) {
            return data(directory());
          }
          if (request.url.path.endsWith('/published')) return data(mapJson());
          return http.Response.bytes(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGP4DwQACfsD/fteaysAAAAASUVORK5CYII=',
            ),
            200,
            headers: {'content-type': 'image/png'},
          );
        }),
      );
    },
  );
  testWidgets(
    'Directory filters rooms and artifacts at 320px with enlarged text; missing map stays explicit',
    (tester) async {
      await screenSize(tester, const Size(320, 700));
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(const VisitorDirectoryScreen(museumId: 7), scale: 1.3),
          );
          await frames(tester);
          await tester.tap(find.byTooltip('Tìm hiện vật hoặc phòng'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'Bình gốm');
          await frames(tester);
          await tester.tap(find.widgetWithText(ListTile, 'Bình gốm'));
          await tester.pumpAndSettle();
          expect(
            find.text('Chưa có điểm liên kết trên sơ đồ đã xuất bản.'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
        () => MockClient((req) async {
          if (req.url.path.endsWith('/published')) {
            return data({...mapJson(), 'imageKey': null});
          }
          if (req.url.path.endsWith('visitor-directory')) {
            return data(directory());
          }
          return data({});
        }),
      );
    },
  );
  testWidgets(
    'Directory retries API errors without substituting sample rooms or maps',
    (tester) async {
      var calls = 0;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(const VisitorDirectoryScreen(museumId: 7)),
          );
          await frames(tester);
          final retry = find.text('Thử lại');
          await tester.tap(retry);
          await frames(tester);
          expect(find.text('Bảo tàng chưa xuất bản sơ đồ.'), findsOneWidget);
          expect(calls, 2);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((_) async {
          calls++;
          return calls == 1
              ? http.Response('{"message":"Chưa tải được danh mục"}', 503)
              : data({...directory(), 'maps': []});
        }),
      );
    },
  );
  testWidgets(
    'Map image failure shows a retry state instead of a blank floor plan',
    (tester) async {
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(const VisitorIndoorMapScreen(mapId: 5, targetArtifactId: 11)),
          );
          await frames(tester);
          expect(
            find.textContaining('Chưa tải được ảnh sơ đồ'),
            findsOneWidget,
          );
          expect(find.text('Thử lại'), findsOneWidget);
          expect(find.byType(InteractiveViewer), findsNothing);
          expect(tester.takeException(), isNull);
        },
        () => MockClient(
          (request) async => request.url.path.endsWith('/published')
              ? data(mapJson())
              : http.Response('', 503),
        ),
      );
    },
  );
}
