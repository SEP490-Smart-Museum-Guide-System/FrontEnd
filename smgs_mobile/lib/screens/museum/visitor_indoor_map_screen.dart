import 'indoor_map_ui.dart';
import 'room_density_layer.dart';
import 'crowd_routing.dart';
import 'maintenance_times_sheet.dart';
import '../../services/backend_api.dart';
import '../../widgets/earned_badges.dart';
import '../../services/visitor_experience_api.dart';
import '../../services/artifact_scan_service.dart';
import 'dart:typed_data';
import 'dart:async';
import '../../services/museum_presence_api.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/localization/app_localizations.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../models/indoor_map.dart';
import '../../models/notification_item.dart';
import '../../models/tour_map_progress.dart';
import '../../models/artifact.dart';
import '../../services/discovery_api_service.dart';
import '../../services/notification_controller.dart';
import '../../widgets/artifact_photo.dart';
import '../../services/indoor_map_api_service.dart';
import '../../widgets/museum_ui.dart';

class VisitorIndoorMapScreen extends StatefulWidget {
  const VisitorIndoorMapScreen({
    super.key,
    required this.mapId,
    this.museumName = 'Bảo tàng',
    this.visitId,
    this.directory,
    this.targetArtifactId,
  });

  final Map<String, dynamic>? directory;
  final dynamic mapId;
  final String museumName;
  final int? visitId;
  final int? targetArtifactId;

  @override
  State<VisitorIndoorMapScreen> createState() => _VisitorIndoorMapScreenState();
}

class _VisitorIndoorMapScreenState extends State<VisitorIndoorMapScreen> {
  final TransformationController _transformController =
      TransformationController();

  late dynamic _currentMapId;
  PublishedIndoorMap? _map;
  Uint8List? _imageBytes;
  bool _isLoading = true;
  String? _errorMessage;
  String? _routeError;
  int _routeRequest = 0;
  int _mapRequest = 0;
  ScanRequest? _scanRequest;
  DateTime? _confirmedAt;
  DateTime? _locationScanAt;
  Map<String, dynamic>? _lastPosition;
  bool _density = false;
  int _densityVersion = 0;
  Timer? _returnTimer;
  ({IndoorMarker target, int gallery, PublishedIndoorMap plan})? _savedStop;
  bool _canReturn = false;
  bool _waiting = false;
  String _returnEstimate = '';
  bool _checkingCrowd = false;
  final _visitedRooms = <int>{};
  String? _intentPath;

  void _releaseIntent() {
    final path = _intentPath;
    _intentPath = null;
    if (path != null) unawaited(_cancelIntent(path));
  }

  Future<void> _cancelIntent(String path) async {
    try {
      await BackendApi.request(
        path,
        method: 'DELETE',
        timeout: const Duration(seconds: 3),
      );
    } catch (_) {
      // The server expires disconnected visitors automatically.
    }
  }

  ({int id, DateTime time})? _confirmedRoom;
  bool _manualStart = false;
  Timer? _positionTimer;
  StreamSubscription<NotificationItem>? _notifSub;

  // Navigation state
  String? _fromNodeId;
  IndoorMarker? _startMarker;

  IndoorMarker? _selectedDestination;
  TourMapProgress? _tour;
  bool _tourOnly = false;

  bool _includeArtifact(int? id) =>
      !_tourOnly || _tour == null || _tour!.byId.containsKey(id);

  String get _maintenanceLabel =>
      AppLocalizations.current.isEn ? 'Under maintenance' : 'Đang bảo trì';

  bool _blocked(IndoorMarker marker) =>
      marker.underMaintenance ||
      _tour?.byId[marker.artifactId]?.unavailable == true;

  bool _visibleMarker(IndoorMarker marker) =>
      marker.isActive &&
      (marker.type != 'artifact' || _includeArtifact(marker.artifactId));

  void _toggleTourFilter() {
    setState(() => _tourOnly = !_tourOnly);
    final destination = _journeyDestination ?? _selectedDestination;
    if (destination != null && !_visibleMarker(destination)) {
      _selectNextStop();
    }
  }

  bool _tourLoadFailed = false;
  int _progressRequest = 0;

  Future<void> _refreshTour() async {
    final id = widget.visitId;
    if (id == null) return;
    final request = ++_progressRequest;
    try {
      final data = await VisitorExperienceApi.progress(id);
      if (!mounted || request != _progressRequest) return;
      final hasTour =
          data['tourId'] != null ||
          data['tourVersionId'] != null ||
          data['personalizedTourId'] != null;
      setState(() {
        _tour = hasTour ? TourMapProgress(data) : null;
        _tourLoadFailed = false;
      });
    } catch (_) {
      if (mounted && request == _progressRequest) {
        setState(() {
          _tour = null;
          _tourLoadFailed = true;
        });
      }
    }
  }

  int? _mapForStop(int? id) {
    if (id == null) return null;
    final artifact = _rows('artifacts').where((a) => a['id'] == id).firstOrNull;
    final maps = (artifact?['maps'] as List? ?? []).whereType<Map>();
    return (maps.where((m) => m['id'] == _currentMapId).firstOrNull ??
            maps.firstOrNull)?['id']
        as int?;
  }

  bool _checkingClosures = false;
  Future<void> _checkClosures() async {
    final map = _map;
    if (_checkingClosures || map == null || _isLoading || _showQrScanner) {
      return;
    }
    _checkingClosures = true;
    try {
      final result = await BackendApi.request(
        'museums/${map.museumId}/density/closed-galleries',
        timeout: const Duration(seconds: 5),
      );
      if (!mounted || map != _map || result['closedGalleryIds'] is! List) {
        return;
      }
      final closed = (result['closedGalleryIds'] as List)
          .whereType<int>()
          .toSet();
      final added = closed.difference(map.closedGalleryIds);
      final opened = map.closedGalleryIds.difference(closed);
      if (added.isEmpty && opened.isEmpty) return;
      final en = AppLocalizations.current.isEn;
      final changes = [
        for (final id in {...added, ...opened})
          '${CrowdRouting.roomLabel(map, _rows('galleries'), id, en)} · ${added.contains(id)
              ? _maintenanceLabel
              : en
              ? "Reopened"
              : "Đã mở lại"}',
      ];
      _releaseIntent();
      _forgetStop();
      _journeyDestination = null;
      _journeyTargetMapId = null;
      _routeRequest++;
      setState(() {
        _routeSegments = [];
        _routeNodeIds = [];
        _selectedDestination = null;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(changes.join('\n'))));
      await _openMap();
    } catch (_) {
      // Retry on the next position refresh. Routing also validates the live map.
    } finally {
      _checkingClosures = false;
    }
  }

  Future<void> _openMap() async {
    await _refreshTour();
    if (!mounted) return;
    _currentMapId = _mapForStop(_tour?.nextId) ?? _currentMapId;
    await _loadPublishedMap();
  }

  Future<void> _handleRealtimeTourUpdate(NotificationItem item) async {
    if (widget.visitId == null) return;
    final hadRoute = _routeNodeIds.isNotEmpty || _routeSegments.isNotEmpty;
    final currentTarget = _journeyDestination ?? _selectedDestination;
    await _refreshTour();
    if (!mounted) return;
    final tour = _tour;
    if (tour == null) return;

    final savedArtifactId = _savedStop?.target.artifactId;
    if (savedArtifactId != null &&
        tour.byId[savedArtifactId]?.unavailable == true) {
      setState(_forgetStop);
    }

    final currentStop = currentTarget?.artifactId == null
        ? null
        : tour.byId[currentTarget!.artifactId];
    if (currentStop == null || !currentStop.unavailable) return;

    final en = AppLocalizations.current.isEn;
    final nextId = tour.nextId;
    if (nextId == null) {
      _releaseIntent();
      setState(() {
        _forgetStop();
        _routeRequest++;
        _routeSegments = [];
        _routeNodeIds = [];
        _routeError = null;
        _journeyDestination = null;
        _journeyTargetMapId = null;
        _selectedArtifact = null;
        _selectedDestination = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            en
                ? '"${currentStop.name}" is temporarily under maintenance. No remaining available stops on this route.'
                : 'Trạm "${currentStop.name}" vừa tạm bảo trì; không còn trạm khả dụng nào trong lộ trình.',
          ),
        ),
      );
      return;
    }

    final nextMapId = _mapForStop(nextId);
    if (nextMapId != null && nextMapId != _currentMapId) {
      await _switch(nextMapId);
      if (!mounted) return;
    }

    final nextMarker = _map?.markers
        .where((m) => m.isActive && m.isDestination && m.artifactId == nextId)
        .firstOrNull;
    if (nextMarker != null) {
      _selectDestination(nextMarker);
      _centerOnCoordinates(nextMarker.x, nextMarker.y);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            en
                ? '"${currentStop.name}" is under maintenance. Route updated to "${nextMarker.label}".'
                : 'Trạm "${currentStop.name}" vừa tạm bảo trì. Đã tự động chuyển lộ trình sang "${nextMarker.label}".',
          ),
        ),
      );
      if (hadRoute && (_fromNodeId != null || _lastPosition != null)) {
        await _recalculateRoute();
      }
      return;
    }

    _selectNextStop();
    final nextName = tour.byId[nextId]?.name ?? '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          en
              ? '"${currentStop.name}" is under maintenance. Moved to next stop${nextName.isEmpty ? '' : ': $nextName'}.'
              : 'Trạm "${currentStop.name}" vừa tạm bảo trì. Đã chuyển sang trạm tiếp theo${nextName.isEmpty ? '' : ': $nextName'}.',
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _routeSegments = [];
  int _segmentIndex = 0;
  int? _journeyTargetMapId;
  IndoorMarker? _journeyDestination;
  List<String> _routeNodeIds = [];
  final bool _accessibleOnly = false;

  // QR Camera modal
  bool _showQrScanner = false;
  bool _isProcessingScan = false;
  MobileScannerController? _scannerController;

  @override
  void initState() {
    super.initState();
    _currentMapId = widget.mapId;
    _transformController.addListener(_updateMapDetail);
    _openMap();
    _notifSub = NotificationController.instance.onNewNotification.listen((
      item,
    ) {
      if (!mounted) return;
      if ((item.type == 'GALLERY_CLOSED' || item.type == 'GALLERY_REOPENED') &&
          item.museumId == _map?.museumId) {
        unawaited(_checkClosures());
      }
      if (item.type == 'TOUR_ARTIFACT_MAINTENANCE' ||
          item.type == 'TOUR_WITHDRAWN') {
        unawaited(_handleRealtimeTourUpdate(item));
      }
    });
    _positionTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      unawaited(_checkClosures());
      setState(() {
        if (!_manualStart &&
            _confirmedAt != null &&
            DateTime.now().toUtc().difference(_confirmedAt!.toUtc()) >
                const Duration(minutes: 5)) {
          _routeNodeIds = [];
          _fromNodeId = null;
          _routeError = (AppLocalizations.current.isEn
              ? 'Your location is out of date. Scan a nearby QR code to resume navigation.'
              : 'Vị trí đã cũ. Hãy quét QR tại vị trí đang đứng để tiếp tục chỉ đường.');
        }
      });
    });
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    _releaseIntent();
    _returnTimer?.cancel();
    _positionTimer?.cancel();
    _transformController.dispose();

    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _loadPublishedMap({
    bool showSegment = false,
    Map<String, dynamic>? scannedPosition,
  }) async {
    final segment = showSegment ? _routeSegments[_segmentIndex] : null;
    final position = scannedPosition ?? (showSegment ? _lastPosition : null);
    final loadRequest = ++_mapRequest;
    _routeRequest++;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final mapData = await IndoorMapApiService.fetchPublishedMap(
        _currentMapId,
      );
      Uint8List? imgBytes;
      if (mapData.imageKey != null && mapData.imageKey!.isNotEmpty) {
        try {
          imgBytes = await IndoorMapApiService.fetchMapImageBytes(
            _currentMapId,
            mapData.imageKey!,
          );
        } catch (_) {
          throw FormatException(
            (AppLocalizations.current.isEn
                ? 'Could not load the floor plan image. Please try again.'
                : 'Chưa tải được ảnh sơ đồ. Vui lòng thử lại.'),
          );
        }
      }

      if (!mounted || loadRequest != _mapRequest) return;
      if (segment != null && segment['revision'] != mapData.revision) {
        _routeSegments = [];
        _journeyDestination = null;
        _journeyTargetMapId = null;
        throw FormatException(
          (AppLocalizations.current.isEn
              ? 'The floor plan has changed. Reload it and request directions again.'
              : 'Sơ đồ đã thay đổi. Hãy tải lại và tìm đường lại.'),
        );
      }
      setState(() {
        _selectedArtifact = null;
        _map = mapData;
        _imageBytes = imgBytes;
        _isLoading = false;
        _fromNodeId = null;
        _startMarker = null;

        _manualStart = false;
        _confirmedAt = null;
        _lastPosition = null;
        final targetId = _tourLoadFailed
            ? null
            : (_tour == null ? widget.targetArtifactId : _tour!.nextId);
        final targets = targetId == null
            ? <IndoorMarker>[]
            : mapData.markers
                  .where(
                    (m) =>
                        m.isActive &&
                        m.isDestination &&
                        m.artifactId == targetId,
                  )
                  .toList();
        _selectedDestination = showSegment
            ? null
            : _journeyTargetMapId == mapData.id
            ? mapData.markers
                      .where(
                        (m) => m.isActive && m.id == _journeyDestination?.id,
                      )
                      .firstOrNull ??
                  (_journeyDestination?.type == 'corridor' &&
                          _savedStop?.plan.revision == mapData.revision
                      ? _journeyDestination
                      : null)
            : (targets.length == 1 ? targets.single : null);
        if (!showSegment) _routeSegments = [];
        _routeNodeIds = [];
        _routeError = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && loadRequest == _mapRequest) _fitMap();
      });
      if (segment != null) {
        setState(() {
          _applyPosition(mapData, position);
          _routeNodeIds = (segment['nodeIds'] as List).cast<String>();
        });
        return;
      }
      try {
        final location =
            position ??
            await MuseumPresenceApi.current(
              mapData.museumId,
              visitId: widget.visitId,
              mapId: mapData.id,
            );
        if (!mounted || loadRequest != _mapRequest) return;
        setState(() => _applyPosition(mapData, location));
      } catch (e) {
        if (mounted && loadRequest == _mapRequest) {
          setState(() => _routeError = e.toString());
        }
      }
    } catch (e) {
      if (!mounted || loadRequest != _mapRequest) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _applyPosition(PublishedIndoorMap map, Map<String, dynamic>? location) {
    _confirmedAt = DateTime.tryParse(
      location?['confirmedAt']?.toString() ?? '',
    );
    _lastPosition = _confirmedAt == null ? null : location;
    if (_hasFreshPosition && location?['galleryId'] is int) {
      _visitedRooms.add(location!['galleryId'] as int);
    }
    if (!_hasFreshPosition || location?['mapId'] != map.id) return;
    _startMarker = map.markers
        .where(
          (marker) =>
              marker.isActive &&
              marker.id == location?['markerId']?.toString() &&
              marker.nodeId != null,
        )
        .firstOrNull;
    _fromNodeId = _startMarker?.nodeId;
  }

  bool get _hasFreshPosition {
    final confirmedAt = _confirmedAt;
    if (confirmedAt == null ||
        _lastPosition?['isFresh'] != true ||
        _lastPosition?['nodeId'] == null) {
      return false;
    }
    final age = DateTime.now().difference(confirmedAt);
    return !age.isNegative && age <= const Duration(minutes: 5);
  }

  bool get _hasLocationScan =>
      _hasFreshPosition &&
      (_lastPosition?['source'] == 'checkpoint_qr' ||
          _confirmedAt == _locationScanAt);
  Future<void> _startDirections() async {
    if (_selectedDestination case final target? when _blocked(target)) return;
    if (_manualStart || _hasLocationScan) return _recalculateRoute();
    if (!_hasFreshPosition) {
      _scan();
      return;
    }
    final en = AppLocalizations.current.isEn;
    final choice = await mapSheet<bool>(
      context,
      (sheet) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MapSheetTitle(
              en ? 'Where are you starting?' : 'Bạn xuất phát từ đâu?',
              note: en
                  ? 'If you have moved, scan a nearby code.'
                  : 'Nếu đã di chuyển, hãy quét mã gần bạn.',
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheet, true),
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(en ? 'Scan a new code' : 'Quét mã tại đây'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(sheet, false),
              child: Text(en ? 'Use last location' : 'Dùng vị trí gần nhất'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice) {
      _scan();
    } else {
      await _recalculateRoute();
    }
  }

  void _forgetStop() {
    _returnTimer?.cancel();
    _savedStop = null;
    _canReturn = false;
    _waiting = false;
    _returnEstimate = '';
  }

  // The published revision does not change when staff toggle maintenance.
  Future<PublishedIndoorMap?> _currentPins(PublishedIndoorMap plan) async {
    try {
      final fresh = await IndoorMapApiService.fetchPublishedMap(
        plan.id,
      ).timeout(const Duration(seconds: 4));
      if (fresh.id == plan.id &&
          fresh.museumId == plan.museumId &&
          fresh.revision == plan.revision) {
        return fresh;
      }
    } catch (_) {
      // Do not recommend an exhibit when availability cannot be verified.
    }
    return null;
  }

  bool _availableOn(PublishedIndoorMap? fresh, IndoorMarker marker) =>
      fresh != null &&
      !fresh.closedGalleryIds.contains(marker.galleryId) &&
      (marker.type == 'corridor' ||
          fresh.markers.any(
            (m) =>
                m.id == marker.id &&
                m.artifactId == marker.artifactId &&
                m.isActive &&
                m.isDestination &&
                !_blocked(m),
          ));

  void _watchStop(
    PublishedIndoorMap plan,
    IndoorMarker target,
    int gallery, {
    List<RoomOption>? waitingFor,
  }) {
    _forgetStop();
    _waiting = waitingFor != null;
    final original = (plan: plan, target: target, gallery: gallery);
    _savedStop = original;
    _returnTimer = Timer.periodic(const Duration(seconds: 15), (timer) async {
      final routing = CrowdRouting(
        plan,
        const [],
        const [],
        AppLocalizations.current.isEn,
      );
      Map<int, String> levels = {};
      try {
        levels = await routing.forecast(widget.visitId);
      } catch (_) {
        // An unavailable estimate is not evidence that the crowd cleared.
      }
      if (!mounted || !timer.isActive) return;
      final candidates = [
        original,
        for (final o in waitingFor ?? const <RoomOption>[])
          (plan: o.plan, target: o.marker, gallery: o.gallery),
      ];
      final eligible = candidates.where((c) {
        if (_blocked(c.target)) return false;
        final stop = _tour?.byId[c.target.artifactId];
        if (_tour != null &&
            (stop == null || stop.visited || stop.unavailable)) {
          return false;
        }
        return ['low', 'medium'].contains(levels[c.gallery]);
      });
      final checked = <int, PublishedIndoorMap?>{};
      ({IndoorMarker target, int gallery, PublishedIndoorMap plan})? ready;
      for (final candidate in eligible) {
        if (!checked.containsKey(candidate.plan.id)) {
          checked[candidate.plan.id] = await _currentPins(candidate.plan);
          if (!mounted || !timer.isActive) return;
        }
        if (_availableOn(checked[candidate.plan.id], candidate.target)) {
          ready = candidate;
          break;
        }
      }
      final estimate = ready == null ? '' : routing.estimate(ready.gallery);
      if (_canReturn != (ready != null) ||
          estimate != _returnEstimate ||
          ready != null && ready != _savedStop) {
        setState(() {
          _canReturn = ready != null;
          _savedStop = ready ?? original;
          _returnEstimate = estimate;
        });
      }
    });
  }

  Future<void> _resumeStop() async {
    final stop = _savedStop;
    if (stop == null) return;
    if (_currentMapId != stop.plan.id) await _switch(stop.plan.id);
    if (!mounted || _savedStop != stop || _errorMessage != null) return;
    final marker = _map?.markers
        .where(
          (m) =>
              m.id == stop.target.id &&
              m.isActive &&
              m.isDestination &&
              m.nodeId != null,
        )
        .firstOrNull;
    if (marker == null) {
      setState(_forgetStop);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.current.isEn
                ? 'Destination unavailable'
                : 'Điểm đến không còn khả dụng',
          ),
        ),
      );
      return;
    }
    _selectDestination(marker);
    _centerOnCoordinates(marker.x, marker.y);
    await _startDirections();
  }

  Future<void> _recalculateRoute({Set<int> unavailable = const {}}) async {
    final initialPlan = _map;
    final target = _selectedDestination;
    if (initialPlan == null || target == null || _blocked(target)) return;
    if (target.artifactId != null || target.galleryId != null) {
      final ticket = ++_routeRequest;
      final fresh = await _currentPins(initialPlan);
      if (!mounted ||
          ticket != _routeRequest ||
          _selectedDestination != target) {
        return;
      }
      if (fresh == null) {
        setState(
          () => _routeError = AppLocalizations.current.isEn
              ? 'Cannot verify the exhibit. Reload the map and try again.'
              : 'Chưa kiểm tra được trạng thái hiện vật. Hãy tải lại sơ đồ và thử lại.',
        );
        return;
      }
      if (!_availableOn(fresh, target)) {
        _releaseIntent();
        setState(() {
          _forgetStop();
          _map = fresh;
          _selectedDestination = fresh.markers
              .where((m) => m.id == target.id)
              .firstOrNull;
          _routeSegments = [];
          _routeNodeIds = [];
          _journeyDestination = null;
          _journeyTargetMapId = null;
          _routeError = null;
        });
        return;
      }
      setState(() => _map = fresh);
    }
    final plan = _map!;
    if (_tourLoadFailed ||
        _savedStop != null && _journeyDestination?.id == target.id) {
      return _drawRoute();
    }
    final routing = CrowdRouting(
      plan,
      _rows('artifacts'),
      _rows('galleries'),
      AppLocalizations.current.isEn,
      tour: _tour,
    );
    routing.visited.addAll(_visitedRooms);
    final id = routing.gallery(target);
    final manual = _confirmedRoom;
    final current =
        manual != null &&
            manual.time.isAfter(_confirmedAt ?? DateTime(0)) &&
            DateTime.now().difference(manual.time) < const Duration(minutes: 5)
        ? manual.id
        : _lastPosition?['galleryId'] as int? ?? routing.gallery(_startMarker);
    if (id == null || id == current) {
      _releaseIntent();
      return _drawRoute();
    }
    final ticket = ++_routeRequest;
    bool valid() =>
        mounted &&
        ticket == _routeRequest &&
        _map == plan &&
        _selectedDestination == target;
    Future<void> navigate(
      IndoorMarker destination, {
      RoomOption? option,
      Map<String, dynamic>? preview,
    }) async {
      if (_blocked(destination)) return;
      final detour = option != null;
      final room = option?.gallery ?? id;
      final path = 'museums/${plan.museumId}/density/intent';
      String? token;
      try {
        final extra = option?.level == 'high' ? '&originalGalleryId=$id' : '';
        final result = room == current
            ? <String, dynamic>{}
            : await BackendApi.request(
                '$path/$room?suggested=$detour$extra',
                method: 'POST',
                timeout: const Duration(seconds: 3),
              );
        token = result['token'] as String?;
        if (detour && result.containsKey('token') && token == null) {
          if (mounted && valid()) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  routing.en
                      ? '${option.name} is no longer a quieter option.'
                      : '${option.name} không còn phù hợp để ghé trước.',
                ),
              ),
            );
            await _recalculateRoute(unavailable: {...unavailable, room});
          }
          return;
        }
      } catch (_) {
        // Keep wayfinding available when the forecast service is offline.
      }
      if (!valid()) {
        if (token != null) await _cancelIntent('$path/$token');
        return;
      }
      if (detour) {
        if (option.plan.id != plan.id) {
          await _switch(option.plan.id);
          if (!mounted ||
              _map?.id != option.plan.id ||
              _map?.revision != option.plan.revision ||
              _errorMessage != null) {
            if (token != null) await _cancelIntent('$path/$token');
            return;
          }
        }
        _selectDestination(destination);
        _watchStop(plan, target, id);
      }
      _releaseIntent();
      if (token != null) _intentPath = '$path/$token';
      await _drawRoute(preview: _hasFreshPosition ? preview : null);
      if (mounted &&
          (_routeError != null || _errorMessage != null) &&
          _intentPath == (token == null ? null : '$path/$token')) {
        _releaseIntent();
        if (detour && _savedStop?.target == target) {
          final error = _routeError;
          if (_currentMapId != plan.id) await _switch(plan.id);
          if (!mounted || _map?.id != plan.id) return;
          _selectDestination(target);
          setState(() => _routeError = error);
        }
      }
    }

    setState(() => _checkingCrowd = true);
    try {
      Map<int, String> levels;
      try {
        levels = await routing.forecast(widget.visitId);
      } catch (_) {
        levels = {};
      }
      if (!valid()) return;
      if (levels[id] != 'high') return await navigate(target);
      levels.removeWhere((key, _) => unavailable.contains(key));
      final origin =
          _fromNodeId ??
          (_lastPosition?['mapId'] == plan.id
              ? (_lastPosition?['nodeId']?.toString())
              : null);
      final candidates = routing.options(
        levels,
        current,
        origin,
        _accessibleOnly,
        busyTarget: id,
      );
      final tour = _tour;
      if (tour != null) {
        final otherMaps =
            {
                for (final stop in tour.stops)
                  if (!stop.visited && !stop.unavailable)
                    _mapForStop(stop.artifactId),
              }
              ..remove(null)
              ..remove(plan.id);
        await Future.wait(
          otherMaps.whereType<int>().map((mapId) async {
            try {
              final floor = await IndoorMapApiService.fetchPublishedMap(
                mapId,
              ).timeout(const Duration(seconds: 3));
              if (!valid() || floor.museumId != plan.museumId) return;
              final other = CrowdRouting(
                floor,
                routing.artifacts,
                routing.galleries,
                routing.en,
                tour: tour,
              );
              final start = _lastPosition?['mapId'] == mapId
                  ? (_lastPosition?['nodeId']?.toString())
                  : null;
              candidates.addAll(
                other.options(
                  levels,
                  current,
                  start,
                  _accessibleOnly,
                  busyTarget: id,
                ),
              );
            } catch (_) {
              /* A missing floor cannot supply a verified route. */
            }
          }),
        );
        if (!valid()) return;
        candidates.sort(routing.compareOptions);
      }
      final reachable = <RoomOption>[];
      final previews = <IndoorMarker, Map<String, dynamic>>{};
      for (final option in candidates) {
        if (reachable.any((r) => r.gallery == option.gallery)) continue;
        if (origin == null || option.plan.id != plan.id) {
          // The server owns the connections between floors.
          try {
            final preview = await MuseumPresenceApi.route(
              plan.museumId,
              option.plan.id,
              visitId: widget.visitId,
              artifactId: option.marker.artifactId,
              targetNodeId: option.marker.nodeId,
              accessible: _accessibleOnly,
            ).timeout(const Duration(seconds: 3));
            if (!valid()) return;
            if ((preview['segments'] as List?)?.isNotEmpty != true &&
                (preview['route']?['nodeIds'] as List?)?.isNotEmpty != true) {
              continue;
            }
            previews[option.marker] = preview;
          } on TimeoutException {
            if (!valid()) return;
            continue;
          } catch (_) {
            if (!valid()) return;
            continue;
          }
        }
        reachable.add(option);
        if (tour == null && reachable.length == 2) break;
      }
      if (!mounted || !valid()) return;
      final selected = await routing.choose(
        context,
        target,
        id,
        routing.shortlist(id, reachable),
      );
      if (!valid() || selected == null) return;
      if (selected != CrowdAction.wait) {
        final chosen = selected is RoomOption ? selected.marker : target;
        final floor = selected is RoomOption ? selected.plan : plan;
        if (chosen.artifactId != null || chosen.galleryId != null) {
          final fresh = await _currentPins(floor);
          if (!mounted || !valid()) return;
          if (!_availableOn(fresh, chosen)) {
            if (fresh != null && fresh.id == plan.id) {
              setState(() {
                _map = fresh;
                _selectedDestination = fresh.markers
                    .where((m) => m.id == target.id)
                    .firstOrNull;
              });
            }
            final maintenance =
                fresh?.markers.any(
                  (m) => m.id == chosen.id && m.underMaintenance,
                ) ==
                true;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  maintenance
                      ? '${chosen.label} · $_maintenanceLabel'
                      : routing.en
                      ? 'Destination unavailable. Please choose another exhibit.'
                      : 'Điểm đến không còn khả dụng. Vui lòng chọn hiện vật khác.',
                ),
              ),
            );
            return;
          }
        }
      }
      if (selected == CrowdAction.wait) {
        _releaseIntent();
        setState(() {
          _routeNodeIds = [];
          _routeSegments = [];
          _watchStop(plan, target, id, waitingFor: reachable);
        });
      } else if (selected is RoomOption) {
        await navigate(
          selected.marker,
          option: selected,
          preview: previews[selected.marker],
        );
      } else {
        await navigate(target);
      }
    } finally {
      if (mounted) setState(() => _checkingCrowd = false);
    }
  }

  Future<void> _drawRoute({Map<String, dynamic>? preview}) async {
    if (_selectedDestination case final target? when _blocked(target)) return;
    final request = ++_routeRequest;
    if (!_manualStart) {
      if (_map == null || _selectedDestination == null) return;
      final target = _selectedDestination!.artifactId;
      setState(() {
        _routeNodeIds = [];
        _routeError = null;
      });
      try {
        final data =
            preview ??
            await MuseumPresenceApi.route(
              _map!.museumId,
              int.parse(_currentMapId.toString()),
              visitId: widget.visitId,
              artifactId: target,
              targetNodeId: _selectedDestination!.nodeId,
              accessible: _accessibleOnly,
            );
        if (!mounted || request != _routeRequest) return;
        if (data['segments'] case final List segments
            when segments.isNotEmpty) {
          _journeyTargetMapId = _map!.id;
          _journeyDestination = _selectedDestination;
          _routeSegments = segments.cast<Map<String, dynamic>>();
          await _openRouteSegment(0);
          return;
        }
        if (data['revision'] != _map!.revision) {
          throw FormatException(
            (AppLocalizations.current.isEn
                ? 'The floor plan has changed. Please reload it.'
                : 'Sơ đồ đã thay đổi. Hãy tải lại sơ đồ.'),
          );
        }
        final nodes = (data['route']['nodeIds'] as List)
            .map((id) => id.toString())
            .toList();
        setState(() {
          if (nodes.isEmpty ||
              nodes.any((id) => !_map!.nodes.any((n) => n.id == id))) {
            _routeError = (AppLocalizations.current.isEn
                ? 'No route was found on this floor plan.'
                : 'Chưa tìm được đường đi trên sơ đồ này.');
            return;
          }
          _routeNodeIds = nodes;
          _fromNodeId = nodes.firstOrNull;
        });
      } catch (e) {
        if (mounted && request == _routeRequest) {
          setState(() => _routeError = e.toString());
        }
      }
      return;
    }
    if (_map == null ||
        _fromNodeId == null ||
        _selectedDestination == null ||
        _selectedDestination!.nodeId == null) {
      setState(() {
        _routeNodeIds = [];
      });
      return;
    }

    final targetNodeId = _selectedDestination!.nodeId!;
    if (_fromNodeId == targetNodeId) {
      setState(() {
        _routeNodeIds = [_fromNodeId!];
      });
      return;
    }

    final path = DijkstraRouter.findShortestPath(
      nodes: _map!.nodes,
      edges: _map!.edges,
      startNodeId: _fromNodeId!,
      targetNodeId: targetNodeId,
      imageWidth: _map!.imageWidth,
      imageHeight: _map!.imageHeight,
      accessibleOnly: _accessibleOnly,
    );

    setState(() {
      _routeNodeIds = path;
    });
  }

  Future<void> _openRouteSegment(int index) async {
    _segmentIndex = index;
    _currentMapId = _routeSegments[index]['mapId'];
    await _loadPublishedMap(showSegment: true);
  }

  void _selectDestination(IndoorMarker marker) {
    _releaseIntent();
    _forgetStop();
    _journeyDestination = null;
    _journeyTargetMapId = null;
    _routeSegments = [];
    setState(() {
      _selectedArtifact = null;
      _selectedDestination = marker;
    });
    _routeRequest++;
    _routeNodeIds = [];
    _routeError = null;
  }

  List<Map> _rows(String key) =>
      (widget.directory?[key] as List? ?? []).cast<Map>();
  Map get _floor =>
      _rows('maps').where((m) => m['id'] == _currentMapId).firstOrNull ?? {};
  String _location(Map item) => [
    item['floorName'],
    item['buildingName'],
    item['galleryName'],
  ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
  Future<void> _switch(dynamic id) async {
    if (id == _currentMapId) return;
    _releaseIntent();
    _journeyDestination = null;
    _journeyTargetMapId = null;
    _currentMapId = id;
    await _loadPublishedMap();
  }

  void _scan() {
    if (_isProcessingScan) return;
    _scannerController ??= MobileScannerController();
    setState(() => _showQrScanner = true);
  }

  Future<void> _search() async {
    final results = <Map>[
      for (final a in _rows('artifacts'))
        if (_includeArtifact(a['id'])) {...a, 'artifact': true},
      for (final g in _rows('galleries')) {...g, 'artifact': false},
      for (final room in _map!.rooms)
        if (!_rows('galleries').any((g) => g['id'] == room.galleryId))
          {
            'id': room.galleryId,
            'name': room.name.isEmpty
                ? '${AppLocalizations.current.isEn ? 'Room' : 'Phòng'} ${room.number}'
                : room.name,
            'artifact': false,
            'floorId': _map!.floorId,
          },
      if (widget.directory == null)
        for (final m in _map!.markers.where(_visibleMarker))
          {'id': m.id, 'name': m.label, 'marker': m},
    ];
    var query = '';
    final en = AppLocalizations.current.isEn;
    final numbers = {
      for (final room in _map!.rooms) room.galleryId: room.number,
    };
    int? roomNo(Map row) =>
        numbers[row['artifact'] == true ? row['galleryId'] : row['id']];
    final chosen = await mapSheet<Map>(
      context,
      (sheet) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: StatefulBuilder(
          builder: (ctx, refresh) {
            final matches = results
                .where(
                  (row) =>
                      "${row['name']} ${_location(row)} ${roomNo(row) == null ? '' : '${en ? 'Room' : 'Phòng'} ${roomNo(row)}'}"
                          .toLowerCase()
                          .contains(query),
                )
                .toList();
            return Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: mapPaper,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    prefixIcon: const Icon(Icons.search),
                    hintText: en
                        ? 'Artifact or room number'
                        : 'Tên hiện vật hoặc số phòng',
                    suffixIcon: IconButton(
                      tooltip: en ? 'Close' : 'Đóng',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(sheet),
                    ),
                  ),
                  onChanged: (v) =>
                      refresh(() => query = v.trim().toLowerCase()),
                ),
                Expanded(
                  child: matches.isEmpty
                      ? Center(
                          child: Text(
                            en
                                ? 'Try a different name or room number'
                                : 'Thử tên khác hoặc nhập số phòng',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : ListView.builder(
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: matches.length,
                          itemBuilder: (_, i) {
                            final row = matches[i];
                            final exhibit = row['artifact'] == true;
                            final marker = row['marker'] as IndoorMarker?;
                            final closed = marker != null
                                ? _blocked(marker)
                                : _map?.closedGalleryIds.contains(
                                            exhibit
                                                ? row['galleryId']
                                                : row['id'],
                                          ) ==
                                          true ||
                                      exhibit &&
                                          _map!.markers.any(
                                            (m) =>
                                                m.artifactId == row['id'] &&
                                                _blocked(m),
                                          );
                            final number = roomNo(row);
                            final detail = [
                              if (closed) _maintenanceLabel,
                              if (exhibit && number != null)
                                '${en ? 'Room' : 'Phòng'} $number',
                              _location(row),
                            ].where((s) => s.isNotEmpty).join(' · ');
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: !exhibit && number != null
                                  ? MapNumber(number, closed: closed)
                                  : Icon(
                                      closed
                                          ? Icons.build_rounded
                                          : exhibit
                                          ? Icons.museum_outlined
                                          : Icons.place_outlined,
                                      color: closed ? mapAmber : mapInk,
                                    ),
                              title: Text(row['name']),
                              subtitle: detail.isEmpty
                                  ? null
                                  : Text(
                                      detail,
                                      style: TextStyle(
                                        color: closed ? mapAmber : null,
                                      ),
                                    ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.pop(sheet, row),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    final artifact = chosen['artifact'] == true;
    final linked = artifact
        ? (chosen['maps'] as List? ?? []).cast<Map>()
        : _rows(
            'maps',
          ).where((m) => m['floorId'] == chosen['floorId']).toList();
    final targetMap =
        linked.where((m) => m['id'] == _currentMapId).firstOrNull ??
        linked.firstOrNull;
    if (targetMap != null) await _switch(targetMap['id']);
    if (!mounted) return;
    final active = _map?.markers.where((m) => m.isActive) ?? <IndoorMarker>[];
    final marker =
        chosen['marker'] as IndoorMarker? ??
        (targetMap == null
            ? null
            : (artifact
                      ? active
                            .where((m) => m.artifactId == chosen['id'])
                            .firstOrNull
                      : null) ??
                  active
                      .where(
                        (m) =>
                            m.galleryId ==
                                (artifact
                                    ? chosen['galleryId']
                                    : chosen['id']) &&
                            m.galleryId != null &&
                            m.artifactId == null,
                      )
                      .firstOrNull);
    if (marker == null) {
      final plan = _map;
      final room = plan?.rooms
          .where((room) => room.galleryId == chosen['id'])
          .firstOrNull;
      if (chosen['artifact'] == false && plan != null && room != null) {
        _focusRoom(plan, room);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            (AppLocalizations.current.isEn
                ? 'This location has no linked point on the published map.'
                : 'Chưa có điểm liên kết trên sơ đồ đã xuất bản.'),
          ),
        ),
      );
      return;
    }
    _selectDestination(marker);
    if (artifact) setState(() => _selectedArtifact = chosen);
    _centerOnCoordinates(marker.x, marker.y);
  }

  final _thumbnails = <int, Future<Map<String, dynamic>>>{};
  Widget _thumbnail(int? id, {double size = 48, bool circular = false}) {
    final fallback = circular
        ? const Center(child: Icon(Icons.museum_outlined, color: Colors.white))
        : const Icon(Icons.place_outlined);
    if (id == null) return fallback;
    final photo = FutureBuilder<Map<String, dynamic>>(
      future: _thumbnails.putIfAbsent(
        id,
        () => DiscoveryApiService.fetchArtifactDetail(id),
      ),
      builder: (_, snapshot) => snapshot.hasData
          ? ArtifactPhoto(
              artifact: Artifact.fromBackendJson(snapshot.data!),
              height: size,
              fallback: fallback,
            )
          : fallback,
    );
    return SizedBox.square(
      dimension: size,
      child: circular
          ? ClipOval(child: photo)
          : ClipRRect(
              borderRadius: BorderRadius.circular(VisitorRadius.sm),
              child: photo,
            ),
    );
  }

  Widget _mapPin(
    IndoorMarker marker, {
    required bool isStart,
    required bool isSelected,
    required double size,
  }) {
    const blue = Color(0xFF155DE0);
    final maintenance = _blocked(marker);
    final hasPhoto = marker.type == 'artifact' && marker.artifactId != null;
    final stop = _tour?.byId[marker.artifactId];
    final outline = isStart
        ? blue
        : isSelected
        ? const Color(0xFF227C64)
        : Colors.white;
    return GestureDetector(
      onTap: () => _selectDestination(marker),
      child: Tooltip(
        message: maintenance
            ? '${marker.label} · $_maintenanceLabel'
            : isStart
            ? (AppLocalizations.current.isEn
                  ? 'Your current location'
                  : 'Vị trí hiện tại của bạn')
            : marker.label,
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (hasPhoto)
                Positioned(
                  bottom: -3,
                  child: Transform.rotate(
                    angle: math.pi / 4,
                    child: SizedBox.square(
                      dimension: size / 5,
                      child: ColoredBox(color: outline),
                    ),
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isStart && !hasPhoto ? blue : AppColors.deepBurgundy,
                    border: Border.all(
                      color: isStart && !hasPhoto ? Colors.white : outline,
                      width: 3,
                    ),
                    boxShadow: [
                      if (isStart)
                        const BoxShadow(
                          color: Color(0x66155DE0),
                          spreadRadius: 5,
                          blurRadius: 1,
                        ),
                      const BoxShadow(
                        color: Colors.black26,
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: maintenance
                        ? CircleAvatar(
                            backgroundColor: const Color(0xFFFFE7BE),
                            child: Icon(
                              Icons.build_rounded,
                              size: size * .48,
                              color: const Color(0xFF854311),
                            ),
                          )
                        : hasPhoto
                        ? _thumbnail(
                            marker.artifactId,
                            size: size - 6,
                            circular: true,
                          )
                        : Icon(
                            isStart ? Icons.my_location_rounded : Icons.place,
                            color: Colors.white,
                            size: size * 0.55,
                          ),
                  ),
                ),
              ),
              if (stop != null)
                Positioned(
                  left: -5,
                  top: -6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: stop.visited
                          ? Colors.teal.shade800
                          : stop.artifactId == _tour?.nextId
                          ? AppColors.deepBurgundy
                          : Colors.blueGrey.shade700,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      child: Text(
                        '${stop.visited
                            ? "✓ "
                            : stop.artifactId == _tour?.nextId
                            ? "➜ "
                            : ""}${stop.order}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              if (hasPhoto && isStart)
                Positioned(
                  top: -5,
                  right: -5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: blue,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.my_location_rounded,
                        color: Colors.white,
                        size: size * 0.3,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _zoomBy(double factor) {
    if (_map == null) return;
    final matrix = _transformController.value.clone();
    final currentScale = matrix.entry(0, 0);
    final targetScale = (currentScale * factor).clamp(0.02, 4.0);
    final appliedFactor = targetScale / currentScale;
    final size = _viewport;
    final focalX = size.width / 2;
    final focalY = size.height / 2;

    final tx = matrix.entry(0, 3);
    final ty = matrix.entry(1, 3);
    final nextTx = focalX - (focalX - tx) * appliedFactor;
    final nextTy = focalY - (focalY - ty) * appliedFactor;

    _transformController.value = Matrix4.identity()
      ..translateByDouble(nextTx, nextTy, 0, 1)
      ..scaleByDouble(targetScale, targetScale, targetScale, 1);
  }

  Map? _selectedArtifact;

  Widget _floorBar(PublishedIndoorMap plan, bool en) {
    final maps = _rows('maps');
    String building(Map row) => (row['buildingName'] as String? ?? '').trim();
    final current = building(_floor);
    final buildings = <String, Map>{};
    final floors = <Object, Map>{};
    var hasOtherMaps = false;
    for (final row in maps) {
      final name = building(row);
      if (name.isNotEmpty) buildings.putIfAbsent(name, () => row);
      final id = row['floorId'];
      if (id == null) {
        hasOtherMaps = true;
      } else if (name == current) {
        if (floors.containsKey(id)) hasOtherMaps = true;
        if (!floors.containsKey(id) || row['id'] == plan.id) floors[id] = row;
      }
    }
    final multiple = buildings.length > 1;
    final label = current.isEmpty ? plan.name : current;
    final choices = floors.values.toList()
      ..sort(
        (a, b) => ((a['levelNo'] as int?) ?? 999).compareTo(
          (b['levelNo'] as int?) ?? 999,
        ),
      );

    Future<void> pick({required bool byBuilding}) async {
      final items = byBuilding ? buildings.values : maps;
      bool selected(Map row) =>
          byBuilding ? current == building(row) : row['id'] == plan.id;
      final picked = await mapSheet<Map>(
        context,
        (ctx) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            MapSheetTitle(
              byBuilding
                  ? (en ? 'Choose building' : 'Chọn tòa nhà')
                  : (en ? 'Choose map' : 'Chọn sơ đồ'),
            ),
            for (final row in items)
              ListTile(
                leading: Icon(
                  byBuilding
                      ? Icons.account_balance_outlined
                      : Icons.map_outlined,
                ),
                title: Text(byBuilding ? building(row) : row['name']),
                selected: selected(row),
                trailing: selected(row)
                    ? const Icon(Icons.check, color: mapGreen)
                    : null,
                onTap: () => Navigator.pop(ctx, row),
              ),
          ],
        ),
      );
      if (mounted && picked != null && !selected(picked)) {
        await _switch(picked['id']);
      }
    }

    return Material(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                const gap = SizedBox(width: 6);
                final iconsOnly =
                    box.maxWidth < 330 ||
                    (hasOtherMaps && maps.length > 1) ||
                    MediaQuery.textScalerOf(context).scale(14) > 16;
                return Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: MapBarAction(
                          icon: Icons.account_balance_outlined,
                          label: label,
                          tooltip: multiple
                              ? (en ? 'Choose building' : 'Chọn tòa nhà')
                              : label,
                          onTap: multiple ? () => pick(byBuilding: true) : null,
                          dropdown: multiple,
                        ),
                      ),
                    ),
                    if (hasOtherMaps && maps.length > 1) ...[
                      gap,
                      IconButton(
                        tooltip: en ? 'Choose map' : 'Chọn sơ đồ',
                        onPressed: () => pick(byBuilding: false),
                        icon: const Icon(Icons.map_outlined, color: mapInk),
                      ),
                    ],
                    if (plan.rooms.isNotEmpty) ...[
                      gap,
                      MapBarAction(
                        iconsOnly: iconsOnly,
                        icon: Icons.list_alt,
                        label: en ? 'Rooms' : 'Phòng',
                        tooltip: en
                            ? 'Room legend and filter'
                            : 'Chú thích và lọc phòng',
                        onTap: _chooseRoom,
                      ),
                      gap,
                      MapBarAction(
                        iconsOnly: iconsOnly,
                        icon: Icons.groups_outlined,
                        label: en ? 'Crowds' : 'Mật độ',
                        tooltip: en ? 'Visitor density' : 'Mật độ khách',
                        active: _density,
                        onTap: () => setState(() => _density = !_density),
                      ),
                    ],
                  ],
                );
              },
            ),
            if (choices.length > 1 &&
                choices.any((m) => m['id'] == plan.id)) ...[
              const SizedBox(height: 4),
              MapFloorStrip(
                key: ValueKey(plan.id),
                floors: choices,
                currentId: plan.id,
                en: en,
                onSelect: _switch,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _details(PublishedIndoorMap map, bool en) {
    final floor = _floor;
    final selected = _selectedDestination;
    final artifact =
        _selectedArtifact ??
        _rows(
          'artifacts',
        ).where((a) => a['id'] == selected?.artifactId).firstOrNull;

    final gallery = selected?.galleryId ?? artifact?['galleryId'] as int?;
    final location = [
      if (gallery != null)
        CrowdRouting.roomLabel(map, _rows('galleries'), gallery, en),
      _location(floor),
    ].where((part) => part.isNotEmpty).join(' · ');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_waiting && !_canReturn)
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: Text(
              en ? 'Watching tour stops' : 'Đang chờ trạm trong tour bớt đông',
            ),
            subtitle: Text(
              en ? 'Keep the map open' : 'Giữ bản đồ mở để nhận thông báo',
            ),
            trailing: TextButton(
              onPressed: () => setState(_forgetStop),
              child: Text(en ? 'Cancel' : 'Hủy chờ'),
            ),
          ),
        if (_canReturn && _savedStop != null) ...[
          Text(
            CrowdRouting.roomLabel(
              _savedStop!.plan,
              _rows('galleries'),
              _savedStop!.gallery,
              en,
            ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.deepBurgundy,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              en ? 'Quieter now' : 'Đã bớt đông',
              if (_returnEstimate.isNotEmpty) _returnEstimate,
              if (_waiting) _savedStop!.target.label,
            ].join(' · '),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => setState(_forgetStop),
                  child: Text(en ? 'Later' : 'Để sau'),
                ),
              ),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  onPressed: _resumeStop,
                  child: Text(
                    _waiting
                        ? (en ? 'Directions' : 'Chỉ đường')
                        : (en ? 'Return' : 'Quay lại'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (_density) ...[
          Text(
            en
                ? 'Estimated crowd density · Last 10 minutes'
                : 'Mật độ ước tính · 10 phút qua',
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          if (map.rooms.isEmpty)
            Text(
              en
                  ? 'No room boundaries on this floor'
                  : 'Tầng này chưa khoanh vùng phòng',
            )
          else
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              children: [
                for (final item in densityColors.entries)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 11, color: item.value),
                      const SizedBox(width: 4),
                      Text(
                        densityLabel(item.key, en),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
              ],
            ),
        ],
        if (_routeSegments.isNotEmpty)
          Container(
            decoration: BoxDecoration(
              color: const Color(0xffedf5ff),
              borderRadius: BorderRadius.circular(12),
            ),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
            child: Row(
              children: [
                if (_segmentIndex > 0)
                  IconButton(
                    tooltip: (AppLocalizations.current.isEn
                        ? 'Previous segment'
                        : 'Xem đoạn trước'),
                    onPressed: () => _openRouteSegment(_segmentIndex - 1),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_segmentIndex + 1}/${_routeSegments.length} · ${_routeSegments[_segmentIndex]['mapName']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _segmentIndex + 1 < _routeSegments.length
                            ? (AppLocalizations.current.isEn
                                  ? 'Go to ${_routeSegments[_segmentIndex]['connectorLabel']} to reach ${_routeSegments[_segmentIndex + 1]['mapName']}.'
                                  : 'Đi đến ${_routeSegments[_segmentIndex]['connectorLabel']} để sang ${_routeSegments[_segmentIndex + 1]['mapName']}.')
                            : (AppLocalizations.current.isEn
                                  ? 'Follow the blue route to ${_journeyDestination?.label ?? 'your destination'}.'
                                  : 'Đi theo tuyến xanh đến ${_journeyDestination?.label ?? 'điểm đến'}.'),
                        style: AppTextStyles.caption,
                      ),
                    ],
                  ),
                ),
                if (_segmentIndex + 1 < _routeSegments.length)
                  TextButton(
                    onPressed: () => _openRouteSegment(_segmentIndex + 1),
                    child: Text(
                      (AppLocalizations.current.isEn
                          ? 'Next segment'
                          : 'Đoạn tiếp'),
                    ),
                  ),
              ],
            ),
          ),

        if (_hasLocationScan && selected != null)
          Text(
            en ? 'Your current location' : 'Vị trí hiện tại của bạn',
            style: const TextStyle(color: mapGreen, fontSize: 12),
          ),
        if (_hasLocationScan && selected != null)
          Text(
            [
              _lastPosition?['floorName'],
              _lastPosition?['label'],
            ].whereType<String>().join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        if (selected == null &&
            _routeSegments.isEmpty &&
            !_waiting &&
            !_canReturn &&
            !_density)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  _lastPosition == null
                      ? Icons.touch_app_outlined
                      : Icons.my_location,
                  size: 18,
                  color: mapInk,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _lastPosition == null
                        ? (_showArtifacts
                              ? (en
                                    ? 'Tap a pin for directions'
                                    : 'Chạm ghim để tìm đường')
                              : (en
                                    ? 'Zoom in to see exhibits'
                                    : 'Phóng to để xem hiện vật'))
                        : [
                            _hasLocationScan
                                ? (en ? 'You are here' : 'Bạn ở đây')
                                : (en ? 'Last location' : 'Vị trí gần nhất'),
                            _lastPosition?['label'] ??
                                _lastPosition?['galleryName'],
                            _lastPosition?['floorName'],
                          ].whereType<String>().join(' · '),
                    style: const TextStyle(fontSize: 13),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (selected != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_blocked(selected))
                      const CircleAvatar(
                        radius: 27,
                        backgroundColor: Color(0xFFFFE7BE),
                        child: Icon(
                          Icons.build_rounded,
                          color: Color(0xFF854311),
                        ),
                      )
                    else
                      _thumbnail(
                        artifact?['id'] ?? selected.artifactId,
                        size: 54,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            artifact?['name'] ?? selected.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.cardTitle.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (location.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              location,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.darkBrown.withValues(
                                  alpha: 0.72,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: (AppLocalizations.current.isEn
                          ? 'Close'
                          : 'Đóng'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        _forgetStop();
                        _releaseIntent();
                        _journeyDestination = null;
                        _journeyTargetMapId = null;
                        _selectedDestination = null;
                        _selectedArtifact = null;
                        _routeRequest++;
                        _routeNodeIds = [];
                        _routeError = null;
                      }),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                if (_blocked(selected)) ...[
                  const SizedBox(height: 10),
                  Text(
                    map.closedGalleryIds.contains(
                          selected.galleryId ?? artifact?['galleryId'],
                        )
                        ? (AppLocalizations.current.isEn
                              ? 'Room closed for maintenance.'
                              : 'Phòng đang bảo trì. Vui lòng chọn phòng khác.')
                        : AppLocalizations.current.isEn
                        ? 'Under maintenance. Please choose another exhibit for directions.'
                        : 'Hiện vật đang bảo trì. Vui lòng chọn hiện vật khác để được chỉ đường.',
                    style: const TextStyle(
                      color: Color(0xFF854311),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (map.closedGalleryIds.contains(
                    selected.galleryId ?? artifact?['galleryId'],
                  ))
                    TextButton(
                      onPressed: () => _showMaintenance(
                        selected.galleryId ?? artifact?['galleryId'],
                      ),
                      child: Text(
                        AppLocalizations.current.isEn
                            ? 'View estimated completion'
                            : 'Xem giờ hoàn thành dự kiến',
                      ),
                    ),
                ] else if (selected.isDestination &&
                    selected.nodeId != null) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.deepBurgundy,
                        foregroundColor: AppColors.antiqueIvory,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(VisitorRadius.lg),
                        ),
                      ),
                      onPressed: _checkingCrowd ? null : _startDirections,
                      icon: _checkingCrowd
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.directions_walk_rounded, size: 19),
                      label: Text(
                        (AppLocalizations.current.isEn
                            ? 'Directions'
                            : 'Chỉ đường đến điểm này'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
                if (_routeError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _routeError!,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Colors.redAccent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (map.closedGalleryIds.isNotEmpty)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.build_rounded, color: Color(0xFF854311)),
            title: Text(
              en
                  ? 'Under maintenance · View estimates'
                  : 'Đang bảo trì · Xem giờ dự kiến',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _showMaintenance(),
            subtitle: Text(
              [
                for (final id in map.closedGalleryIds)
                  CrowdRouting.roomLabel(map, _rows('galleries'), id, en),
              ].join(' • '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  Size _viewport = Size.zero;
  int _pulseSequence = 0;

  bool _showArtifacts = false;

  double _overviewScale(PublishedIndoorMap map) =>
      (0.94 *
              math.min(
                _viewport.width / map.imageWidth,
                _viewport.height / map.imageHeight,
              ))
          .clamp(0.02, 4.0);

  void _updateMapDetail() {
    final map = _map;
    if (map == null || _viewport.isEmpty) return;
    final detail =
        _transformController.value.entry(0, 0) >=
        math.min(4.0, _overviewScale(map) * 1.8);
    if (detail != _showArtifacts) setState(() => _showArtifacts = detail);
  }

  void _showMaintenance([int? galleryId]) {
    final map = _map;
    if (map == null) return;
    mapSheet<void>(
      context,
      (_) => MaintenanceTimesSheet(
        map: map,
        galleries: _rows('galleries'),
        galleryId: galleryId,
      ),
    );
  }

  Future<void> _chooseRoom() async {
    final map = _map;
    if (map == null) return;
    final en = AppLocalizations.current.isEn;

    final room = await mapSheet<IndoorRoom>(
      context,
      (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
        children: [
          MapSheetTitle(
            en ? 'Rooms on this floor' : 'Phòng trên tầng này',
            note: en
                ? 'Tap a room to zoom in. Use the location icon to confirm where you are.'
                : 'Chạm tên phòng để phóng to. Chạm biểu tượng vị trí để xác nhận bạn đang ở đó.',
          ),
          ListTile(
            leading: const Icon(Icons.layers_outlined),
            title: Text(en ? 'Entire floor' : 'Xem toàn tầng'),
            onTap: () {
              Navigator.pop(context);
              _fitMap();
            },
          ),
          for (final room in map.rooms)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: MapNumber(
                room.number,
                closed: map.closedGalleryIds.contains(room.galleryId),
                active: _confirmedRoom?.id == room.galleryId,
              ),
              title: Text(
                _rows('galleries')
                        .where((g) => g['id'] == room.galleryId)
                        .firstOrNull?['name'] ??
                    (room.name.isEmpty
                        ? '${en ? "Room" : "Phòng"} #${room.galleryId}'
                        : room.name),
              ),
              subtitle: map.closedGalleryIds.contains(room.galleryId)
                  ? Text(
                      _maintenanceLabel,
                      style: const TextStyle(color: mapAmber),
                    )
                  : null,
              trailing: map.closedGalleryIds.contains(room.galleryId)
                  ? const Icon(Icons.build_rounded, color: mapAmber)
                  : IconButton.filledTonal(
                      style: IconButton.styleFrom(
                        backgroundColor: mapPaper,
                        foregroundColor: mapInk,
                      ),
                      tooltip: en ? 'I am here' : 'Tôi đang ở đây',
                      icon: const Icon(Icons.person_pin_circle_outlined),
                      onPressed: () async {
                        Navigator.pop(context);
                        final label = CrowdRouting.roomLabel(
                          map,
                          _rows('galleries'),
                          room.galleryId,
                          en,
                        );
                        try {
                          await BackendApi.request(
                            'museums/${map.museumId}/density/confirm/${map.id}/${room.galleryId}',
                            method: 'POST',
                          );
                          if (!mounted) return;
                          _confirmedRoom = (
                            id: room.galleryId,
                            time: DateTime.now(),
                          );
                          _visitedRooms.add(room.galleryId);
                          _releaseIntent();
                          setState(() => _densityVersion++);
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                en
                                    ? 'Location confirmed · $label'
                                    : 'Đã ghi nhận vị trí · $label',
                              ),
                            ),
                          );
                        } catch (_) {
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  en
                                      ? 'Could not confirm location · $label'
                                      : 'Chưa thể ghi nhận vị trí · $label',
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
              onTap: () => Navigator.pop(context, room),
            ),
        ],
      ),
    );
    if (!mounted || room == null || map != _map) return;
    _focusRoom(map, room);
  }

  void _focusRoom(PublishedIndoorMap map, IndoorRoom room) {
    if (map.closedGalleryIds.contains(room.galleryId)) {
      _showMaintenance(room.galleryId);
      return;
    }
    final bounds = room.bounds;
    final scale =
        0.82 *
        math.min(
          _viewport.width / (bounds.width * map.imageWidth),
          _viewport.height / (bounds.height * map.imageHeight),
        );
    _setCamera(bounds.center.dx, bounds.center.dy, scale.clamp(0.02, 4.0));
  }

  void _fitMap() {
    final map = _map;
    if (map == null ||
        _viewport.isEmpty ||
        map.imageWidth <= 0 ||
        map.imageHeight <= 0) {
      return;
    }
    final scale = _overviewScale(map);
    _setCamera(0.5, 0.5, scale);
  }

  void _centerOnCoordinates(double x, double y) => _setCamera(x, y, 1.5);

  void _setCamera(double x, double y, double scale) {
    final map = _map;
    if (map == null || _viewport.isEmpty) return;
    _transformController.value = Matrix4.identity()
      ..translateByDouble(
        _viewport.width / 2 - x * map.imageWidth * scale,
        _viewport.height / 2 - y * map.imageHeight * scale,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, scale, 1);
  }

  IndoorMarker? get _observedMarker {
    final map = _map;
    if (map == null || map.id != _lastPosition?['mapId']) return null;
    return map.markers
        .where(
          (marker) =>
              marker.isActive && marker.id == _lastPosition?['markerId'],
        )
        .firstOrNull;
  }

  Future<void> _locate() async {
    final mapId = _lastPosition?['mapId'];
    if (mapId != null && mapId != _currentMapId) {
      await _switch(mapId);
      if (!mounted) return;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _currentMapId != mapId || _errorMessage != null) return;
    }
    final marker = _observedMarker;
    if (marker == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.current.isEn
                ? 'Scan a nearby QR code to locate yourself.'
                : 'Quét mã QR gần bạn để xác định vị trí trên sơ đồ.',
          ),
        ),
      );
      return;
    }
    _centerOnCoordinates(marker.x, marker.y);
    setState(() => _pulseSequence++);
  }

  void _prepareMapAfterScan(dynamic scannedMapId) {
    if (_selectedDestination != null && _routeSegments.isEmpty) {
      _journeyDestination = _selectedDestination;
      _journeyTargetMapId = _map?.id;
    }
    _currentMapId = _journeyTargetMapId ?? scannedMapId ?? _currentMapId;
  }

  Future<void> _reloadAfterScan(Map<String, dynamic> location) async {
    _releaseIntent();
    if (_savedStop != null &&
        (_savedStop!.gallery == location['galleryId'] ||
            location['artifactId'] != null &&
                _savedStop!.target.artifactId == location['artifactId'])) {
      _forgetStop();
    }
    _locationScanAt = DateTime.tryParse(
      location['confirmedAt']?.toString() ?? '',
    );
    await _loadPublishedMap(scannedPosition: location);
    if (_tour != null &&
        _savedStop != null &&
        _selectedDestination?.artifactId == _savedStop!.target.artifactId) {
      return;
    }
    if (mounted &&
        _errorMessage == null &&
        _selectedDestination?.nodeId != null) {
      await _recalculateRoute();
    }
  }

  void _selectNextStop() {
    final next = _tourLoadFailed ? null : _tour?.nextId;
    final markers = _map?.markers
        .where(
          (m) =>
              next != null &&
              m.isActive &&
              m.isDestination &&
              m.artifactId == next,
        )
        .toList();
    setState(() {
      _routeRequest++;
      _routeSegments = [];
      _routeNodeIds = [];
      _journeyDestination = null;
      _journeyTargetMapId = null;
      _selectedArtifact = null;
      _selectedDestination = markers?.length == 1 ? markers!.single : null;
    });
  }

  Future<void> _showStops() async {
    final tour = _tour!;
    final en = AppLocalizations.current.isEn;

    final chosen = await mapSheet<TourMapStop>(
      context,
      (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 20),
        children: [
          MapSheetTitle(
            en ? 'Tour stops' : 'Các trạm trong tour',
            note: en
                ? '${tour.visited} of ${tour.total} visited'
                : 'Đã xem ${tour.visited}/${tour.total} trạm',
          ),
          if (tour.total > 0)
            LinearProgressIndicator(
              value: tour.visited / tour.total,
              color: mapGreen,
              backgroundColor: mapRule,
            ),
          const SizedBox(height: 10),
          for (final stop in tour.stops)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              tileColor: stop.artifactId == tour.nextId ? mapPaper : null,
              leading: MapNumber(
                stop.order,
                done: stop.visited,
                active: stop.artifactId == tour.nextId,
              ),
              trailing: stop.visited
                  ? const Icon(Icons.check_circle, color: mapGreen)
                  : stop.unavailable
                  ? const Icon(Icons.block)
                  : stop.artifactId == tour.nextId
                  ? const Icon(Icons.directions_walk, color: mapInk)
                  : null,
              title: Text(stop.name),
              subtitle: Text(
                [
                  if (stop.visited)
                    en ? 'Visited' : 'Đã xem'
                  else if (stop.unavailable)
                    en ? 'Unavailable' : 'Không khả dụng'
                  else if (stop.artifactId == tour.nextId)
                    en ? 'Next stop' : 'Trạm tiếp theo'
                  else
                    en ? 'Not visited' : 'Chưa xem',
                  if (_mapForStop(stop.artifactId) == null &&
                      !_hasPin(stop.artifactId))
                    en
                        ? 'No published map location'
                        : 'Chưa có vị trí trên sơ đồ',
                ].join(' · '),
              ),
              enabled:
                  !stop.unavailable &&
                  (_mapForStop(stop.artifactId) != null ||
                      _hasPin(stop.artifactId)),
              onTap: () => Navigator.pop(context, stop),
            ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    await _switch(_mapForStop(chosen.artifactId) ?? _currentMapId);
    if (!mounted) return;
    final marker = _map?.markers
        .where((m) => m.isActive && m.artifactId == chosen.artifactId)
        .firstOrNull;
    if (marker != null) {
      _selectDestination(marker);
      _centerOnCoordinates(marker.x, marker.y);
    }
  }

  bool _hasPin(int id) =>
      _map?.markers.any((m) => m.isActive && m.artifactId == id) ?? false;

  Future<void> _handleQrDetected(String rawCode) async {
    if (!_showQrScanner || _isProcessingScan || _map == null) return;
    setState(() {
      _isProcessingScan = true;
    });

    try {
      if (MuseumPresenceApi.isCheckpoint(rawCode)) {
        final result = await MuseumPresenceApi.scan(
          rawCode,
          museumId: _map!.museumId,
          visitId: widget.visitId,
        );
        if (!mounted) return;
        _prepareMapAfterScan(result['mapId']);
        setState(() {
          _showQrScanner = false;
          _isProcessingScan = false;
        });
        await _scannerController?.dispose();
        _scannerController = null;
        await _reloadAfterScan(result);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                (AppLocalizations.current.isEn
                    ? 'Location confirmed at ${result['label']}.'
                    : 'Đã xác nhận tại ${result['label']}.'),
              ),
            ),
          );
        }
        return;
      }
      final code = ArtifactScanService.extractCode(rawCode);
      final artifact = await ArtifactScanService.scan(code);
      if (artifact['museumId'] != _map!.museumId) {
        throw FormatException(
          (AppLocalizations.current.isEn
              ? 'This QR code belongs to another museum.'
              : 'QR thuộc bảo tàng khác.'),
        );
      }
      if (_scanRequest?.code != code ||
          _scanRequest?.visitId != widget.visitId) {
        _scanRequest = ScanRequest(code, visitId: widget.visitId);
      }
      final recognition = await _scanRequest!.record();
      _scanRequest = null;
      if (!mounted) return;
      setState(() => _showQrScanner = false);
      final scanner = _scannerController;
      _scannerController = null;
      await scanner?.dispose();
      if (!mounted) return;
      showExplorationRewards(context, recognition);
      await _refreshTour();
      if (!mounted) return;
      if (_tour != null || _tourLoadFailed) _selectNextStop();
      final location = await MuseumPresenceApi.current(
        _map!.museumId,
        visitId: widget.visitId,
      );
      if (!mounted) return;
      final recordedAt = DateTime.tryParse(
        recognition['recognizedAt'].toString(),
      );
      final confirmedAt = DateTime.tryParse(location['confirmedAt'].toString());
      if (recordedAt == null ||
          confirmedAt == null ||
          recordedAt.difference(confirmedAt).abs() >=
              const Duration(milliseconds: 1) ||
          location['artifactId'].toString() != artifact['id'].toString()) {
        throw FormatException(
          (AppLocalizations.current.isEn
              ? 'This artifact has no valid map location.'
              : 'Hiện vật chưa có vị trí hợp lệ trên sơ đồ.'),
        );
      }
      if (_tour != null) {
        _currentMapId =
            _mapForStop(_tour!.nextId) ?? location['mapId'] ?? _currentMapId;
      } else {
        _prepareMapAfterScan(location['mapId']);
      }
      setState(() => _isProcessingScan = false);
      if (mounted) await _reloadAfterScan(location);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessingScan = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e
                .toString()
                .replaceFirst('FormatException: ', '')
                .replaceFirst('Exception: ', ''),
          ),
          backgroundColor: Colors.red.shade800,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Widget _canvas(PublishedIndoorMap map, IndoorMarker? position, bool en) {
    final labelWidth = map.imageWidth.clamp(0.0, 156.0).toDouble();
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_viewport != constraints.biggest) {
          final old = _viewport;
          final fit =
              old.isEmpty ||
              old.width != constraints.maxWidth ||
              (_transformController.value.entry(0, 0) - _overviewScale(map))
                      .abs() <
                  .001;
          _viewport = constraints.biggest;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _map != map) return;
            if (fit) {
              _fitMap();
            } else {
              final mat = _transformController.value.clone();
              mat.setEntry(
                1,
                3,
                mat.entry(1, 3) + (_viewport.height - old.height) / 2,
              );
              _transformController.value = mat;
            }
          });
        }
        return Stack(
          children: [
            // 1. Interactive Canvas Map Viewport
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _transformController,
                constrained: false,
                minScale: 0.02,
                maxScale: 4.0,
                boundaryMargin: const EdgeInsets.all(double.infinity),
                child: GestureDetector(
                  onTapUp: (tap) {
                    final point = Offset(
                      tap.localPosition.dx / map.imageWidth,
                      tap.localPosition.dy / map.imageHeight,
                    );
                    for (final room in map.rooms) {
                      if (map.closedGalleryIds.contains(room.galleryId) &&
                          (Path()..addPolygon(room.points, true)).contains(
                            point,
                          )) {
                        _showMaintenance(room.galleryId);
                        return;
                      }
                    }
                  },
                  onDoubleTapDown: (tap) {
                    final plan = _map;
                    if (plan == null ||
                        plan.imageWidth <= 0 ||
                        plan.imageHeight <= 0) {
                      return;
                    }
                    if (_transformController.value.entry(0, 0) >= 1.5) {
                      _fitMap();
                    } else {
                      _centerOnCoordinates(
                        tap.localPosition.dx / plan.imageWidth,
                        tap.localPosition.dy / plan.imageHeight,
                      );
                    }
                  },
                  child: SizedBox(
                    width: map.imageWidth,
                    height: map.imageHeight,
                    child: Stack(
                      children: [
                        // Background Image
                        if (_imageBytes != null)
                          Positioned.fill(
                            child: Image.memory(_imageBytes!, fit: BoxFit.fill),
                          )
                        else
                          Positioned.fill(
                            child: Container(color: Colors.white),
                          ),

                        if (_density && map.rooms.isNotEmpty)
                          Positioned.fill(
                            child: RoomDensityLayer(
                              key: ValueKey((map.id, _densityVersion)),
                              map: map,
                            ),
                          ),

                        if (map.closedGalleryIds.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: ClosedGalleryPainter(map),
                              ),
                            ),
                          ),
                        // Route Path Painter
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _IndoorMapPainter(
                              map: map,
                              routeNodeIds: _routeNodeIds,
                              transformController: _transformController,
                            ),
                          ),
                        ),

                        ...map.markers.where(_visibleMarker).map((marker) {
                          final isStart = position?.id == marker.id;
                          final isSelected =
                              _selectedDestination?.id == marker.id;
                          final isArtifact =
                              marker.type == 'artifact' &&
                              marker.artifactId != null;
                          final size = isArtifact
                              ? 54.0
                              : isStart
                              ? 48.0
                              : 36.0;
                          return Positioned(
                            left: marker.x * map.imageWidth - size / 2,
                            top: marker.y * map.imageHeight - size / 2,
                            child: _mapPin(
                              marker,
                              isStart: isStart,
                              isSelected: isSelected,
                              size: size,
                            ),
                          );
                        }),

                        for (final room in map.rooms.where(
                          (r) => map.closedGalleryIds.contains(r.galleryId),
                        ))
                          Positioned(
                            left: room.labelPoint.dx * map.imageWidth,
                            top: room.labelPoint.dy * map.imageHeight,
                            child: FractionalTranslation(
                              translation: const Offset(-0.5, -0.5),
                              child: GestureDetector(
                                onTap: () => _showMaintenance(room.galleryId),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF49443E),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(5),
                                    child: Text(
                                      '${room.number ?? ""} · $_maintenanceLabel',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11 / _overviewScale(map),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (!_showArtifacts)
                          for (final room in map.rooms.where(
                            (r) =>
                                r.number != null &&
                                !map.closedGalleryIds.contains(r.galleryId),
                          ))
                            Positioned(
                              left: room.labelPoint.dx * map.imageWidth,
                              top: room.labelPoint.dy * map.imageHeight,
                              child: IgnorePointer(
                                child: FractionalTranslation(
                                  translation: const Offset(-0.5, -0.5),
                                  child: Text(
                                    '${room.number}',
                                    style: TextStyle(
                                      fontSize: 14 / _overviewScale(map),
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xff612D25),
                                      shadows: const [
                                        Shadow(
                                          color: Colors.white,
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        if (_showArtifacts)
                          for (final marker in map.markers.where(
                            (m) =>
                                _visibleMarker(m) &&
                                m.type == 'artifact' &&
                                m.id != position?.id &&
                                m.label.trim().isNotEmpty,
                          ))
                            Positioned(
                              left: (marker.x * map.imageWidth - labelWidth / 2)
                                  .clamp(0.0, map.imageWidth - labelWidth)
                                  .toDouble(),
                              top: (marker.y * map.imageHeight + 34)
                                  .clamp(
                                    0.0,
                                    (map.imageHeight - 28).clamp(
                                      0.0,
                                      map.imageHeight,
                                    ),
                                  )
                                  .toDouble(),
                              width: labelWidth,
                              child: IgnorePointer(
                                child: Center(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(
                                        VisitorRadius.xs,
                                      ),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        _blocked(marker)
                                            ? '$_maintenanceLabel · ${marker.label}'
                                            : marker.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF612D25),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            if (position != null)
              AnimatedBuilder(
                animation: _transformController,
                child: _LocationBadge(
                  key: ValueKey((map.id, position.id, _pulseSequence)),
                  label: en ? 'You are here' : 'Bạn ở đây',
                ),
                builder: (context, badge) {
                  final point = MatrixUtils.transformPoint(
                    _transformController.value,
                    Offset(
                      position.x * map.imageWidth,
                      position.y * map.imageHeight,
                    ),
                  );
                  return Positioned(
                    left: point.dx,
                    top: point.dy,
                    child: IgnorePointer(
                      child: FractionalTranslation(
                        translation: const Offset(-0.5, -1),
                        child: Transform.translate(
                          offset: const Offset(0, 14),
                          child: badge,
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Widget _scanner(bool en) {
    void closeScan() {
      setState(() {
        _showQrScanner = false;
        _scannerController?.dispose();
        _scannerController = null;
      });
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && !_isProcessingScan) closeScan();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            MobileScanner(
              controller: _scannerController,
              onDetect: (capture) {
                for (final barcode in capture.barcodes) {
                  if (barcode.rawValue != null &&
                      barcode.rawValue!.isNotEmpty) {
                    _handleQrDetected(barcode.rawValue!);
                    break;
                  }
                }
              },
            ),

            SafeArea(
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton.filled(
                        tooltip: en ? 'Close' : 'Đóng',
                        onPressed: _isProcessingScan ? null : closeScan,
                        icon: const Icon(Icons.close),
                      ),
                      Expanded(
                        child: Text(
                          en ? 'Set your location' : 'Xác định vị trí',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            shadows: [Shadow(blurRadius: 5)],
                          ),
                        ),
                      ),
                      IconButton.filled(
                        tooltip: en ? 'Flashlight' : 'Đèn pin',
                        onPressed: () => _scannerController?.toggleTorch(),
                        icon: const Icon(Icons.flashlight_on_outlined),
                      ),
                    ],
                  ),
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Container(
                          margin: const EdgeInsets.all(32),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black38,
                                spreadRadius: 999,
                                blurStyle: BlurStyle.outer,
                              ),
                            ],
                          ),
                          child: _isProcessingScan
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      en
                          ? 'Point the camera at a nearby QR code'
                          : 'Đưa mã QR gần bạn vào khung',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final en = AppLocalizations.current.isEn;
    final tour = _tour;
    final next = tour?.next;
    final position = _observedMarker;
    final map = _map;
    if (_showQrScanner) return _scanner(en);
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leadingWidth: 64,
        actionsPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: Center(
          child: IconButton.filledTonal(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            style: IconButton.styleFrom(
              backgroundColor: VisitorColors.surface1,
              shape: const CircleBorder(),
            ),
            onPressed: () => Navigator.maybePop(context),
            icon: const BackButtonIcon(),
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (AppLocalizations.current.isEn
                  ? 'Museum floor plan'
                  : 'Sơ đồ bảo tàng'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.bold,
                color: AppColors.deepBurgundy,
              ),
            ),
            Text(
              widget.museumName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.darkBrown),
            ),
          ],
        ),
        bottom: tour == null && !_tourLoadFailed
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(50),
                child: Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        icon: Icon(
                          _tourLoadFailed
                              ? Icons.refresh
                              : Icons.format_list_numbered,
                        ),
                        onPressed: _tourLoadFailed
                            ? () async {
                                await _refreshTour();
                                if (!mounted ||
                                    _tourLoadFailed ||
                                    _tour == null) {
                                  return;
                                }
                                await _switch(
                                  _mapForStop(_tour!.nextId) ?? _currentMapId,
                                );
                                if (mounted) _selectNextStop();
                              }
                            : _showStops,
                        label: Text(
                          _tourLoadFailed
                              ? (en
                                    ? 'Reload tour progress'
                                    : 'Tải lại tiến độ tour')
                              : '${tour!.visited}/${tour.total} · ${next == null ? (tour.total > 0 && tour.visited == tour.total ? (en ? "All stops visited" : "Đã xem hết các trạm") : (en ? "Tour stops" : "Các trạm trong tour")) : "${en ? 'Next stop' : 'Trạm tiếp theo'} ${next.order}: ${next.name}"}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (tour != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          avatar: _tourOnly
                              ? null
                              : const Icon(Icons.filter_alt_outlined, size: 16),
                          label: Text(en ? 'Tour only' : 'Chỉ trong tour'),
                          selected: _tourOnly,
                          onSelected: (_) => _toggleTourFilter(),
                          selectedColor: AppColors.deepBurgundy,
                          checkmarkColor: Colors.white,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            color: _tourOnly
                                ? Colors.white
                                : AppColors.deepBurgundy,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        actions: [
          IconButton.filledTonal(
            style: IconButton.styleFrom(
              backgroundColor: VisitorColors.surface1,
              shape: const CircleBorder(),
            ),
            tooltip: (AppLocalizations.current.isEn
                ? 'Search for an artifact or gallery'
                : 'Tìm hiện vật hoặc phòng'),
            icon: const Icon(Icons.search),
            onPressed: _map == null ? null : _search,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.deepBurgundy),
            )
          : _errorMessage != null
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.map_outlined,
                      size: 48,
                      color: AppColors.deepBurgundy,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _errorMessage!,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => _loadPublishedMap(
                        showSegment: _routeSegments.isNotEmpty,
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.deepBurgundy,
                      ),
                      child: Text(
                        (AppLocalizations.current.isEn ? 'Retry' : 'Thử lại'),
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : map == null
          ? const SizedBox.shrink()
          : SafeArea(
              top: false,
              child: LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth >= 630 && box.maxHeight < 450;
                  final tools = MapTools(
                    en: en,
                    secondary: _selectedDestination != null || _canReturn,
                    zoom: _zoomBy,
                    fit: _fitMap,
                    locate: _locate,
                    scan: _scan,
                  );
                  final details = SingleChildScrollView(
                    key: ValueKey((
                      _density,
                      _canReturn,
                      _waiting,
                      _selectedDestination?.id,
                    )),
                    primary: false,
                    child: _details(map, en),
                  );
                  final panel = Material(
                    color: Colors.white,
                    shape: const Border(top: BorderSide(color: mapRule)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(child: details),
                          const SizedBox(height: 4),
                          tools,
                        ],
                      ),
                    ),
                  );
                  final canvas = _canvas(map, position, en);
                  return wide
                      ? Row(
                          children: [
                            Expanded(child: canvas),
                            SizedBox(
                              width: 310,
                              child: Column(
                                children: [
                                  _floorBar(map, en),
                                  Expanded(child: panel),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            _floorBar(map, en),
                            Expanded(child: canvas),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: math.max(72, box.maxHeight * .42),
                              ),
                              child: panel,
                            ),
                          ],
                        );
                },
              ),
            ),
    );
  }
}

class _LocationBadge extends StatelessWidget {
  const _LocationBadge({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    const blue = Color(0xFF1749A8);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: blue,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        SizedBox.square(
          dimension: 28,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!MediaQuery.disableAnimationsOf(context))
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 2),
                  duration: const Duration(milliseconds: 1800),
                  builder: (context, value, _) {
                    final phase = value % 1;
                    return Opacity(
                      opacity: value == 2 ? 0 : 0.45 * (1 - phase),
                      child: Container(
                        width: 14 + 14 * phase,
                        height: 14 + 14 * phase,
                        decoration: const BoxDecoration(
                          color: blue,
                          shape: BoxShape.circle,
                        ),
                      ),
                    );
                  },
                ),
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: blue,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Draws the visitor's route above the floor plan.
class ClosedGalleryPainter extends CustomPainter {
  const ClosedGalleryPainter(this.map);
  final PublishedIndoorMap map;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0x66504D48);
    for (final room in map.rooms.where(
      (r) => map.closedGalleryIds.contains(r.galleryId),
    )) {
      final path = Path()
        ..addPolygon([
          for (final p in room.points)
            Offset(p.dx * size.width, p.dy * size.height),
        ], true);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(ClosedGalleryPainter oldDelegate) =>
      oldDelegate.map != map;
}

class _IndoorMapPainter extends CustomPainter {
  final PublishedIndoorMap map;
  final List<String> routeNodeIds;
  final TransformationController transformController;

  _IndoorMapPainter({
    required this.map,
    required this.routeNodeIds,
    required this.transformController,
  }) : super(repaint: transformController);

  @override
  void paint(Canvas canvas, Size size) {
    if (routeNodeIds.length < 2) return;
    final nodeMap = {for (final n in map.nodes) n.id: n};
    final points = <Offset>[];
    for (final id in routeNodeIds) {
      final node = nodeMap[id];
      if (node == null) continue;
      final point = Offset(node.x * map.imageWidth, node.y * map.imageHeight);
      if (points.isEmpty || point != points.last) points.add(point);
    }
    if (points.length < 2) return;

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    final cornerLimit = math.min(size.width, size.height) * .006;
    for (var i = 1; i < points.length - 1; i++) {
      final corner = points[i];
      final incoming = points[i - 1] - corner;
      final outgoing = points[i + 1] - corner;
      final trim = math.min(
        cornerLimit,
        math.min(incoming.distance, outgoing.distance) * .2,
      );
      final before = corner + incoming * (trim / incoming.distance);
      final after = corner + outgoing * (trim / outgoing.distance);
      path.lineTo(before.dx, before.dy);
      path.quadraticBezierTo(corner.dx, corner.dy, after.dx, after.dy);
    }
    path.lineTo(points.last.dx, points.last.dy);

    // The map scales with zoom, but the route should stay legible on screen.
    final mapScale = transformController.value.entry(0, 0);
    final routePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 11 / mapScale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, routePaint);
    routePaint
      ..color = const Color(0xFF006B56)
      ..strokeWidth = 7 / mapScale;
    canvas.drawPath(path, routePaint);
  }

  @override
  bool shouldRepaint(covariant _IndoorMapPainter oldDelegate) {
    return oldDelegate.map != map ||
        oldDelegate.routeNodeIds != routeNodeIds ||
        oldDelegate.transformController != transformController;
  }
}
