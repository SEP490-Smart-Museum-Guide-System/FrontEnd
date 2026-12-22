import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../models/indoor_map.dart';
import '../../models/tour_map_progress.dart';
import '../../services/backend_api.dart';
import 'room_density_layer.dart';

typedef RoomOption = ({
  PublishedIndoorMap plan,
  int gallery,
  IndoorMarker marker,
  String name,
  String level,
  double distance,
});

enum CrowdAction { wait, proceed }

class CrowdRouting {
  final PublishedIndoorMap map;
  final List<Map> artifacts;
  final List<Map> galleries;
  final bool en;
  final TourMapProgress? tour;
  final visited = <int>{};
  final incoming = <int, int>{};
  final actual = <int, String>{};
  final counts = <int, int>{};
  final thresholds = <int, int>{};

  String estimate(int id) {
    final count = counts[id];
    if (count == null || count == 0) return '';
    final pending = incoming[id] ?? 0;
    return [
      en ? 'About $count visitors' : 'Khoảng $count khách',
      if (pending > 0) en ? '$pending on the way' : '$pending đang đến',
    ].join(' · ');
  }

  double? load(int id) {
    final limit = thresholds[id];
    if (limit == null || limit <= 0 || (counts[id] ?? 0) == 0) return null;
    return (counts[id]! + (incoming[id] ?? 0)) / limit;
  }

  List<RoomOption> shortlist(int target, List<RoomOption> reachable) {
    final normal = reachable.where((o) => o.level != 'high').toList();
    if (normal.isNotEmpty) return normal.take(2).toList();
    final original = load(target);
    if (tour == null || original == null) return [];
    final alternatives = reachable.where((o) {
      final ratio = load(o.gallery);
      return ratio != null && original - ratio >= 0.20 - 1e-9;
    }).toList()..sort((a, b) => load(a.gallery)!.compareTo(load(b.gallery)!));
    return alternatives.take(2).toList();
  }

  CrowdRouting(this.map, this.artifacts, this.galleries, this.en, {this.tour});

  Future<Map<int, String>> forecast(int? visitId) async {
    final path = 'museums/${map.museumId}/density?routing=true';
    final data = await BackendApi.request(
      visitId == null ? path : '$path&visitId=$visitId',
      timeout: const Duration(seconds: 3),
    );
    final levels = <int, String>{};
    for (final row in data['rooms'] as List) {
      final id = row['galleryId'] as int;
      if (row['count'] is int) counts[id] = row['count'];
      if (row['high'] is int) thresholds[id] = row['high'];
      actual[id] = row['level'] as String;
      levels[id] = row['projectedLevel'] as String? ?? actual[id]!;
      incoming[id] = row['incoming'] as int? ?? 0;
      if (row['visited'] == true) visited.add(id);
    }
    return levels;
  }

  late final zones = {
    for (final room in map.rooms)
      room.galleryId: Path()..addPolygon(room.points, true),
  };

  int? gallery(IndoorMarker? marker) {
    if (marker == null) return null;
    final id =
        marker.galleryId ??
        (marker.artifactId == null
            ? null
            : artifacts
                      .where((a) => a['id'] == marker.artifactId)
                      .firstOrNull?['galleryId']
                  as int?);
    return id ??
        zones.entries
            .where((z) => z.value.contains(Offset(marker.x, marker.y)))
            .firstOrNull
            ?.key;
  }

  static String roomLabel(
    PublishedIndoorMap plan,
    List<Map> galleries,
    int id,
    bool en,
  ) {
    final room = plan.rooms.where((r) => r.galleryId == id).firstOrNull;
    final directoryName = galleries
        .where((g) => g['id'] == id)
        .firstOrNull?['name'];
    final label = directoryName is String && directoryName.trim().isNotEmpty
        ? directoryName.trim()
        : room?.name.trim() ?? '';
    final prefix = en ? 'Room' : 'Phòng';
    if (room?.number == null) return label.isEmpty ? prefix : label;
    final ref = '$prefix ${room!.number}';
    if (label.isEmpty || label == ref || label.startsWith('$ref:')) {
      return label.isEmpty ? ref : label;
    }
    return '$ref: $label';
  }

  String name(int id) => roomLabel(map, galleries, id, en);

  // A nearby corridor is a waypoint, not a verified room entrance.
  IndoorMarker? waypoint(IndoorRoom room) {
    final id = room.galleryId;
    final zone = zones[id]!;
    IndoorNode? best;
    // Maximum distance to the polygon in normalized map coordinates.
    var gap = 0.04;
    for (final n in map.nodes.where((n) => n.type == 'corridor')) {
      final p = Offset(n.x, n.y);
      if (zone.contains(p)) {
        best = n;
        gap = 0;
        break;
      }
      if (zones.values.any((other) => other.contains(p))) continue;
      for (var i = 0; i < room.points.length; i++) {
        final a = room.points[i],
            d = room.points[(i + 1) % room.points.length] - a;
        if (d.distanceSquared == 0) continue;
        final t = (((p - a).dx * d.dx + (p - a).dy * d.dy) / d.distanceSquared)
            .clamp(0.0, 1.0);
        final distance = (p - a - d * t).distance;
        if (distance < gap) {
          gap = distance;
          best = n;
        }
      }
    }
    if (best == null) return null;
    return IndoorMarker(
      id: 'corridor-$id-${best.id}',
      nodeId: best.id,
      galleryId: id,
      type: 'corridor',
      label: gap == 0
          ? name(id)
          : en
          ? 'Corridor near ${name(id)}'
          : 'Hành lang gần ${name(id)}',
      x: best.x,
      y: best.y,
    );
  }

  List<RoomOption> options(
    Map<int, String> levels,
    int? current,
    String? start,
    bool accessible, {
    int? busyTarget,
  }) {
    final nodes = {
      for (final n in map.nodes)
        n.id: Offset(n.x * map.imageWidth, n.y * map.imageHeight),
    };
    final best = <int, RoomOption>{};
    final markers = map.markers.where((m) {
      final stop = tour?.byId[m.artifactId];
      return m.isActive &&
          !m.underMaintenance &&
          m.isDestination &&
          nodes.containsKey(m.nodeId) &&
          (tour == null ||
              (stop != null && !stop.visited && !stop.unavailable));
    }).toList();
    final anchored = markers.map(gallery).toSet()
      ..addAll(map.markers.where((m) => m.underMaintenance).map(gallery));
    for (final room in map.rooms) {
      if (tour == null &&
          !map.closedGalleryIds.contains(room.galleryId) &&
          !anchored.contains(room.galleryId) &&
          !accessible &&
          ['low', 'medium'].contains(levels[room.galleryId])) {
        final point = waypoint(room);
        if (point != null) markers.add(point);
      }
    }
    for (final marker in markers) {
      final id = gallery(marker);
      final level = levels[id];
      if (id == null ||
          map.closedGalleryIds.contains(id) ||
          id == busyTarget ||
          (id == current && tour == null) ||
          (level != 'low' &&
              level != 'medium' &&
              !(tour != null && busyTarget != null && level == 'high')) ||
          marker.nodeId == start) {
        continue;
      }
      var distance = 0.0;
      if (start != null) {
        final path = DijkstraRouter.findShortestPath(
          nodes: map.nodes,
          edges: map.edges,
          startNodeId: start,
          targetNodeId: marker.nodeId!,
          imageWidth: map.imageWidth,
          imageHeight: map.imageHeight,
          accessibleOnly: accessible,
        );
        if (path.isEmpty) continue;
        for (var i = 1; i < path.length; i++) {
          distance += (nodes[path[i]]! - nodes[path[i - 1]]!).distance;
        }
      }
      if (best[id] == null || best[id]!.distance > distance) {
        best[id] = (
          plan: map,
          gallery: id,
          marker: marker,
          name: name(id),
          level: level!,
          distance: distance,
        );
      }
    }
    return best.values.toList()..sort(compareOptions);
  }

  int compareOptions(RoomOption left, RoomOption right) {
    final a = left.gallery, b = right.gallery;
    const ranks = {'low': 0, 'medium': 1, 'high': 2};
    if (left.level != right.level) {
      return ranks[left.level]!.compareTo(ranks[right.level]!);
    }
    if (visited.contains(a) != visited.contains(b)) {
      return visited.contains(a) ? 1 : -1;
    }
    final diff = (incoming[a] ?? 0).compareTo(incoming[b] ?? 0);
    return diff != 0 ? diff : left.distance.compareTo(right.distance);
  }

  Future<Object?> choose(
    BuildContext context,
    IndoorMarker target,
    int id,
    List<RoomOption> options,
  ) {
    final number = map.rooms
        .where((r) => r.galleryId == id)
        .firstOrNull
        ?.number;
    final theme = Theme.of(context).textTheme;
    final busy = options.isNotEmpty && options.first.level == 'high';
    return showModalBottomSheet<Object>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name(id),
                style: theme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.circle, size: 12, color: densityColors['high']),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      actual[id] != 'high'
                          ? (en
                                ? 'Likely to get busy · Visitors on the way'
                                : 'Dự kiến đông · Có khách đang đến')
                          : en
                          ? 'Busy · Estimated over the last 10 minutes'
                          : 'Đang đông · Ước tính trong 10 phút qua',
                      style: theme.bodyMedium,
                    ),
                  ),
                ],
              ),
              if (estimate(id).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(estimate(id)),
                ),
              const SizedBox(height: 16),
              Text(
                busy
                    ? (en
                          ? 'Still busy, with lower relative crowding'
                          : 'Các phòng sau vẫn đông nhưng có mức quá tải thấp hơn')
                    : tour != null
                    ? options.isEmpty
                          ? (en
                                ? 'No suitable alternative stop right now'
                                : 'Hiện chưa có trạm khác phù hợp để ghé trước')
                          : (en
                                ? 'Visit another stop on your tour first'
                                : 'Ghé trạm khác trong tour trước')
                    : options.isEmpty
                    ? (en
                          ? 'No quieter route found on this floor.'
                          : 'Chưa tìm thấy tuyến đến phòng ít khách hơn trên tầng này.')
                    : (en
                          ? 'Visit a quieter room first'
                          : 'Ghé phòng ít khách hơn trước'),
                style: theme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              for (final option in options)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Material(
                    color: AppColors.antiqueIvory,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      title: Text(
                        option.name,
                        style: theme.titleMedium?.copyWith(
                          color: AppColors.deepBurgundy,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 12,
                            color: densityColors[option.level],
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              [
                                densityLabel(option.level, en),
                                if (estimate(option.gallery).isNotEmpty)
                                  estimate(option.gallery),
                                if (option.plan.id != map.id) option.plan.name,
                                if (tour != null)
                                  '${en ? "Stop" : "Trạm"} ${tour!.byId[option.marker.artifactId]!.order} · ${option.marker.label}'
                                else if (option.marker.type == 'corridor' &&
                                    option.marker.label != option.name)
                                  en
                                      ? 'Route to nearby corridor'
                                      : 'Chỉ đường tới hành lang gần phòng'
                                else
                                  en ? 'Get directions' : 'Chỉ đường',
                              ].join(' · '),
                              style: theme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.deepBurgundy,
                      ),
                      onTap: () => Navigator.pop(sheet, option),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (tour != null)
                TextButton.icon(
                  icon: const Icon(Icons.notifications_none),
                  onPressed: () => Navigator.pop(sheet, CrowdAction.wait),
                  label: Text(
                    en
                        ? 'Notify me when quieter'
                        : 'Chờ thông báo khi bớt đông',
                  ),
                ),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheet, CrowdAction.proceed),
                child: Text(
                  number == null
                      ? (en ? 'Continue anyway' : 'Vẫn tiếp tục')
                      : en
                      ? 'Continue to room $number'
                      : 'Vẫn đến phòng $number',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
