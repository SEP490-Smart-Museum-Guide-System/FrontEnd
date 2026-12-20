import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:smgs_mobile/screens/museum/room_density_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smgs_mobile/screens/museum/visitor_indoor_map_screen.dart';
import 'visitor_directory_test.dart' show data, frames, mapJson;
import 'widget_test.dart' show host;

void main() {
  testWidgets('visitor density is opt-in, refreshes and stops when hidden', (
    tester,
  ) async {
    var reads = 0;
    await http.runWithClient(
      () async {
        await tester.pumpWidget(host(const VisitorIndoorMapScreen(mapId: 5)));
        await frames(tester);
        expect(reads, 0);
        final toggle = find.byTooltip('Mật độ khách');
        await tester.tap(toggle);
        await frames(tester);
        expect(find.textContaining('ước tính'), findsOneWidget);
        final layer = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is RoomDensityPainter,
        );
        RoomDensityPainter painter() =>
            tester.widget<CustomPaint>(layer).painter! as RoomDensityPainter;
        expect(find.text('17'), findsNothing);
        expect(painter().levels[3], 'high');
        final samples = <int>[];
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 130));
          samples.add(painter().activeAlpha);
        }
        expect(samples, contains(lessThanOrEqualTo(44)));
        expect(samples, contains(greaterThanOrEqualTo(108)));
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));
        expect(painter().activeAlpha, 76);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await tester.pump();
        await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          painter().paint(Canvas(recorder), const Size(100, 50));
          final picture = recorder.endRecording();
          final image = await picture.toImage(100, 50);
          final bytes = (await image.toByteData())!;
          int alpha(int x, int y) => bytes.getUint8((100 * y + x) * 4 + 3);
          expect(alpha(75, 25), inInclusiveRange(1, 127));
          expect(alpha(25, 25), 0);
          image.dispose();
          picture.dispose();
        });
        await tester.pump(const Duration(seconds: 15));
        await frames(tester);
        expect(find.text('0'), findsNothing);
        expect(painter().levels[3], 'none');
        expect(painter().activeAlpha, 76);
        await tester.tap(toggle);
        await frames(tester);
        await tester.pump(const Duration(seconds: 16));
        expect(reads, 2);
        expect(layer, findsNothing);
      },
      () => MockClient((req) async {
        if (req.url.path.endsWith('/published')) {
          return data({
            ...mapJson(),
            'imageKey': null,
            'roomZones': [
              {
                'galleryId': 3,
                'roomNumber': 1,
                'points': [
                  {'x': 0, 'y': 0},
                  {'x': 1, 'y': 0},
                  {'x': 1, 'y': 1},
                ],
              },
            ],
          });
        }
        if (req.url.path.endsWith('/density')) {
          reads++;
          return data({
            'rooms': [
              {
                'galleryId': 3,
                'count': reads == 1 ? 17 : 0,
                'level': reads == 1 ? 'high' : 'none',
              },
            ],
          });
        }
        return data({});
      }),
    );
  });
}
