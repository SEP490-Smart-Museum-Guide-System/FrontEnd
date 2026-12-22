import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/indoor_map.dart';
import '../../services/backend_api.dart';
import '../../core/localization/app_localizations.dart';

const densityColors = {
  'none': Color(0xff64748b),
  'low': Color(0xff087757),
  'medium': Color(0xffffcf52),
  'high': Color(0xffbd3037),
};
String densityLabel(String level, bool en) => switch (level) {
  'low' => en ? 'Low' : 'Ít',
  'medium' => en ? 'Moderate' : 'Vừa',
  'high' => en ? 'Busy' : 'Đông',
  _ => en ? 'No signals' : 'Chưa có tín hiệu',
};

Future<Map<int, String>> readDensity(
  int museumId, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final data = await BackendApi.request(
    'museums/$museumId/density',
    timeout: timeout,
  );
  return {
    for (final row in data['rooms'] as List)
      row['galleryId'] as int: row['level'] as String,
  };
}

class RoomDensityLayer extends StatefulWidget {
  const RoomDensityLayer({super.key, required this.map});
  final PublishedIndoorMap map;

  @override
  State<RoomDensityLayer> createState() => _RoomDensityLayerState();
}

class _RoomDensityLayerState extends State<RoomDensityLayer>
    with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
    value: .5,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncPulse();
  }

  void syncPulse() {
    final motion = !MediaQuery.disableAnimationsOf(context);
    if (motion &&
        widget.map.rooms.any((room) {
          final level = levels?[room.galleryId];
          return level != 'none' && densityColors.containsKey(level);
        })) {
      if (!pulse.isAnimating) pulse.repeat(reverse: true);
    } else {
      pulse.value = .5;
    }
  }

  Timer? timer;
  Map<int, String>? levels;
  bool failed = false;
  int request = 0;

  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    pulse.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final ticket = ++request;
    try {
      final data = await readDensity(widget.map.museumId);
      if (!mounted || request != ticket) return;
      setState(() {
        levels = data;
        failed = false;
      });
    } catch (_) {
      if (mounted && request == ticket) {
        setState(() {
          failed = true;
          levels = null;
        });
      }
    }
    if (mounted && request == ticket) syncPulse();
  }

  @override
  Widget build(BuildContext context) {
    final en = AppLocalizations.current.isEn;
    final map = widget.map;
    if (levels == null) {
      return IgnorePointer(
        child: Center(
          child: Material(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                failed
                    ? (en
                          ? 'Density unavailable. Retrying…'
                          : 'Chưa tải được mật độ. Đang thử lại…')
                    : (en ? 'Loading estimates…' : 'Đang tải ước tính…'),
              ),
            ),
          ),
        ),
      );
    }
    return IgnorePointer(
      child: Semantics(
        label: [
          for (final room in map.rooms)
            if (levels!.containsKey(room.galleryId))
              '${room.name}, ${densityLabel(levels![room.galleryId]!, en)}',
        ].join('. '),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: RoomDensityPainter(
              map.rooms.where((r) => !map.closedGalleryIds.contains(r.galleryId)).toList(),
              levels!, pulse,
            ),
          ),
        ),
      ),
    );
  }
}

class RoomDensityPainter extends CustomPainter {
  RoomDensityPainter(this.rooms, this.levels, this.pulse)
    : super(repaint: pulse);
  final Animation<double> pulse;
  int get activeAlpha =>
      40 + (72 * Curves.easeInOut.transform(pulse.value)).round();
  final List<IndoorRoom> rooms;
  final Map<int, String> levels;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    for (final room in rooms) {
      final level = levels[room.galleryId];
      final color = densityColors[level];
      if (color == null) continue;
      final path = Path()
        ..addPolygon([
          for (final point in room.points)
            Offset(point.dx * size.width, point.dy * size.height),
        ], true);
      fill.color = color.withAlpha(level == 'none' ? 30 : activeAlpha);
      canvas.drawPath(path, fill);
    }
  }

  @override
  bool shouldRepaint(RoomDensityPainter old) =>
      rooms != old.rooms || levels != old.levels;
}
