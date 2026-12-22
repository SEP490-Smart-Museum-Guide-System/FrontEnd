import 'package:flutter/material.dart';

import '../../core/localization/app_localizations.dart';
import '../../widgets/backend_panel.dart';
import '../../services/backend_api.dart';
import '../../services/visitor_experience_api.dart';
import '../../services/museum_presence_api.dart';
import 'visitor_indoor_map_screen.dart';

class VisitorDirectoryScreen extends StatefulWidget {
  const VisitorDirectoryScreen({
    super.key,
    required this.museumId,
    this.museumName = 'Bảo tàng',
    this.initialArtifactId,
    this.initialMapId,
    this.visitId,
  });
  final int museumId;
  final String museumName;
  final int? initialArtifactId, initialMapId, visitId;
  @override
  State<VisitorDirectoryScreen> createState() => _VisitorDirectoryScreenState();
}

class _VisitorDirectoryScreenState extends State<VisitorDirectoryScreen> {
  int? get _visitId {
    if (widget.visitId != null) return widget.visitId;
    final active = VisitorSession.activeVisit;
    if (active == null ||
        active['museumId'] != widget.museumId ||
        active['status'] != 'InProgress') {
      return null;
    }
    return (active['id'] as num?)?.toInt();
  }

  Future<dynamic> _loadDirectory() async {
    final directory = Map<String, dynamic>.from(
      await BackendApi.request('museums/${widget.museumId}/visitor-directory'),
    );
    final rooms = (directory['galleries'] as List).cast<Map>();
    final maps =
        (directory['maps'] as List).map((m) {
          final room = rooms
              .where((r) => r['floorId'] == m['floorId'])
              .firstOrNull;
          return <String, dynamic>{
            ...Map<String, dynamic>.from(m),
            'buildingName': m['buildingName'] ?? room?['buildingName'],
            'floorName': m['floorName'] ?? room?['floorName'],
            'levelNo': m['levelNo'] ?? room?['levelNo'],
          };
        }).toList()..sort((a, b) {
          final building = (a['buildingName'] ?? '').toString().compareTo(
            (b['buildingName'] ?? '').toString(),
          );
          return building != 0
              ? building
              : ((a['levelNo'] as int?) ?? 999).compareTo(
                  (b['levelNo'] as int?) ?? 999,
                );
        });
    directory['maps'] = maps;
    if (maps.isEmpty) return directory;
    final target = (directory['artifacts'] as List)
        .where((a) => a['id'] == widget.initialArtifactId)
        .firstOrNull;
    dynamic preferred =
        widget.initialMapId ?? (target?['maps'] as List?)?.firstOrNull?['id'];
    if (preferred == null) {
      try {
        final presence = await MuseumPresenceApi.current(
          widget.museumId,
          visitId: _visitId,
        );
        preferred =
            presence['mapId'] ??
            maps
                .where((m) => m['floorId'] == presence['floorId'])
                .firstOrNull?['id'];
      } catch (_) {
        /* Location is optional for browsing. */
      }
    }
    directory['initialMap'] =
        maps.where((m) => m['id'] == preferred).firstOrNull ?? maps.first;
    return directory;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: Colors.white,
      body: BackendPanel(
        resourceKey: 'directory:${widget.museumId}:${l10n.locale.languageCode}',
        load: _loadDirectory,
        builder: (raw, reload) {
          final directory = Map<String, dynamic>.from(raw);
          final map = directory['initialMap'];
          if (map == null) {
            return Scaffold(
              backgroundColor: Colors.white,
              appBar: AppBar(
                backgroundColor: Colors.white,
                elevation: 0,
                surfaceTintColor: Colors.transparent,
                title: Text(l10n.isEn ? 'Museum Floor Plan' : 'Sơ đồ bảo tàng'),
              ),
              body: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.map_outlined,
                        size: 48,
                        color: Color(0xff76372c),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.museumName,
                        style: Theme.of(context).textTheme.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.isEn
                            ? 'The museum has not published a floor plan yet.'
                            : 'Bảo tàng chưa xuất bản sơ đồ.',
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: reload,
                        icon: const Icon(Icons.refresh),
                        label: Text(l10n.retry),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return VisitorIndoorMapScreen(
            mapId: map['id'],
            directory: directory,
            museumName: directory['museumName'] ?? widget.museumName,
            visitId: _visitId,
            targetArtifactId: widget.initialArtifactId,
          );
        },
      ),
    );
  }
}
