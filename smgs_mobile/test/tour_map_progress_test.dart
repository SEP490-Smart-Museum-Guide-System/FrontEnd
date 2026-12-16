import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:smgs_mobile/models/tour_map_progress.dart';
import 'package:smgs_mobile/screens/museum/visit_progress_screen.dart';
import 'package:smgs_mobile/screens/museum/visitor_indoor_map_screen.dart';

import 'visitor_directory_test.dart'
    show data, directory, frames, mapJson, nodeA, nodeB;
import 'widget_test.dart' show host, screenSize;

void main() {
  testWidgets('tour filter hides unrelated pins and restores them', (tester) async {
    await screenSize(tester, const Size(390, 844));
    await http.runWithClient(() async {
      await tester.pumpWidget(host(const VisitorIndoorMapScreen(mapId: 5)));
      await frames(tester);
      final filter = find.text('Chỉ trong tour');
      expect(filter, findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(host(const VisitorIndoorMapScreen(mapId: 5, visitId: 23)));
      await frames(tester);
      expect(find.byTooltip('Hiện vật đầu'), findsOneWidget);
      await tester.tap(filter);
      await frames(tester);
      expect(find.byTooltip('Hiện vật đầu'), findsNothing);
      expect(find.byTooltip('Trống đồng'), findsOneWidget);
      await tester.tap(filter);
      await frames(tester);
      expect(find.byTooltip('Hiện vật đầu'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }, () => MockClient((request) async {
      if (request.url.path.endsWith('/published')) {
        return data({...mapJson(), 'imageKey': null});
      }
      if (request.url.path.endsWith('/progress')) {
        return data({
          'tourId': 1,
          'stops': [{'artifactId': 11, 'orderNo': 1}],
        });
      }
      return data({});
    }));
  });

  test('saved order, visited and exempted stops follow the visit response', () {
    final tour = TourMapProgress({
      'nextArtifactId': 90,
      'stops': [
        {'artifactId': 90, 'orderNo': 3, 'stopStatus': 'pending'},
        {'artifactId': 70, 'orderNo': 1, 'lastVisitedAt': '2026-12-11'},
        {'artifactId': 80, 'orderNo': 2, 'stopStatus': 'exempted'},
      ],
    });
    expect(tour.stops.map((s) => s.order), [1, 2, 3]);
    expect(tour.visited, 1);
    expect(tour.total, 2);
    expect(tour.next?.order, 3);
  });
  testWidgets(
    'map remains usable and reloads tour progress after a network error',
    (tester) async {
      var reads = 0;
      await http.runWithClient(
        () async {
          await tester.pumpWidget(
            host(const VisitorIndoorMapScreen(mapId: 5, visitId: 23)),
          );
          await frames(tester);
          expect(find.byType(InteractiveViewer), findsOneWidget);
          await tester.tap(find.text('Tải lại tiến độ tour'));
          await frames(tester);
          expect(find.text('➜ 2'), findsOneWidget);
          expect(find.text('✓ 1'), findsOneWidget);
        },
        () => MockClient((req) async {
          if (req.url.path.endsWith('/progress')) {
            if (++reads == 1) return http.Response('{}', 503);
            return data({
              'tourId': 1,
              'nextArtifactId': 11,
              'stops': [
                {'artifactId': 10, 'orderNo': 1, 'stopStatus': 'visited'},
                {'artifactId': 11, 'orderNo': 2, 'stopStatus': 'pending'},
              ],
            });
          }
          if (req.url.path.endsWith('/published')) {
            return data({...mapJson(), 'imageKey': null});
          }
          return data({});
        }),
      );
    },
  );
  testWidgets(
    'scan tour stops on the map and return to updated visit progress',
    (tester) async {
      await screenSize(tester, const Size(430, 1100));
      final scanned = <int>[];
      final visitIds = <int>[];
      final now = DateTime.now().toUtc().toIso8601String();
      await http.runWithClient(
        () async {
          await tester.pumpWidget(host(const VisitProgressScreen(visitId: 23)));
          await frames(tester);
          final open = find.text('Chỉ đường trên sơ đồ bảo tàng');
          await Scrollable.ensureVisible(tester.element(open), alignment: 0.5);
          await tester.pumpAndSettle();
          await tester.tap(open);
          await frames(tester);
          expect(find.text('➜ 1'), findsOneWidget);
          expect(find.text('2'), findsWidgets);
          for (final id in [10, 11]) {
            await tester.tap(
              find.byTooltip('Quét QR xác định vị trí đang đứng'),
            );
            await frames(tester);
            tester.widget<MobileScanner>(find.byType(MobileScanner)).onDetect!(
              BarcodeCapture(barcodes: [Barcode(rawValue: 'qr-$id')]),
            );
            await frames(tester);
            expect(scanned.lastOrNull, id);
            expect(find.text('✓ ${scanned.length}'), findsOneWidget);
            if (id == 10) expect(find.text('➜ 2'), findsOneWidget);
          }
          expect(scanned, [10, 11]);
          expect(visitIds, [23, 23]);
          expect(find.text('2/2 · Đã xem hết các trạm'), findsOneWidget);
          await tester.tap(find.byType(BackButtonIcon));
          await frames(tester);
          expect(find.text('Tiến độ: 2 / 2 hiện vật'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
        () => MockClient((req) async {
          final path = req.url.path;
          if (path.endsWith('/visits/23')) {
            return data({'id': 23, 'museumId': 7, 'status': 'InProgress'});
          }
          if (path.endsWith('/visits/23/progress')) {
            return data({
              'personalizedTourId': 'fixture',
              'nextArtifactId': [
                10,
                11,
              ].where((id) => !scanned.contains(id)).firstOrNull,
              'stops': [
                for (final id in [10, 11])
                  {
                    'artifactId': id,
                    'orderNo': id - 9,
                    'artifactName': 'Trạm $id',
                    'stopStatus': scanned.contains(id) ? 'visited' : 'pending',
                    'lastVisitedAt': scanned.contains(id) ? now : null,
                  },
              ],
            });
          }
          if (path.endsWith('/visitor-directory')) return data(directory());
          if (path.endsWith('/published')) {
            return data({...mapJson(), 'imageKey': null});
          }
          if (path.contains('/artifacts/scan/')) {
            return data({'museumId': 7, 'id': int.parse(path.split('-').last)});
          }
          if (path.endsWith('/recognitions/qr')) {
            final body = jsonDecode(req.body);
            visitIds.add(body['visitId'] as int);
            scanned.add(int.parse(body['qrCode'].split('-').last));
            return data({'recognizedAt': now});
          }
          if (path.endsWith('/presence') && scanned.isNotEmpty) {
            return data({
              'mapId': 5,
              'artifactId': scanned.last,
              'confirmedAt': now,
              'nodeId': scanned.last == 10 ? nodeA : nodeB,
              'isFresh': true,
            });
          }
          if (path.endsWith('/route')) {
            return data({
              'revision': 3,
              'route': {
                'nodeIds': [nodeA, nodeB],
              },
            });
          }
          return data({});
        }),
      );
    },
  );
}
