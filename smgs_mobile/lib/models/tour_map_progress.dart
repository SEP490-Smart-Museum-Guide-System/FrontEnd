class TourMapStop {
  TourMapStop(Map stop)
    : artifactId = stop['artifactId'] as int,
      order = stop['orderNo'] as int,
      name = stop['artifactName']?.toString() ?? '#${stop['artifactId']}',
      visited =
          stop['stopStatus'] == 'visited' ||
          (stop['stopStatus'] == null && stop['lastVisitedAt'] != null),
      unavailable =
          stop['stopStatus'] == 'exempted' ||
          stop['stopStatus'] == 'unavailable' ||
          stop['isAvailable'] == false;

  final int artifactId, order;
  final String name;
  final bool visited, unavailable;
}

class TourMapProgress {
  TourMapProgress(Map progress)
    : stops = [
        for (final stop
            in (progress['stops'] as List? ?? const []).whereType<Map>())
          TourMapStop(stop),
      ]..sort((a, b) => a.order.compareTo(b.order)),
      nextId = progress['nextArtifactId'] as int?;

  final List<TourMapStop> stops;
  final int? nextId;
  late final byId = {for (final stop in stops) stop.artifactId: stop};
  TourMapStop? get next => byId[nextId];
  int get visited => stops.where((s) => s.visited).length;
  int get total => stops.where((s) => s.visited || !s.unavailable).length;
}
