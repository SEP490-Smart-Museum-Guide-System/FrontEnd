import 'indoor_map_ui.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/localization/app_localizations.dart';
import '../../models/indoor_map.dart';
import '../../services/backend_api.dart';
import 'crowd_routing.dart';

class MaintenanceTimesSheet extends StatefulWidget {
  const MaintenanceTimesSheet({
    super.key,
    required this.map,
    required this.galleries,
    this.galleryId,
  });

  final PublishedIndoorMap map;
  final List<Map> galleries;
  final int? galleryId;

  @override
  State<MaintenanceTimesSheet> createState() => _MaintenanceTimesSheetState();
}

class _MaintenanceTimesSheetState extends State<MaintenanceTimesSheet> {
  Timer? _timer;
  List<Map>? _rooms;
  bool _failed = false;
  DateTime _now = DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    _timer?.cancel();
    try {
      final result = await BackendApi.request(
        'museums/${widget.map.museumId}/density/closed-galleries',
        timeout: const Duration(seconds: 5),
      );
      if (!mounted) return;
      final rooms = (result['closures'] as List)
          .whereType<Map>()
          .where(
            (row) =>
                widget.galleryId == null ||
                row['galleryId'] == widget.galleryId,
          )
          .toList();
      setState(() {
        _rooms = rooms;
        _failed = false;
        _now = DateTime.tryParse(result['now'] ?? '') ?? DateTime.now().toUtc();
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
    if (mounted) _timer = Timer(const Duration(seconds: 30), _refresh);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _estimate(Map row, bool en) {
    final end = DateTime.tryParse(row['expectedEnd'] ?? '');
    if (end == null) {
      return en ? 'No estimate yet' : 'Chưa có giờ hoàn thành dự kiến';
    }
    final local = end.toUtc().add(const Duration(hours: 7));
    String two(int value) => value.toString().padLeft(2, '0');
    final time =
        '${two(local.hour)}:${two(local.minute)} · ${two(local.day)}/${two(local.month)}/${local.year}';
    if (!end.isAfter(_now)) {
      return en
          ? 'Past the estimate ($time). Still closed.'
          : 'Đã quá giờ dự kiến ($time). Phòng vẫn đang bảo trì.';
    }
    return en
        ? 'Estimated completion at $time'
        : 'Dự kiến hoàn thành lúc $time';
  }

  @override
  Widget build(BuildContext context) {
    final en = AppLocalizations.current.isEn;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        children: [
          MapSheetTitle(en ? 'Room maintenance' : 'Phòng đang bảo trì'),
          if (_failed)
            TextButton(
              onPressed: _refresh,
              child: Text(
                en
                    ? 'Cannot load estimates. Retry'
                    : 'Chưa tải được giờ dự kiến. Thử lại',
              ),
            )
          else if (_rooms == null)
            const LinearProgressIndicator()
          else if (_rooms!.isEmpty)
            Text(
              en
                  ? 'Maintenance complete. The room is open.'
                  : 'Đã hoàn tất bảo trì. Phòng đã mở lại.',
            )
          else ...[
            for (final row in _rooms!)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xffffedcf),
                  child: Icon(Icons.build_outlined, color: mapAmber, size: 20),
                ),
                title: Text(
                  CrowdRouting.roomLabel(
                    widget.map,
                    [
                      ...widget.galleries,
                      {'id': row['galleryId'], 'name': row['name']},
                    ],
                    row['galleryId'],
                    en,
                  ),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _estimate(row, en),
                    style: const TextStyle(
                      color: mapAmber,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            Text(
              en
                  ? 'Vietnam time (UTC+7). Please wait for reopening confirmation.'
                  : 'Giờ Việt Nam (UTC+7). Chỉ vào phòng khi có thông báo mở lại.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
