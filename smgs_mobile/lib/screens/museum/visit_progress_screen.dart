import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/notification_item.dart';
import '../../widgets/earned_badges.dart';
import '../../widgets/visit_complete_feedback_dialog.dart';
import '../../core/localization/app_localizations.dart';
import '../../widgets/museum_ui.dart';
import '../../widgets/backend_panel.dart';
import '../../services/backend_api.dart';
import '../../services/notification_controller.dart';
import '../../services/visitor_experience_api.dart';
import '../../services/app_services.dart';
import '../artifact/artifact_detail_screen.dart';
import '../artifact/artifact_qr_scanner.dart';
import '../tours/published_tours_screen.dart';
import '../../widgets/tour_withdrawn_dialog.dart';
import 'visitor_directory_screen.dart';
import '../profile/profile_screen.dart';

String _formatDate(dynamic value) {
  if (value == null) return '';
  final str = value.toString();
  final dt = DateTime.tryParse(str);
  if (dt != null) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    return '$h:$m · $d/$mo/${local.year}';
  }
  return str;
}

class VisitProgressScreen extends StatefulWidget {
  const VisitProgressScreen({super.key, required this.visitId});
  final int visitId;
  @override
  State<VisitProgressScreen> createState() => _VisitProgressScreenState();
}

class _VisitProgressScreenState extends State<VisitProgressScreen> {
  bool _busy = false;
  String? _error;
  int _liveRefreshVersion = 0;
  bool _shownWithdrawnDialog = false;
  StreamSubscription<NotificationItem>? _notifSub;

  @override
  void initState() {
    super.initState();
    _notifSub = NotificationController.instance.onNewNotification.listen((item) {
      if (!mounted) return;
      if (item.type == 'TOUR_ARTIFACT_MAINTENANCE' ||
          item.type == 'TOUR_WITHDRAWN' ||
          item.type == 'GALLERY_CLOSED' ||
          item.type == 'GALLERY_REOPENED') {
        setState(() => _liveRefreshVersion++);
      }
    });
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    super.dispose();
  }
  Future<void> _presentWithdrawnVisitDialog({
    required AppLocalizations l10n,
    required bool hasLatestPublicTour,
    required int? tourId,
    required String latestPublicTourTitle,
  }) async {
    if (!mounted) return;
    final action = await showTourWithdrawnDialog(
      context,
      l10n: l10n,
      hasLatestPublicTour: hasLatestPublicTour,
      isFromActiveVisit: true,
      latestTourTitle: latestPublicTourTitle,
    );
    if (!mounted) return;
    if (action == TourWithdrawnDialogAction.openLatest && tourId != null) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PublishedTourDetailScreen(tourId: tourId),
        ),
      );
    } else if (action == TourWithdrawnDialogAction.browseOthers) {
      await Navigator.of(context).maybePop();
    }
  }

  Future<void> _openMap(Map<String, dynamic> visit, {int? nextArtifactId}) async {
    await openPage(
      context,
      VisitorDirectoryScreen(
        museumId: visit['museumId'] as int,
        museumName: AppServices.catalog.museumName(
          visit['museumId'].toString(),
        ),
        visitId: widget.visitId,
        initialArtifactId: nextArtifactId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return MuseumPage(
    back: true,
    title: l10n.isEn ? 'Trip Progress' : 'Tiến độ chuyến đi',
    eyebrow: l10n.isEn ? 'Live Tracking' : 'Theo dõi trực tiếp',
    children: [
      if (_error != null) Notice(_error!),
      BackendPanel(
        resourceKey: 'visit-progress:${widget.visitId}:$_liveRefreshVersion',
        load: () async {
          final results = await Future.wait([
            VisitorExperienceApi.getVisit(widget.visitId).then((v) => v ?? {}),
            VisitorExperienceApi.progress(widget.visitId),
          ]);
          final visitMap = Map<String, dynamic>.from(results[0]);
          final progressMap = Map<String, dynamic>.from(results[1]);
          if (visitMap['status'] != 'InProgress' &&
              VisitorSession.activeVisit?['id'] == widget.visitId) {
            VisitorSession.clear();
          }
          final progressTitle = progressMap['tourTitle']?.toString().trim() ?? '';
          if (progressTitle.isNotEmpty) {
            visitMap['_resolvedTourTitle'] = progressTitle;
          }
          final tourId = (progressMap['tourId'] ?? visitMap['tourId']) as int?;
          final pinnedVersionId = (progressMap['tourVersionId'] ?? visitMap['tourVersionId']) as int?;
          Map<String, dynamic>? fetchedPublicTour;
          if (tourId != null && progressTitle.isEmpty) {
            var resolvedFromSaved = false;
            if (pinnedVersionId != null) {
              try {
                final savedList = await VisitorExperienceApi.getSavedRoutes(
                  museumId: visitMap['museumId'] as int?,
                );
                final matchedSaved = savedList.firstWhere(
                  (s) => s['tourVersionId'] == pinnedVersionId,
                  orElse: () => <String, dynamic>{},
                );
                if (matchedSaved.isNotEmpty) {
                  if (matchedSaved['title'] != null) {
                    visitMap['_resolvedTourTitle'] = matchedSaved['title'].toString();
                  }
                  if (matchedSaved['description'] != null) {
                    visitMap['_resolvedTourDesc'] = matchedSaved['description'].toString();
                  }
                  resolvedFromSaved = true;
                }
              } catch (_) {}
            }
            if (!resolvedFromSaved) {
              try {
                final tour = await BackendApi.request('tours/$tourId');
                if (tour is Map) {
                  fetchedPublicTour = Map<String, dynamic>.from(tour);
                  if (tour['title'] != null) {
                    visitMap['_resolvedTourTitle'] = tour['title'].toString();
                  }
                  if (tour['description'] != null) {
                    visitMap['_resolvedTourDesc'] = tour['description'].toString();
                  }
                }
              } catch (_) {}
            }
          }
          final isEndedByMuseum = visitMap['status'] != 'InProgress' &&
              (progressMap['endReason'] ?? visitMap['endReason'])?.toString() ==
                  'ended_by_museum';
          if (isEndedByMuseum && tourId != null) {
            Map<String, dynamic>? latestTour = fetchedPublicTour;
            if (latestTour == null) {
              try {
                final res = await BackendApi.request('tours/$tourId');
                if (res is Map) {
                  latestTour = Map<String, dynamic>.from(res);
                }
              } catch (_) {}
            }
            final opStatus =
                (latestTour?['operationalStatus'] ?? 'active')
                    .toString()
                    .toLowerCase();
            if (latestTour != null && opStatus != 'archived') {
              visitMap['_hasLatestPublicTour'] = true;
              if (latestTour['title'] != null) {
                visitMap['_latestPublicTourTitle'] =
                    latestTour['title'].toString();
              }
            } else {
              visitMap['_hasLatestPublicTour'] = false;
            }
          }
          final rawStops = (progressMap['stops'] as List?) ?? const [];
          await AppServices.ensureArtifactsLoaded([
            for (final s in rawStops)
              if (s is Map) s['artifactId'],
          ]);
          return [visitMap, progressMap];
        },
        builder: (data, reload) {
          final visit = Map<String, dynamic>.from(data[0]);
          final progress = data[1] as Map<String, dynamic>;
          final stops = (progress['stops'] as List)
              .cast<Map<String, dynamic>>();
          final active = visit['status'] == 'InProgress';
          final museumName = AppServices.catalog.museumName(visit['museumId'].toString());
          final tourTitle = (visit['_resolvedTourTitle'] ?? progress['tourTitle'] ?? visit['tourTitle'] ?? '').toString();
          final visitedCount = stops
              .where((s) => s['stopStatus'] == 'visited' || (s['stopStatus'] == null && s['lastVisitedAt'] != null))
              .length;
          final unavailableCount = stops
              .where((s) => s['stopStatus'] == 'unavailable' || s['stopStatus'] == 'exempted' || s['isAvailable'] == false)
              .length;
          final totalCount = stops.length;
          final effectiveTotal = (totalCount - unavailableCount).clamp(0, totalCount);
          final progressRatio = effectiveTotal > 0 ? (visitedCount / effectiveTotal).clamp(0.0, 1.0) : 0.0;
          final isAllCompleted = visitedCount > 0 && visitedCount >= effectiveTotal;
          final completionType = (progress['completionType'] ?? visit['completionType'])?.toString();
          final endReason = (progress['endReason'] ?? visit['endReason'])?.toString();
          final isEndedByMuseum = !active && endReason == 'ended_by_museum';
          final tourId = (progress['tourId'] ?? visit['tourId']) as int?;
          final hasLatestPublicTour =
              tourId != null && visit['_hasLatestPublicTour'] == true;
          final latestPublicTourTitle =
              (visit['_latestPublicTourTitle'] ?? '').toString().trim();

          if (isEndedByMuseum && !_shownWithdrawnDialog) {
            _shownWithdrawnDialog = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              unawaited(
                _presentWithdrawnVisitDialog(
                  l10n: l10n,
                  hasLatestPublicTour: hasLatestPublicTour,
                  tourId: tourId,
                  latestPublicTourTitle: latestPublicTourTitle,
                ),
              );
            });
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hero Live Tracker Card (synced with Deep Heritage Burgundy hub)
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFE9DFD3)),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.darkBrown.withValues(alpha: 0.08),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // UPPER HEADER: Deep Heritage Burgundy + Champagne Gold
                    Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF662626), Color(0xFF4A1A1A)],
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            right: -28,
                            top: -32,
                            child: IgnorePointer(
                              child: Container(
                                width: 120,
                                height: 120,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white.withValues(alpha: 0.05),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: -24,
                            bottom: -36,
                            child: IgnorePointer(
                              child: Container(
                                width: 96,
                                height: 96,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFE8C996)
                                      .withValues(alpha: 0.09),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Top Bar: Status Pill + Subtle Glass Refresh Pill
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Flexible(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            VisitorRadius.full,
                                          ),
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.18),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 7,
                                              height: 7,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: active
                                                    ? const Color(0xFF4ADE80)
                                                    : const Color(0xFFF4D9A6),
                                                boxShadow: active
                                                    ? [
                                                        BoxShadow(
                                                          color: const Color(
                                                                  0xFF4ADE80)
                                                              .withValues(
                                                            alpha: 0.65,
                                                          ),
                                                          blurRadius: 6,
                                                        ),
                                                      ]
                                                    : null,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                active
                                                    ? (l10n.isEn
                                                        ? 'CURRENT VISIT'
                                                        : 'ĐANG THAM QUAN')
                                                    : backendStatus(
                                                        visit['status'],
                                                      ).toUpperCase(),
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 0.6,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Material(
                                      color: Colors.white
                                          .withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(
                                        VisitorRadius.full,
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: reload,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              VisitorRadius.full,
                                            ),
                                            border: Border.all(
                                              color: const Color(0xFFE8C996)
                                                  .withValues(alpha: 0.28),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.refresh_rounded,
                                                size: 13.5,
                                                color: Color(0xFFF4D9A6),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                l10n.isEn
                                                    ? 'Refresh'
                                                    : 'Cập nhật',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w600,
                                                  color: Colors.white,
                                                  height: 1.2,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),

                                // Tour Title & Museum + Right Champagne Metric Badge
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            tourTitle.isNotEmpty
                                                ? tourTitle
                                                : museumName,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.cardTitle
                                                .copyWith(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w700,
                                              color: Colors.white,
                                              height: 1.2,
                                            ),
                                          ),
                                          if (tourTitle.isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Row(
                                              children: [
                                                const Icon(
                                                  Icons
                                                      .account_balance_outlined,
                                                  size: 13.5,
                                                  color: Color(0xFFE8C996),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    museumName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AppTextStyles.caption
                                                        .copyWith(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: Colors.white
                                                          .withValues(
                                                        alpha: 0.84,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                          if (visit['personalizedTourId'] !=
                                              null) ...[
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                const Icon(
                                                  Icons.auto_awesome,
                                                  size: 13,
                                                  color: Color(0xFFF4D9A6),
                                                ),
                                                const SizedBox(width: 5),
                                                Expanded(
                                                  child: Text(
                                                    l10n.isEn
                                                        ? 'Personal journey · Stop order saved'
                                                        : 'Hành trình cá nhân · Thứ tự điểm dừng đã được lưu',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color: const Color(
                                                              0xFFF4D9A6)
                                                          .withValues(
                                                        alpha: 0.92,
                                                      ),
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                          const SizedBox(height: 5),
                                          Text(
                                            l10n.isEn
                                                ? 'Started: ${_formatDate(visit['startedAt'])}'
                                                : 'Bắt đầu: ${_formatDate(visit['startedAt'])}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: Colors.white.withValues(
                                                alpha: 0.72,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (totalCount > 0) ...[
                                      const SizedBox(width: 12),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 11,
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white
                                              .withValues(alpha: 0.11),
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color: const Color(0xFFE8C996)
                                                .withValues(alpha: 0.32),
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '${(progressRatio * 100).toInt()}%',
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFFF4D9A6),
                                                height: 1.1,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '$visitedCount/${unavailableCount > 0 ? effectiveTotal : totalCount} ${l10n.isEn ? 'stops' : 'trạm'}',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.white
                                                    .withValues(alpha: 0.84),
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),

                                if (totalCount > 0) ...[
                                  const SizedBox(height: 15),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(
                                      VisitorRadius.full,
                                    ),
                                    child: LinearProgressIndicator(
                                      value: progressRatio,
                                      minHeight: 5.5,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.18),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        isAllCompleted
                                            ? const Color(0xFF4ADE80)
                                            : const Color(0xFFE8C996),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    unavailableCount > 0
                                        ? (l10n.isEn
                                            ? 'Progress: $visitedCount / $effectiveTotal available ($unavailableCount exempted)'
                                            : 'Tiến độ: $visitedCount / $effectiveTotal trạm khả dụng ($unavailableCount trạm miễn)')
                                        : (l10n.isEn
                                            ? 'Progress: $visitedCount / $totalCount exhibits'
                                            : 'Tiến độ: $visitedCount / $totalCount hiện vật'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: unavailableCount > 0
                                          ? const Color(0xFFFDE68A)
                                          : Colors.white.withValues(alpha: 0.82),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // LOWER TRAY: Only shown when there is a maintenance or withdrawal notice
                    if (unavailableCount > 0 ||
                        (!active &&
                            (completionType == 'with_exemptions' ||
                                endReason == 'ended_by_museum')))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (unavailableCount > 0) ...[
                              Container(
                                margin: EdgeInsets.only(
                                  bottom: (!active &&
                                          (completionType ==
                                                  'with_exemptions' ||
                                              endReason == 'ended_by_museum'))
                                      ? 10
                                      : 0,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFFBEB),
                                  borderRadius:
                                      BorderRadius.circular(VisitorRadius.md),
                                  border: Border.all(
                                    color: const Color(0xFFFDE68A),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.build_circle_outlined,
                                      size: 17,
                                      color: Color(0xFFB45309),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        active
                                            ? (effectiveTotal == 0 &&
                                                    visitedCount == 0
                                                ? (l10n.isEn
                                                    ? 'All exhibits on this route are currently under maintenance. Since no stop has been scanned yet, this tour cannot be completed — please cancel to choose another route (your pass remains valid).'
                                                    : 'Tất cả hiện vật trong hành trình hiện đang tạm bảo trì. Do chưa có trạm nào được quét nên không thể hoàn thành tuyến này — vui lòng hủy để chọn hành trình khác (vé tham quan của bạn vẫn còn nguyên hiệu lực).')
                                                : (l10n.isEn
                                                    ? '$unavailableCount exhibit(s) are temporarily under maintenance and exempted. Guidance automatically skips to the next available stop.'
                                                    : 'Có $unavailableCount hiện vật đang tạm bảo trì và đã được miễn quét. Hệ thống tự chuyển sang điểm dừng khả dụng tiếp theo.'))
                                            : (l10n.isEn
                                                ? '$unavailableCount exhibit(s) were exempted due to museum maintenance.'
                                                : 'Đã miễn $unavailableCount hiện vật do tạm bảo trì trong lượt tham quan này.'),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF92400E),
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (!active &&
                                (completionType == 'with_exemptions' ||
                                    endReason == 'ended_by_museum'))
                              Container(
                                padding: const EdgeInsets.all(13),
                                decoration: BoxDecoration(
                                  color: endReason == 'ended_by_museum'
                                      ? const Color(0xFFFEF2F2)
                                      : const Color(0xFFECFDF3),
                                  borderRadius:
                                      BorderRadius.circular(VisitorRadius.lg),
                                  border: Border.all(
                                    color: endReason == 'ended_by_museum'
                                        ? const Color(0xFFFECACA)
                                        : const Color(0xFFABEFC6),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          endReason == 'ended_by_museum'
                                              ? Icons.update_rounded
                                              : Icons.verified_outlined,
                                          size: 18,
                                          color: endReason == 'ended_by_museum'
                                              ? const Color(0xFFB91C1C)
                                              : const Color(0xFF065F46),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            endReason == 'ended_by_museum'
                                                ? (hasLatestPublicTour
                                                    ? (l10n.isEn
                                                        ? 'This visit was stopped because the museum updated and withdrew this route. You can switch to the latest version now.'
                                                        : 'Chuyến đi này được bảo tàng tạm dừng do cập nhật/thu hồi tuyến. Bạn có thể chuyển sang bản mới nhất ngay bên dưới.')
                                                    : (l10n.isEn
                                                        ? 'This visit was stopped because the museum withdrew this route. You can explore another tour anytime.'
                                                        : 'Chuyến đi này được bảo tàng tạm dừng do tuyến đã bị thu hồi. Bạn có thể chọn hành trình khác để tiếp tục tham quan.'))
                                                : (l10n.isEn
                                                    ? 'Completed with exempted maintenance exhibit(s).'
                                                    : 'Hoàn thành hành trình (có trạm bảo trì được miễn).'),
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              height: 1.4,
                                              fontWeight: FontWeight.w600,
                                              color:
                                                  endReason == 'ended_by_museum'
                                                      ? const Color(0xFF991B1B)
                                                      : const Color(0xFF065F46),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (endReason == 'ended_by_museum') ...[
                                      const SizedBox(height: 12),
                                      if (hasLatestPublicTour)
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor:
                                                AppColors.deepBurgundy,
                                            foregroundColor:
                                                AppColors.antiqueIvory,
                                            elevation: 0,
                                            minimumSize:
                                                const Size(double.infinity, 46),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 12,
                                            ),
                                            tapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () {
                                            Navigator.of(context)
                                                .pushReplacement(
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    PublishedTourDetailScreen(
                                                  tourId: tourId,
                                                ),
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.update_rounded,
                                            size: 18,
                                          ),
                                          label: Text(
                                            l10n.isEn
                                                ? 'Switch to Latest Version'
                                                : 'Chuyển sang bản mới nhất',
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              height: 1.3,
                                            ),
                                          ),
                                        )
                                      else
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                AppColors.deepBurgundy,
                                            minimumSize:
                                                const Size(double.infinity, 44),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 16,
                                              vertical: 11,
                                            ),
                                            tapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                            side: BorderSide(
                                              color: AppColors.deepBurgundy
                                                  .withValues(alpha: 0.45),
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () =>
                                              Navigator.of(context).maybePop(),
                                          icon: const Icon(
                                            Icons.explore_outlined,
                                            size: 18,
                                          ),
                                          label: Text(
                                            l10n.isEn
                                                ? 'Browse Other Tours'
                                                : 'Khám phá hành trình khác',
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              height: 1.3,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),

              const SizedBox(height: 18),
              SectionHeading(l10n.isEn ? 'Itinerary Stops' : 'Danh sách điểm dừng'),
              const SizedBox(height: 8),

              if (stops.isEmpty)
                Notice(
                  l10n.isEn
                      ? 'Self-guided visit. Scan QR at exhibits to record your discoveries.'
                      : 'Lượt tham quan tự do. Quét QR tại hiện vật để ghi nhận khám phá.',
                )
              else
                for (var i = 0; i < stops.length; i++) ...[
                  () {
                    final stop = stops[i];
                    final stopStatus = (stop['stopStatus'] as String?) ??
                        (stop['lastVisitedAt'] != null ? 'visited' : 'pending');
                    final isVisited = stopStatus == 'visited';
                    final isExempted = stopStatus == 'exempted';
                    final isUnavailable = stopStatus == 'unavailable' || isExempted || stop['isAvailable'] == false;
                    final unavailableReason = (stop['unavailableReason'] as String?)?.trim() ?? '';
                    final isNextTarget = active && !isVisited && !isUnavailable && progress['nextArtifactId'] == stop['artifactId'];
                    final artifact = AppServices.catalog.artifacts
                        .where((a) => a.id == stop['artifactId'].toString())
                        .firstOrNull;
                    final artifactName = artifact?.name ?? stop['artifactName'] as String? ??
                        (l10n.isEn ? 'Artifact #${stop['artifactId']}' : 'Hiện vật #${stop['artifactId']}');
                    final location = artifact?.location ?? '';
                    final isLast = i == stops.length - 1;

                    return Column(
                      children: [
                        InkWell(
                          onTap: artifact != null && (!isUnavailable || isVisited)
                              ? () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ArtifactDetailScreen(
                                        artifact: artifact,
                                        museumName: museumName,
                                        visitId: widget.visitId,
                                        isVisited: isVisited,
                                        requireScanToUnlock: true,
                                      ),
                                    ),
                                  ).then((_) => reload())
                              : null,
                          borderRadius: BorderRadius.circular(VisitorRadius.xl),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isUnavailable ? const Color(0xFFFFFDF7) : VisitorColors.surface1,
                              borderRadius: BorderRadius.circular(VisitorRadius.xl),
                              border: Border.all(
                                color: isUnavailable
                                    ? const Color(0xFFFDE68A)
                                    : (isNextTarget
                                        ? AppColors.deepBurgundy.withValues(alpha: 0.5)
                                        : AppColors.mutedGold.withValues(alpha: 0.3)),
                                width: isNextTarget ? 1.5 : 1.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.deepBurgundy.withValues(alpha: 0.04),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: isVisited
                                        ? const Color(0xFF2E7D32)
                                        : (isUnavailable
                                            ? const Color(0xFFFEF3C7)
                                            : (isNextTarget
                                                ? AppColors.deepBurgundy
                                                : VisitorColors.surface2)),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: isVisited
                                          ? const Color(0xFF81C784)
                                          : (isUnavailable ? const Color(0xFFF59E0B) : AppColors.mutedGold),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Center(
                                    child: isVisited
                                        ? const Icon(Icons.check, size: 18, color: Colors.white)
                                        : (isUnavailable
                                            ? const Icon(Icons.build_rounded, size: 16, color: Color(0xFFB45309))
                                            : Text(
                                                '${stop['orderNo'] ?? (i + 1)}',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                  color: isNextTarget
                                                      ? AppColors.antiqueIvory
                                                      : AppColors.darkBrown,
                                                ),
                                              )),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        artifactName,
                                        style: AppTextStyles.cardTitle.copyWith(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (location.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Icon(
                                              Icons.room_outlined,
                                              size: 13,
                                              color: AppColors.deepBurgundy.withValues(alpha: 0.7),
                                            ),
                                            const SizedBox(width: 4),
                                            Expanded(
                                              child: Text(
                                                location,
                                                style: AppTextStyles.caption.copyWith(
                                                  color: AppColors.darkBrown.withValues(alpha: 0.75),
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Icon(
                                            isVisited
                                                ? Icons.access_time_filled
                                                : (isUnavailable ? Icons.info_outline_rounded : Icons.access_time),
                                            size: 12,
                                            color: isVisited
                                                ? Colors.green.shade700
                                                : (isUnavailable
                                                    ? const Color(0xFFB45309)
                                                    : (isNextTarget
                                                        ? AppColors.deepBurgundy
                                                        : AppColors.secondaryText)),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              isVisited
                                                  ? (l10n.isEn ? 'Explored · ${_formatDate(stop['lastVisitedAt'])}' : 'Đã khám phá · ${_formatDate(stop['lastVisitedAt'])}')
                                                  : isUnavailable
                                                      ? (isExempted
                                                          ? (l10n.isEn ? 'Exempted due to maintenance' : 'Đã miễn do tạm bảo trì')
                                                          : (l10n.isEn
                                                              ? 'Under maintenance (Exempted)'
                                                              : 'Tạm bảo trì (Được miễn)${unavailableReason.isNotEmpty ? ' · $unavailableReason' : ''}'))
                                                      : (isNextTarget
                                                          ? (l10n.isEn ? 'Next suggested stop' : 'Điểm dừng kế tiếp theo gợi ý')
                                                          : (l10n.isEn ? 'Not scanned yet' : 'Chưa ghi nhận quét')),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: isVisited || isNextTarget || isUnavailable ? FontWeight.w600 : FontWeight.normal,
                                                color: isVisited
                                                    ? Colors.green.shade800
                                                    : (isUnavailable
                                                        ? const Color(0xFFB45309)
                                                        : (isNextTarget
                                                            ? AppColors.deepBurgundy
                                                            : AppColors.secondaryText)),
                                              ),
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (!isUnavailable) ...[
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Icon(
                                              isVisited
                                                  ? Icons.lock_open_rounded
                                                  : Icons.qr_code_scanner_rounded,
                                              size: 12,
                                              color: isVisited
                                                  ? Colors.green.shade700
                                                  : AppColors.deepBurgundy,
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                isVisited
                                                    ? (l10n.isEn ? 'View full guide & Ask AI' : 'Xem thuyết minh & Hỏi AI')
                                                    : (l10n.isEn ? 'Preview & Scan QR to unlock' : 'Xem vị trí & Quét QR mở khóa'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isVisited
                                                      ? Colors.green.shade800
                                                      : AppColors.deepBurgundy,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 2),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 13,
                                              color: isVisited
                                                  ? Colors.green.shade800
                                                  : AppColors.deepBurgundy,
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                if (artifact?.imageUrl.isNotEmpty == true) ...[
                                  const SizedBox(width: 10),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(VisitorRadius.md),
                                    child: Container(
                                      width: 58,
                                      height: 58,
                                      color: AppColors.antiqueIvory,
                                      child: Image.network(
                                        artifact!.imageUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => const Icon(
                                          Icons.museum_outlined,
                                          size: 24,
                                          color: AppColors.deepBurgundy,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (!isLast)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Container(
                                  margin: const EdgeInsets.only(left: 31),
                                  width: 2,
                                  height: 24,
                                  color: AppColors.mutedGold.withValues(alpha: 0.5),
                                ),
                                const SizedBox(width: 14),
                                Text(
                                  l10n.isEn ? 'Proceed to next stop' : 'Di chuyển sang điểm tiếp theo',
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.darkBrown.withValues(alpha: 0.5),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    );
                  }(),
                ],

              const SizedBox(height: 16),

              if (active) ...[
                PrimaryButton(
                  label: l10n.isEn ? 'Scan QR to Record' : 'Quét QR để ghi nhận',
                  icon: Icons.qr_code_scanner,
                  onPressed: _busy
                      ? null
                      : () async {
                          VisitorSession.activeVisit = visit;
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ArtifactQrScanner(visitId: widget.visitId),
                            ),
                          );
                          if (mounted) reload();
                        },
                ),
                const SizedBox(height: 10),
                SecondaryButton(
                  label: l10n.isEn ? 'Directions on Museum Map' : 'Chỉ đường trên sơ đồ bảo tàng',
                  icon: Icons.map_outlined,
                  onPressed: () async {
                    await _openMap(visit, nextArtifactId: progress['nextArtifactId'] as int?);
                    if (mounted) reload();
                  },
                ),
                const SizedBox(height: 10),
                if (totalCount == 0 || isAllCompleted)
                  PrimaryButton(
                    label: _busy
                        ? (l10n.isEn ? 'Completing…' : 'Đang hoàn tất…')
                        : (l10n.isEn ? 'Complete Tour & Claim Rewards' : 'Hoàn thành hành trình & Nhận thưởng'),
                    icon: Icons.emoji_events_outlined,
                    onPressed: _busy
                        ? null
                        : () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(l10n.isEn ? 'Complete this tour?' : 'Hoàn thành chuyến tham quan?'),
                                content: Text(
                                  l10n.isEn
                                      ? 'You have explored all available stops! Confirm to complete your journey, earn tour bonus points (if eligible), and check heritage badge eligibility.'
                                      : 'Bạn đã khám phá đủ các điểm dừng! Xác nhận hoàn tất để ghi nhận hoàn thành hành trình, cộng điểm thưởng (nếu đủ điều kiện) và xét cấp Huy hiệu Di sản.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(l10n.isEn ? 'Back' : 'Quay lại'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: Text(l10n.isEn ? 'Complete' : 'Hoàn thành'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm != true || !mounted) return;
                            setState(() {
                              _busy = true;
                              _error = null;
                            });
                            try {
                              final rewards = await BackendApi.request(
                                'visits/${widget.visitId}/complete',
                                method: 'POST',
                                body: {},
                              );
                              if (VisitorSession.activeVisit?['id'] == widget.visitId) {
                                VisitorSession.clear();
                              }
                              reload();
                              if (context.mounted) {
                                await showExplorationRewardsAndAwait(context, rewards);
                              }
                              if (context.mounted) {
                                await VisitCompleteFeedbackDialog.show(
                                  context,
                                  visitId: widget.visitId,
                                  museumName: museumName,
                                  startAtFeedback: true,
                                  onCompleted: reload,
                                );
                              }
                            } catch (e) {
                              if (mounted) setState(() => _error = BackendApi.formatErrorMessage(e));
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  )
                else
                  SecondaryButton(
                    label: _busy
                        ? (l10n.isEn ? 'Canceling…' : 'Đang hủy hành trình…')
                        : (effectiveTotal == 0 && visitedCount == 0
                            ? (l10n.isEn ? 'Cancel & Choose Another Tour' : 'Hủy hành trình & chọn tuyến khác')
                            : (l10n.isEn ? 'Cancel / Stop Tour Early' : 'Bận việc / Hủy hành trình đang đi')),
                    icon: Icons.cancel_outlined,
                    onPressed: _busy
                        ? null
                        : () async {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(l10n.isEn ? 'Stop tour early?' : 'Dừng / Hủy hành trình sớm?'),
                                content: Text(
                                  l10n.isEn
                                      ? 'You have explored $visitedCount/$totalCount stops. If you cancel now:\n• Points from already scanned stops are kept.\n• You will not receive the tour completion bonus points.\n• This route stays in your Saved list to revisit later.'
                                      : 'Bạn mới khám phá $visitedCount/$totalCount điểm dừng. Nếu bạn bận việc và dừng hành trình lúc này:\n• Điểm tại các trạm đã quét vẫn được giữ nguyên.\n• Không nhận được điểm thưởng hoàn thành tour.\n• Lộ trình vẫn nằm trong mục "Đã lưu" để bạn đi lại vào dịp khác.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(l10n.isEn ? 'Continue Tour' : 'Tiếp tục đi tour'),
                                  ),
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: Text(
                                      l10n.isEn ? 'Confirm Stop' : 'Xác nhận hủy tour',
                                      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                            );
                            if (confirm != true || !mounted) return;
                            setState(() {
                              _busy = true;
                              _error = null;
                            });
                            try {
                              await VisitorExperienceApi.abandonVisit(widget.visitId);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: AppColors.deepBurgundy,
                                    content: Text(
                                      l10n.isEn
                                          ? 'Tour canceled. You can start another tour anytime.'
                                          : 'Đã hủy hành trình tham quan.',
                                    ),
                                  ),
                                );
                                Navigator.of(context).pop(true);
                              }
                            } catch (e) {
                              if (mounted) setState(() => _error = BackendApi.formatErrorMessage(e));
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  ),
              ],
              if (visit['status'] == 'Completed')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: PrimaryButton(
                    label: visit['hasFeedback'] == true
                        ? (l10n.isEn ? 'View / Edit Feedback' : 'Xem / chỉnh sửa đánh giá')
                        : (l10n.isEn ? 'Rate this Visit' : 'Đánh giá chuyến tham quan'),
                    icon: Icons.star_rate_rounded,
                    onPressed: () async {
                      await openVisitFeedback(context, visit);
                      reload();
                    },
                  ),
                ),
            ],
          );
        },
      ),
    ],
    );
  }
}
