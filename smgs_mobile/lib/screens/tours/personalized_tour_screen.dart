import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/notification_item.dart';
import '../../widgets/earned_badges.dart';
import '../../widgets/visit_complete_feedback_dialog.dart';
import '../../core/localization/app_localizations.dart';
import '../../core/network/api_config.dart';
import '../../services/app_preferences.dart';
import '../../services/app_services.dart';
import '../../services/backend_api.dart';
import '../../services/notification_controller.dart';
import '../../services/personalized_tour_api.dart';
import '../../services/visitor_experience_api.dart';
import '../../widgets/backend_panel.dart';
import '../../widgets/curated_tour_recommendation_card.dart';
import '../../widgets/museum_ui.dart';
import '../../widgets/tour_duration_selector.dart';
import '../../widgets/tour_pass_gate.dart';
import '../../widgets/tour_withdrawn_dialog.dart';
import '../museum/visit_progress_screen.dart';
import '../museum/visitor_directory_screen.dart';
import '../artifact/artifact_detail_screen.dart';
import 'published_tours_screen.dart';

String _formatTime(dynamic val) {
  if (val == null) return '';
  final dt = DateTime.tryParse(val.toString());
  if (dt != null) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final mo = local.month.toString().padLeft(2, '0');
    return '$h:$m · $d/$mo';
  }
  return '';
}

String tourMinutes(num value) => value.round().toString();

Future<void> _pushTourPage(BuildContext context, Widget page) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => HeritagePaper(child: page)),
  );
}

class PersonalizedTourBuilder extends StatefulWidget {
  const PersonalizedTourBuilder({
    super.key,
    this.standalone = false,
    this.museumId = '',
  });
  final bool standalone;
  final String museumId;
  @override
  State<PersonalizedTourBuilder> createState() =>
      _PersonalizedTourBuilderState();
}

class _PersonalizedTourBuilderState extends State<PersonalizedTourBuilder> {
  late String _museumId = widget.museumId.isNotEmpty
      ? widget.museumId
      : (AppServices.catalog.museums.firstOrNull?.id ?? '');
  int _minutes = 60;
  bool _busy = false;
  String? _error;
  String? _validationError;
  final _interestInput = TextEditingController();
  final _scrollController = ScrollController();
  bool _darkStatusBarIcons = false;
  final Set<String> _selected = {};
  final Set<int> _selectedTopicIds = {};
  List<Map<String, dynamic>> _topicsMap = [];
  List<String> _topics = [];
  bool _loadingTopics = false;
  String? _topicsError;
  String? _loadedTopicsKey;
  late Future<List<Map<String, dynamic>>?> _saved;

  // Curated Recommendation (WF-02) State
  bool _isRecommendingCurated = false;
  bool _savingCuratedRoute = false;
  bool _showCustomInterestInput = false;
  bool _curatedSelectionDirty = false;
  final Set<int> _savedCuratedVersionIds = {};
  Map<String, dynamic>? _curatedRecommendation;
  String? _curatedError;
  int _activeVisitRefreshKey = 0;
  int _passRefreshToken = 0;
  StreamSubscription<NotificationItem>? _notifSub;

  String _formatSavedRouteTitle(Map<String, dynamic> p, AppLocalizations l10n) {
    final isCurated = p['_itemKind'] == 'curated_saved';
    if (isCurated) {
      return (p['title'] ?? (l10n.isEn ? 'Saved Route' : 'Lộ trình đã lưu')).toString();
    }
    final interests = (p['interests'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    if (interests.isNotEmpty) {
      final joined = interests.take(2).join(', ');
      final extra = interests.length > 2 ? ' +${interests.length - 2}' : '';
      return l10n.isEn ? 'AI Tour · $joined$extra' : 'Tour AI · $joined$extra';
    }
    final stops = (p['stops'] as List?) ?? const [];
    if (stops.isNotEmpty && stops.first is Map && stops.first['name'] != null) {
      return l10n.isEn
          ? 'AI Tour · ${stops.first['name']}'
          : 'Tour AI · ${stops.first['name']}';
    }
    return (p['museumName'] ?? (l10n.isEn ? 'AI Journey' : 'Hành trình AI cá nhân')).toString();
  }

  String _resolveArtifactImageUrl(List<dynamic>? artifactIds) {
    if (artifactIds == null || artifactIds.isEmpty) return '';
    for (final rawId in artifactIds) {
      final idStr = (rawId is Map ? rawId['artifactId'] : rawId)?.toString() ?? '';
      if (idStr.isEmpty) continue;
      final art = AppServices.catalog.artifacts
          .where((a) => a.id == idStr)
          .firstOrNull;
      if (art != null && art.imageUrl.trim().isNotEmpty) {
        return art.imageUrl.trim();
      }
    }
    final museumImg = AppServices.catalog.museums
        .where((m) => m.id == _museumId)
        .firstOrNull
        ?.imageUrl;
    return museumImg?.trim() ?? '';
  }

  Widget _buildTourThumbnail(
    String imageUrl, {
    double width = 64,
    double height = 64,
    double radius = 12,
    String fallbackArtKind = 'artifact_1',
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFFE6D8C1),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: imageUrl.isNotEmpty
            ? Image.network(
                imageUrl,
                width: width,
                height: height,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => HeritageArt(
                  kind: fallbackArtKind,
                  height: height,
                ),
              )
            : HeritageArt(
                kind: fallbackArtKind,
                height: height,
              ),
      ),
    );
  }

  Future<List<Map<String, dynamic>>?> _loadSaved() async {
    var curatedFailed = false;
    final combined = <Map<String, dynamic>>[];
    final hiddenIds = await PersonalizedTourApi.getHiddenIds();
    final selectedMid = int.tryParse(_museumId);

    try {
      final savedRoutes = await VisitorExperienceApi.getSavedRoutes(
        museumId: selectedMid,
      );
      final seenTourKeys = <String>{};
      for (final r in savedRoutes) {
        if (selectedMid != null &&
            r['museumId'] != null &&
            r['museumId'].toString() != _museumId) {
          continue;
        }
        final tourKey = '${r['tourId'] ?? r['title'] ?? ''}';
        if (hiddenIds.contains('curated:$tourKey') || hiddenIds.contains('curated_id:${r['id']}')) {
          continue;
        }
        if (seenTourKeys.add(tourKey)) {
          combined.add({...r, '_itemKind': 'curated_saved'});
        }
      }
    } catch (e) {
      debugPrint('Load savedRoutes failed: $e');
      curatedFailed = true;
    }

    try {
      final aiSaved = await PersonalizedTourApi.saved();
      for (final p in aiSaved) {
        if (selectedMid != null &&
            p['museumId'] != null &&
            p['museumId'].toString() != _museumId) {
          continue;
        }
        combined.add({...p, '_itemKind': 'ai_saved'});
      }
    } catch (e) {
      debugPrint('Load aiSaved failed: $e');
      if (curatedFailed) return null;
    }

    return combined;
  }

  @override
  void initState() {
    super.initState();
    _saved = _loadSaved();
    _loadTopics(notifyStart: false);
    _scrollController.addListener(_onScrollChanged);
    _notifSub = NotificationController.instance.onNewNotification.listen((item) {
      if (!mounted) return;
      if (item.type == 'TOUR_ARTIFACT_MAINTENANCE' ||
          item.type == 'TOUR_WITHDRAWN' ||
          item.type == 'GALLERY_CLOSED' ||
          item.type == 'GALLERY_REOPENED') {
        setState(() {
          _activeVisitRefreshKey++;
          _saved = _loadSaved();
        });
        if (item.type == 'TOUR_WITHDRAWN') {
          unawaited(_handleRealtimeTourWithdrawnPopup(item));
        }
      }
    });
  }

  int? _lastHandledWithdrawnNotifId;

  Future<void> _handleRealtimeTourWithdrawnPopup(NotificationItem item) async {
    if (!mounted) return;
    if (_lastHandledWithdrawnNotifId == item.id) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;

    final actionUrl = (item.actionUrl ?? '').trim();
    if (!actionUrl.startsWith('/visits/')) return;
    final visitId = int.tryParse(actionUrl.split('/').last);
    if (visitId == null) return;

    _lastHandledWithdrawnNotifId = item.id;
    try {
      final visit = await VisitorExperienceApi.getVisit(visitId);
      if (!mounted || visit == null) return;
      if (visit['status'] == 'InProgress') return;
      if (visit['endReason']?.toString() != 'ended_by_museum') return;

      final tourId = visit['tourId'] as int?;
      var hasLatestPublicTour = false;
      String? latestTourTitle;
      if (tourId != null) {
        try {
          final latestTour = await BackendApi.request('tours/$tourId');
          if (latestTour is Map &&
              (latestTour['operationalStatus']?.toString().toLowerCase() ??
                      'active') !=
                  'archived') {
            hasLatestPublicTour = true;
            latestTourTitle = latestTour['title']?.toString();
          }
        } catch (_) {}
      }
      if (!mounted) return;
      final currentRoute = ModalRoute.of(context);
      if (currentRoute != null && !currentRoute.isCurrent) return;

      final action = await showTourWithdrawnDialog(
        context,
        l10n: context.l10n,
        hasLatestPublicTour: hasLatestPublicTour && tourId != null,
        isFromActiveVisit: true,
        latestTourTitle: latestTourTitle,
      );
      if (!mounted) return;
      if (action == TourWithdrawnDialogAction.openLatest && tourId != null) {
        await _pushTourPage(
          context,
          PublishedTourDetailScreen(tourId: tourId),
        );
        if (mounted) {
          final nextSaved = _loadSaved();
          setState(() {
            _saved = nextSaved;
            _activeVisitRefreshKey++;
            _passRefreshToken++;
          });
        }
      }
    } catch (_) {}
  }

  void _onScrollChanged() {
    final shouldUseDark = _scrollController.hasClients && _scrollController.offset > 170;
    if (shouldUseDark != _darkStatusBarIcons) {
      setState(() => _darkStatusBarIcons = shouldUseDark);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScrollChanged);
    _scrollController.dispose();
    _notifSub?.cancel();
    _interestInput.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant PersonalizedTourBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.museumId != widget.museumId && widget.museumId.isNotEmpty) {
      setState(() {
        _museumId = widget.museumId;
        _topics = [];
        _topicsMap = [];
        _topicsError = null;
        _loadedTopicsKey = null;
        _selected.clear();
        _selectedTopicIds.clear();
        _curatedRecommendation = null;
        _curatedSelectionDirty = false;
        _curatedError = null;
        _validationError = null;
        _error = null;
        _passRefreshToken++;
        _saved = _loadSaved();
      });
      _loadTopics();
    }
  }

  Future<void> _loadTopics({bool notifyStart = true}) async {
    final id = int.tryParse(_museumId);
    if (id == null) return;
    final requestMuseumId = id.toString();
    final requestKey = '$requestMuseumId:${AppPreferences.instance.language}';

    if (notifyStart && mounted) {
      setState(() {
        _loadingTopics = true;
        _topicsError = null;
      });
    } else {
      _loadingTopics = true;
      _topicsError = null;
    }

    var primarySucceeded = false;
    try {
      final rows = await VisitorExperienceApi.getMuseumTopics(
        id,
        throwOnError: true,
      );
      primarySucceeded = true;
      if (mounted && _museumId == requestMuseumId && rows.isNotEmpty) {
        setState(() {
          _topicsMap = rows;
          _topics = rows
              .map((r) => (r['name'] ?? '').toString().trim())
              .where((n) => n.isNotEmpty)
              .toList();
          _loadingTopics = false;
          _topicsError = null;
          _loadedTopicsKey = requestKey;
        });
        return;
      }
    } catch (_) {}

    try {
      final rows = await PersonalizedTourApi.interests(id);
      if (mounted && _museumId == requestMuseumId) {
        setState(() {
          _topicsMap = rows;
          _topics = rows
              .map((r) => (r['name'] ?? '').toString().trim())
              .where((n) => n.isNotEmpty)
              .toList();
          _loadingTopics = false;
          _topicsError = null;
          _loadedTopicsKey = requestKey;
        });
      }
    } catch (e) {
      if (mounted && _museumId == requestMuseumId) {
        setState(() {
          _topicsMap = [];
          _topics = [];
          _loadingTopics = false;
          if (primarySucceeded) {
            _topicsError = null;
            _loadedTopicsKey = requestKey;
          } else {
            _topicsError = BackendApi.formatErrorMessage(e);
            _loadedTopicsKey = null;
          }
        });
      }
    }
  }

  bool _validateInputs(AppLocalizations l10n) {
    if (_selected.isEmpty && _selectedTopicIds.isEmpty) {
      setState(() {
        _validationError = l10n.isEn
            ? 'Please select at least one topic of interest.'
            : 'Vui lòng chọn ít nhất một chủ đề bạn quan tâm.';
      });
      return false;
    }
    setState(() => _validationError = null);
    return true;
  }

  Future<void> _onRecommendCurated(int museumId, AppLocalizations l10n) async {
    if (!_validateInputs(l10n)) return;
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: museumId,
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    setState(() {
      _isRecommendingCurated = true;
      _curatedError = null;
    });
    try {
      final res = await VisitorExperienceApi.recommendCuratedTour(
        museumId: museumId,
        availableMinutes: _minutes,
        topicIds: _selectedTopicIds.toList(),
      );
      final recArtifactIds = <dynamic>[
        for (final rec in ((res['recommendations'] as List?) ?? const []))
          if (rec is Map && rec['artifactIds'] is List)
            ...(rec['artifactIds'] as List),
        if (res['fallbackSuggestion'] is Map &&
            res['fallbackSuggestion']['artifactIds'] is List)
          ...(res['fallbackSuggestion']['artifactIds'] as List),
      ];
      if (recArtifactIds.isNotEmpty) {
        try {
          await AppServices.ensureArtifactsLoaded(recArtifactIds);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _curatedRecommendation = res;
          _curatedSelectionDirty = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _curatedError = BackendApi.formatErrorMessage(e));
      }
    } finally {
      if (mounted) {
        setState(() => _isRecommendingCurated = false);
      }
    }
  }

  Future<void> _onGenerateAITour(int museumId, AppLocalizations l10n) async {
    if (!_validateInputs(l10n)) return;
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: museumId,
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    await _run(() async {
      final result = await PersonalizedTourApi.recommend(
        museumId,
        _minutes,
        _selected,
      );
      if (!mounted) return;
      await _pushTourPage(
        context,
        PersonalizedTourDetailScreen(plan: result, isNewlyGenerated: true),
      );
      if (mounted) {
        setState(() {
          _saved = _loadSaved();
        });
      }
    });
  }

  Future<void> _startCuratedVisit(
    int museumId,
    int tourId, {
    int? tourVersionId,
  }) async {
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: museumId,
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Tự động lưu vào Hành trình cá nhân đã lưu khi khách bấm Bắt đầu hành trình
      try {
        int? resolvedVersionId = tourVersionId;
        if (resolvedVersionId == null) {
          final verRes = await BackendApi.request('tours/$tourId/public-version');
          resolvedVersionId = verRes['id'] as int?;
        }
        if (resolvedVersionId != null) {
          final savedRoute = await VisitorExperienceApi.saveRoute(
            tourVersionId: resolvedVersionId,
            availableMinutes: _minutes,
            topicIds: _selectedTopicIds.toList(),
          );
          await PersonalizedTourApi.unhideSavedId('curated:$tourId');
          if (savedRoute['id'] != null) {
            await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
          }
          if (mounted) {
            final nextSaved = _loadSaved();
            setState(() {
              _saved = nextSaved;
            });
          }
        }
      } catch (_) {}

      final visit = await VisitorExperienceApi.startVisit(
        museumId,
        tourId: tourId,
      );
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VisitProgressScreen(
              visitId: visit['id'] as int,
            ),
          ),
        );
        if (mounted) {
          final nextSaved = _loadSaved();
          setState(() {
            _saved = nextSaved;
            _activeVisitRefreshKey++;
            _passRefreshToken++;
          });
        }
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      if (msg.contains('đang có lượt tham quan')) {
        try {
          final list = await BackendApi.list('visits/me?status=InProgress');
          final active = list.firstWhere(
            (v) => v['museumId'] == museumId,
            orElse: () => list.isNotEmpty ? list.first : <String, dynamic>{},
          );
          if (active.isNotEmpty && mounted) {
            await _showCuratedVisitConflictDialog(museumId, tourId, active);
            return;
          }
        } catch (e) {
          debugPrint('Auto saveRoute failed: $e');
        }
      }
      if (mounted) setState(() => _error = msg);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveRecommendedCuratedRoute(
    int tourId,
    int? tourVersionId,
  ) async {
    if (_savingCuratedRoute) return;
    setState(() {
      _savingCuratedRoute = true;
      _error = null;
    });
    try {
      int? resolvedVersionId = tourVersionId;
      if (resolvedVersionId == null) {
        final verRes = await BackendApi.request('tours/$tourId/public-version');
        resolvedVersionId = verRes['id'] as int?;
      }
      if (resolvedVersionId == null) {
        throw Exception('Không xác định được phiên bản tuyến để lưu.');
      }
      final savedRoute = await VisitorExperienceApi.saveRoute(
        tourVersionId: resolvedVersionId,
        availableMinutes: _minutes,
        topicIds: _selectedTopicIds.toList(),
      );
      await PersonalizedTourApi.unhideSavedId('curated:$tourId');
      if (savedRoute['id'] != null) {
        await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
      }
      if (!mounted) return;
      final nextSaved = _loadSaved();
      setState(() {
        _savedCuratedVersionIds.add(resolvedVersionId!);
        _saved = nextSaved;
      });
      final isEn = context.l10n.isEn;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Saved to your Saved Journeys.'
                : 'Đã lưu lộ trình vào mục Hành trình đã lưu.',
          ),
          backgroundColor: AppColors.deepBurgundy,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = BackendApi.formatErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _savingCuratedRoute = false);
    }
  }

  Future<void> _showCuratedVisitConflictDialog(
    int museumId,
    int tourId,
    Map<String, dynamic> active,
  ) async {
    final isEn = AppPreferences.instance.language == 'en';
    final activeId = active['id'] as int;
    final museumName = AppServices.catalog.museumName(museumId.toString());

    // If the active visit is already for this exact tour, just open it directly!
    if (active['tourId'] == tourId) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VisitProgressScreen(visitId: activeId),
        ),
      );
      if (mounted) {
        final nextSaved = _loadSaved();
        setState(() {
          _activeVisitRefreshKey++;
          _saved = nextSaved;
        });
      }
      return;
    }

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(VisitorRadius.xxl)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.route_rounded,
                      color: AppColors.deepBurgundy,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn ? 'Ongoing Tour Detected' : 'Đang có hành trình diễn ra',
                          style: AppTextStyles.cardTitle.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.darkBrown,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          museumName,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: VisitorColors.surface1,
                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                  border: Border.all(
                    color: AppColors.mutedGold.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  isEn
                      ? 'You are currently walking another tour at $museumName. Would you like to continue your active tour, or switch to this new journey?'
                      : 'Bạn đang có một hành trình khác chưa kết thúc tại $museumName. Bạn muốn tiếp tục hành trình đang đi hay chuyển sang hành trình mới này?',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.darkBrown,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.deepBurgundy,
                    foregroundColor: AppColors.antiqueIvory,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'continue'),
                  icon: const Icon(Icons.navigation_rounded, size: 19),
                  label: Text(
                    isEn ? 'Continue Current Tour' : 'Tiếp tục hành trình đang đi',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 46,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.deepBurgundy,
                    side: BorderSide(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'end_and_start'),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 19),
                  label: Text(
                    isEn ? 'Cancel Current & Start This Tour' : 'Hủy tour cũ & Bắt đầu hành trình này',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null || action == 'cancel') return;
    if (action == 'continue') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VisitProgressScreen(visitId: activeId),
        ),
      );
      if (mounted) {
        final nextSaved = _loadSaved();
        setState(() {
          _activeVisitRefreshKey++;
          _saved = nextSaved;
        });
      }
    } else if (action == 'end_and_start') {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await VisitorExperienceApi.abandonVisit(activeId);
        VisitorSession.clear();
        try {
          final verRes = await BackendApi.request('tours/$tourId/public-version');
          final resolvedVersionId = verRes['id'] as int?;
          if (resolvedVersionId != null) {
            final savedRoute = await VisitorExperienceApi.saveRoute(
              tourVersionId: resolvedVersionId,
              availableMinutes: _minutes,
              topicIds: _selectedTopicIds.toList(),
            );
            await PersonalizedTourApi.unhideSavedId('curated:$tourId');
            if (savedRoute['id'] != null) {
              await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
            }
          }
        } catch (e) {
          debugPrint('Auto saveRoute failed: $e');
        }
        final newVisit = await VisitorExperienceApi.startVisit(
          museumId,
          tourId: tourId,
        );
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VisitProgressScreen(visitId: newVisit['id'] as int),
          ),
        );
        if (mounted) {
          final nextSaved = _loadSaved();
          setState(() {
            _activeVisitRefreshKey++;
            _saved = nextSaved;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() => _error = BackendApi.formatErrorMessage(e));
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _openOrStartSavedCuratedRoute(Map<String, dynamic> savedRoute) async {
    final museumId = (savedRoute['museumId'] as int?) ?? int.tryParse(_museumId);
    final tourId = savedRoute['tourId'] as int?;
    if (museumId == null || tourId == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final activeVisits = await BackendApi.list('visits/me?status=InProgress');
      final active = activeVisits.cast<Map<String, dynamic>>().firstWhere(
        (v) => v['museumId'] == museumId && v['tourId'] == tourId,
        orElse: () => <String, dynamic>{},
      );

      if (active.isNotEmpty) {
        final activeId = active['id'] as int;
        if (mounted) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => VisitProgressScreen(visitId: activeId),
            ),
          );
          if (mounted) {
            final nextSaved = _loadSaved();
            setState(() {
                            _saved = nextSaved;
              _activeVisitRefreshKey++;
            });
          }
        }
        return;
      }

      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => PublishedTourDetailScreen(
              tourId: tourId,
              savedRoute: savedRoute,
            ),
          ),
        );
        if (mounted) {
          final nextSaved = _loadSaved();
          setState(() {
            _saved = nextSaved;
            _activeVisitRefreshKey++;
            _passRefreshToken++;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = BackendApi.formatErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openOrStartSavedAiRoute(Map<String, dynamic> plan) async {
    final museumId = (plan['museumId'] as int?) ?? int.tryParse(_museumId);
    final planId = plan['id']?.toString();

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (museumId != null && planId != null && planId.isNotEmpty) {
        final activeVisits = await BackendApi.list('visits/me?status=InProgress');
        final active = activeVisits.cast<Map<String, dynamic>>().firstWhere(
          (v) => v['museumId'] == museumId && v['personalizedTourId']?.toString() == planId,
          orElse: () => <String, dynamic>{},
        );
        if (active.isNotEmpty) {
          final activeId = active['id'] as int;
          if (mounted) {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => VisitProgressScreen(visitId: activeId),
              ),
            );
            if (mounted) {
              final nextSaved = _loadSaved();
              setState(() {
                _saved = nextSaved;
                _activeVisitRefreshKey++;
              });
            }
          }
          return;
        }
      }

      if (mounted) {
        await _pushTourPage(context, PersonalizedTourDetailScreen(plan: plan));
        if (mounted) {
          final nextSaved = _loadSaved();
          setState(() {
            _saved = nextSaved;
            _activeVisitRefreshKey++;
            _passRefreshToken++;
          });
        }
      }
    } catch (_) {
      if (mounted) {
        await _pushTourPage(context, PersonalizedTourDetailScreen(plan: plan));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = BackendApi.formatErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addInterest() {
    final isEn = AppPreferences.instance.language == 'en';
    final value = _interestInput.text.trim();
    if (value.length < 2 || value.length > 80 || _selected.length >= 8) {
      setState(
        () => _error = isEn
            ? 'Enter interest from 2 to 80 characters, maximum 8 items.'
            : 'Nhập sở thích từ 2 đến 80 ký tự, tối đa 8 lựa chọn.',
      );
      return;
    }
    setState(() {
      _selected.add(value);
      if (_curatedRecommendation != null) _curatedSelectionDirty = true;
      _error = null;
      _interestInput.clear();
    });
  }

  Future<void> _completeActiveVisit(
    BuildContext context,
    AppLocalizations l10n,
    int visitId,
    VoidCallback onDone, {
    int? visitMuseumId,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final rewards = await VisitorExperienceApi.completeVisit(visitId);
      if (context.mounted && rewards.isNotEmpty) {
        await showExplorationRewardsAndAwait(context, rewards);
      }
      if (context.mounted) {
        final targetMuseumId = (visitMuseumId ?? _museumId).toString();
        await VisitCompleteFeedbackDialog.show(
          context,
          visitId: visitId,
          museumName: AppServices.catalog.museumName(targetMuseumId),
          startAtFeedback: true,
        );
      }
      if (mounted) {
        final nextSaved = _loadSaved();
        setState(() {
          _saved = nextSaved;
          _activeVisitRefreshKey++;
        });
      }
      onDone();
    } catch (e) {
      if (mounted) {
        setState(() => _error = BackendApi.formatErrorMessage(e));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_museumId.isEmpty && AppServices.catalog.museums.isNotEmpty) {
      _museumId = AppServices.catalog.museums.first.id;
    }
    final id = int.tryParse(_museumId);
    final expectedTopicsKey = id == null ? null : '$id:${l10n.locale.languageCode}';
    if (expectedTopicsKey != null &&
        _loadedTopicsKey != expectedTopicsKey &&
        !_loadingTopics &&
        _topicsError == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _loadedTopicsKey != expectedTopicsKey &&
            !_loadingTopics &&
            _topicsError == null) {
          _loadTopics();
        }
      });
    }

    final topInset = MediaQuery.paddingOf(context).top;
    final content = AnnotatedRegion<SystemUiOverlayStyle>(
      value: _darkStatusBarIcons
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: Colors.white,
        child: Stack(
          children: [
            SingleChildScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.only(bottom: widget.standalone ? 40 : 120),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: BackendPanel(
                    resourceKey: 'active-visit-hub:$_activeVisitRefreshKey:$_museumId',
                    load: () async {
                      try {
                        final list = (await BackendApi.list('visits/me?status=InProgress')).cast<Map<String, dynamic>>();
                        if (list.isEmpty) return <Map<String, dynamic>>[];
                        final matchedCurrent = _museumId.isEmpty
                            ? Map<String, dynamic>.from(list.first)
                            : list
                                .where((item) => item['museumId']?.toString() == _museumId)
                                .map((item) => Map<String, dynamic>.from(item))
                                .firstOrNull;
                        if (matchedCurrent == null) {
                          return [
                            {
                              'otherMuseumVisit': Map<String, dynamic>.from(list.first),
                            }
                          ];
                        }
                        final v = matchedCurrent;
                        final visitId = v['id'] as int;

                        Map<String, dynamic>? progress;
                        try {
                          progress = await VisitorExperienceApi.progress(visitId);
                        } catch (e) {
                          debugPrint('Load progress failed: $e');
                        }

                        final progressTitle = progress?['tourTitle']?.toString().trim() ?? '';
                        if (progressTitle.isNotEmpty) {
                          v['_resolvedTourTitle'] = progressTitle;
                        }
                        final tourId = (progress?['tourId'] ?? v['tourId']) as int?;
                        if (tourId != null && progressTitle.isEmpty) {
                          try {
                            final tour = await BackendApi.request('tours/$tourId');
                            if (tour is Map && tour['title'] != null) {
                              v['_resolvedTourTitle'] = tour['title'].toString();
                              if (tour['description'] != null) {
                                v['_resolvedTourDesc'] = tour['description'].toString();
                              }
                            }
                          } catch (e) {
                            debugPrint('Load tour title failed: $e');
                          }
                        }

                        return [
                          {
                            'visit': v,
                            'progress': progress,
                          }
                        ];
                      } catch (_) {
                        return <Map<String, dynamic>>[];
                      }
                    },
                    builder: (data, reload) {
                      final activeList = (data as List).cast<Map<String, dynamic>>();
                      if (activeList.isNotEmpty && activeList.first['visit'] is Map<String, dynamic>) {
                        final item = activeList.first;
                        final visit = item['visit'] as Map<String, dynamic>;
                        final progress = item['progress'] as Map<String, dynamic>?;
                        return _buildTripFocusHub(context, l10n, visit, progress, reload);
                      }
                      final otherVisit = activeList.isNotEmpty
                          ? activeList.first['otherMuseumVisit'] as Map<String, dynamic>?
                          : null;
                      return _buildTourDiscoveryBuilder(
                        context,
                        l10n,
                        id,
                        otherMuseumVisit: otherVisit,
                      );
                    },
                  ),
                ),
              ),
            ),
            if (topInset > 0)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _darkStatusBarIcons ? 1 : 0,
                    duration: HeritageMotion.fast,
                    curve: HeritageMotion.curve,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          height: topInset,
                          color: Colors.white,
                        ),
                        Container(
                          height: 10,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.white,
                                Colors.white.withValues(alpha: 0.0),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    if (widget.standalone) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: content,
      );
    }
    return content;
  }

  Widget _buildTripFocusHub(
    BuildContext context,
    AppLocalizations l10n,
    Map<String, dynamic> visit,
    Map<String, dynamic>? progress,
    VoidCallback reload,
  ) {
    final visitId = visit['id'] as int;
    final museumId = visit['museumId'] as int;
    final museumName = AppServices.catalog.museumName(museumId.toString());
    final tourTitle = (visit['_resolvedTourTitle'] ?? progress?['tourTitle'] ?? visit['tourTitle'] ?? '').toString();
    final isAiTour = visit['personalizedTourId'] != null;

    final stops = (progress?['stops'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final visitedCount = stops.where((s) {
      final st = (s['stopStatus'] ?? '').toString().toLowerCase();
      return st == 'visited' || (st.isEmpty && s['lastVisitedAt'] != null);
    }).length;
    final totalCount = stops.length;
    final unavailableCount = (progress?['unavailableStopCount'] as num?)?.toInt() ??
        stops.where((s) {
          final st = (s['stopStatus'] ?? '').toString().toLowerCase();
          return st == 'unavailable' || st == 'exempted' || s['isAvailable'] == false;
        }).length;
    final effectiveTotal = (totalCount - unavailableCount).clamp(0, totalCount);
    final progressRatio = effectiveTotal > 0 ? (visitedCount / effectiveTotal).clamp(0.0, 1.0) : 0.0;

    final nextArtifactId = progress?['nextArtifactId'];
    var nextStopIndex = nextArtifactId != null
        ? stops.indexWhere((s) => s['artifactId']?.toString() == nextArtifactId.toString())
        : -1;
    if (nextStopIndex == -1) {
      nextStopIndex = stops.indexWhere((s) {
        final st = (s['stopStatus'] ?? '').toString().toLowerCase();
        final isUnavailable = st == 'unavailable' || st == 'exempted' || s['isAvailable'] == false;
        final isVisited = st == 'visited' || (st.isEmpty && s['lastVisitedAt'] != null);
        return !isVisited && !isUnavailable;
      });
    }
    final hasNextStop = nextStopIndex != -1;
    final nextStop = hasNextStop ? stops[nextStopIndex] : null;

    String nextArtifactName = '';
    String nextLocation = '';
    if (nextStop != null) {
      final artId = nextStop['artifactId'];
      final catalogArtifact = AppServices.catalog.artifacts
          .where((a) => a.id == artId?.toString())
          .firstOrNull;
      nextArtifactName = (nextStop['artifactName'] ?? nextStop['title'] ?? '').toString();
      if (nextArtifactName.isEmpty) {
        nextArtifactName = catalogArtifact?.name ??
            (l10n.isEn ? 'Artifact #$artId' : 'Hiện vật #$artId');
      }
      final room = (nextStop['roomName'] ?? nextStop['zoneName'] ?? '').toString();
      final floor = nextStop['floor'] != null
          ? (l10n.isEn ? 'Floor ${nextStop['floor']}' : 'Tầng ${nextStop['floor']}')
          : '';
      nextLocation = [if (room.isNotEmpty) room, if (floor.isNotEmpty) floor].join(' · ');
      if (nextLocation.isEmpty && catalogArtifact != null && catalogArtifact.location.trim().isNotEmpty) {
        nextLocation = catalogArtifact.location.trim();
      }
    }

    final isAllCompleted = effectiveTotal > 0 && visitedCount >= effectiveTotal && visitedCount >= 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildEditorialHero(
          context,
          l10n,
          museumId,
          isActiveVisit: true,
        ),
        Transform.translate(
          offset: const Offset(0, -24),
          child: Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            padding: const EdgeInsets.only(top: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: const Color(0xFFEADFD4)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2B1612).withValues(alpha: 0.09),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                        BoxShadow(
                          color: const Color(0xFF2B1612).withValues(alpha: 0.04),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // TOP BAND: Deep Heritage Burgundy Boarding Header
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
                                right: -26,
                                top: -34,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 132,
                                    height: 132,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withValues(alpha: 0.045),
                                      border: Border.all(
                                        color: const Color(0xFFE7C896).withValues(alpha: 0.16),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 8,
                                bottom: -44,
                                child: IgnorePointer(
                                  child: Container(
                                    width: 96,
                                    height: 96,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: const Color(0xFFE7C896).withValues(alpha: 0.05),
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    // Live Status Pill + Started Timestamp
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(alpha: 0.13),
                                            borderRadius: BorderRadius.circular(VisitorRadius.full),
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.2),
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
                                                  color: const Color(0xFF4ADE80),
                                                  boxShadow: [
                                                    BoxShadow(
                                                      color: const Color(0xFF4ADE80).withValues(alpha: 0.55),
                                                      blurRadius: 6,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Flexible(
                                                child: Text(
                                                  l10n.isEn ? 'IN PROGRESS' : 'ĐANG THAM QUAN',
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: 0.8,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (visit['startedAt'] != null)
                                          Text(
                                            _formatTime(visit['startedAt']),
                                            style: AppTextStyles.caption.copyWith(
                                              color: Colors.white.withValues(alpha: 0.78),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),

                                    // Main Tour Title + Museum + Gold Progress Badge
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.center,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                crossAxisAlignment: CrossAxisAlignment.center,
                                                children: [
                                                  if (isAiTour) ...[
                                                    const Icon(
                                                      Icons.auto_awesome_rounded,
                                                      size: 17,
                                                      color: Color(0xFFE8C996),
                                                    ),
                                                    const SizedBox(width: 6),
                                                  ],
                                                  Expanded(
                                                    child: Text(
                                                      isAiTour
                                                          ? (l10n.isEn ? 'AI Personalized Journey' : 'Hành trình cá nhân AI')
                                                          : (tourTitle.isNotEmpty
                                                              ? tourTitle
                                                              : (l10n.isEn ? 'Museum Curated Tour' : 'Hành trình bảo tàng')),
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: AppTextStyles.sectionTitle.copyWith(
                                                        fontSize: 20,
                                                        fontWeight: FontWeight.w700,
                                                        color: Colors.white,
                                                        height: 1.22,
                                                        letterSpacing: -0.25,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 5),
                                              Row(
                                                children: [
                                                  const Icon(
                                                    Icons.account_balance_outlined,
                                                    size: 13.5,
                                                    color: Color(0xFFE8C996),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Expanded(
                                                    child: Text(
                                                      museumName,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: AppTextStyles.caption.copyWith(
                                                        fontSize: 12.5,
                                                        color: Colors.white.withValues(alpha: 0.84),
                                                        fontWeight: FontWeight.w500,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (totalCount > 0) ...[
                                          const SizedBox(width: 12),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(alpha: 0.11),
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(
                                                color: const Color(0xFFE8C996).withValues(alpha: 0.32),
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
                                                    fontFeatures: [FontFeature.tabularFigures()],
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '$visitedCount/${unavailableCount > 0 ? effectiveTotal : totalCount} ${l10n.isEn ? 'stops' : 'trạm'}',
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: Colors.white.withValues(alpha: 0.82),
                                                    fontFeatures: const [FontFeature.tabularFigures()],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),

                                    // Champagne-Gold Progress Bar
                                    if (totalCount > 0) ...[
                                      const SizedBox(height: 15),
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(VisitorRadius.full),
                                        child: LinearProgressIndicator(
                                          value: progressRatio,
                                          minHeight: 5.5,
                                          backgroundColor: Colors.white.withValues(alpha: 0.18),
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
                                                ? 'Explored $visitedCount / $effectiveTotal active stops ($unavailableCount exempted)'
                                                : 'Đã khám phá $visitedCount / $effectiveTotal trạm khả dụng ($unavailableCount trạm tạm bảo trì được miễn)')
                                            : (l10n.isEn
                                                ? 'Explored $visitedCount of $totalCount stops'
                                                : 'Đã khám phá $visitedCount / $totalCount điểm dừng'),
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: unavailableCount > 0
                                              ? const Color(0xFFFDE68A)
                                              : Colors.white.withValues(alpha: 0.78),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // LOWER BODY: Crisp White Next-Stop Spotlight & Primary CTA
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (unavailableCount > 0 && hasNextStop) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(
                                        Icons.build_circle_outlined,
                                        size: 15,
                                        color: Color(0xFFB45309),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          l10n.isEn
                                              ? '$unavailableCount stop(s) under maintenance — automatically exempted.'
                                              : 'Có $unavailableCount trạm tạm bảo trì — đã tự động miễn quét.',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF92400E),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],

                              // Next Stop / Status Tile
                              Material(
                                color: isAllCompleted
                                    ? const Color(0xFFF1F8E9)
                                    : (!hasNextStop
                                        ? const Color(0xFFFFFBEB)
                                        : const Color(0xFFFBF7F2)),
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () async {
                                    await Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => VisitProgressScreen(visitId: visitId),
                                      ),
                                    );
                                    reload();
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: isAllCompleted
                                            ? const Color(0xFFAED581)
                                            : (!hasNextStop
                                                ? const Color(0xFFFCD34D)
                                                : const Color(0xFFEADFD4)),
                                      ),
                                    ),
                                    child: isAllCompleted
                                        ? Row(
                                            children: [
                                              Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFDCEDC8),
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: const Icon(
                                                  Icons.emoji_events_rounded,
                                                  size: 21,
                                                  color: Color(0xFF2E7D32),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Text(
                                                  l10n.isEn
                                                      ? 'Congratulations! You have completed all stops in this journey.'
                                                      : 'Chúc mừng! Bạn đã khám phá toàn bộ các điểm dừng trong hành trình.',
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF2E7D32),
                                                    height: 1.35,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        : !hasNextStop
                                            ? Row(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Container(
                                                    width: 40,
                                                    height: 40,
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFFFEF3C7),
                                                      borderRadius: BorderRadius.circular(12),
                                                    ),
                                                    child: const Icon(
                                                      Icons.build_circle_outlined,
                                                      size: 20,
                                                      color: Color(0xFFB45309),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Text(
                                                      l10n.isEn
                                                          ? 'No remaining active stops are available (all remaining stops are currently under maintenance). Open Journey Progress for details.'
                                                          : 'Hiện không còn trạm dừng khả dụng (các trạm còn lại đang tạm bảo trì). Bạn có thể mở Xem hành trình để kiểm tra hoặc kết thúc lượt đi.',
                                                      style: const TextStyle(
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.w600,
                                                        color: Color(0xFF92400E),
                                                        height: 1.4,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : Row(
                                                children: [
                                                  Container(
                                                    width: 42,
                                                    height: 42,
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFFF3E7DA),
                                                      borderRadius: BorderRadius.circular(12),
                                                      border: Border.all(
                                                        color: const Color(0xFFE4D3C0),
                                                      ),
                                                    ),
                                                    child: const Icon(
                                                      Icons.place_outlined,
                                                      size: 21,
                                                      color: Color(0xFF5E2323),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          l10n.isEn
                                                              ? 'NEXT STOP · #${nextStopIndex + 1}'
                                                              : 'TRẠM TIẾP THEO · #${nextStopIndex + 1}',
                                                          style: const TextStyle(
                                                            fontSize: 10.5,
                                                            fontWeight: FontWeight.w800,
                                                            color: Color(0xFF5E2323),
                                                            letterSpacing: 0.7,
                                                          ),
                                                        ),
                                                        const SizedBox(height: 2),
                                                        Text(
                                                          nextArtifactName.isNotEmpty
                                                              ? nextArtifactName
                                                              : (l10n.isEn ? 'Scan next exhibit QR' : 'Quét QR trạm kế tiếp'),
                                                          maxLines: 2,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: AppTextStyles.cardTitle.copyWith(
                                                            fontSize: 15,
                                                            fontWeight: FontWeight.w700,
                                                            color: const Color(0xFF1F1A18),
                                                            height: 1.25,
                                                          ),
                                                        ),
                                                        if (nextLocation.isNotEmpty) ...[
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            nextLocation,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: AppTextStyles.caption.copyWith(
                                                              fontSize: 12,
                                                              color: const Color(0xFF6E6560),
                                                              fontWeight: FontWeight.w500,
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  const Icon(
                                                    Icons.chevron_right_rounded,
                                                    size: 20,
                                                    color: Color(0xFF9C857A),
                                                  ),
                                                ],
                                              ),
                                  ),
                                ),
                              ),

                              // Primary Continue Navigation / Complete Button
                              const SizedBox(height: 14),
                              Container(
                                height: 50,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  gradient: isAllCompleted
                                      ? const LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [Color(0xFF348E39), Color(0xFF256D29)],
                                        )
                                      : const LinearGradient(
                                          begin: Alignment.topCenter,
                                          end: Alignment.bottomCenter,
                                          colors: [Color(0xFF6F2A2A), Color(0xFF531D1D)],
                                        ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: (isAllCompleted
                                              ? const Color(0xFF256D29)
                                              : const Color(0xFF531D1D))
                                          .withValues(alpha: 0.24),
                                      blurRadius: 14,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.transparent,
                                    shadowColor: Colors.transparent,
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    padding: const EdgeInsets.symmetric(horizontal: 18),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: isAllCompleted
                                      ? () => _completeActiveVisit(
                                            context,
                                            l10n,
                                            visitId,
                                            reload,
                                            visitMuseumId: museumId,
                                          )
                                      : () async {
                                          await Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => VisitProgressScreen(visitId: visitId),
                                            ),
                                          );
                                          reload();
                                        },
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (isAllCompleted) ...[
                                        const Icon(Icons.emoji_events_outlined, size: 19),
                                        const SizedBox(width: 8),
                                      ],
                                      Flexible(
                                        child: Text(
                                          isAllCompleted
                                              ? (l10n.isEn ? 'Complete Tour & Claim Rewards' : 'Hoàn thành hành trình & Nhận thưởng')
                                              : (l10n.isEn ? 'View Journey' : 'Xem hành trình'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.1,
                                          ),
                                        ),
                                      ),
                                      if (!isAllCompleted) ...[
                                        const SizedBox(width: 8),
                                        const Icon(Icons.arrow_forward_rounded, size: 18),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

        const SizedBox(height: 26),

        // Secondary: Other Curated Routes Preview (Edge-to-Edge)
        _buildOfficialToursCarousel(context, l10n, museumId, isPreviewForNextVisit: true),

        const SizedBox(height: 24),

        // Saved Journeys
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _buildSavedRoutesSection(context, l10n),
        ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openMuseumPickerSheet(BuildContext context, AppLocalizations l10n) {
    final museums = AppServices.catalog.museums;
    if (museums.isEmpty || _busy) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.isEn ? 'Select Museum' : 'Chọn bảo tàng',
                style: AppTextStyles.sectionTitle.copyWith(fontSize: 19),
              ),
              const SizedBox(height: 14),
              ...museums.map((m) {
                final selected = m.id == _museumId;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: selected ? VisitorColors.surface1 : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        if (m.id == _museumId) return;
                        setState(() {
                          _museumId = m.id;
                          _topics = [];
                          _topicsMap = [];
                          _topicsError = null;
                          _loadedTopicsKey = null;
                          _loadingTopics = false;
                          _selected.clear();
                          _selectedTopicIds.clear();
                          _curatedRecommendation = null;
                          _curatedSelectionDirty = false;
                          _curatedError = null;
                          _validationError = null;
                          _error = null;
                          _passRefreshToken++;
                        });
                        final nextSaved = _loadSaved();
                        setState(() => _saved = nextSaved);
                        _loadTopics();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        child: Row(
                          children: [
                            Icon(
                              Icons.account_balance_outlined,
                              size: 20,
                              color: selected ? AppColors.deepBurgundy : AppColors.secondaryText,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontSize: 14.5,
                                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                      color: AppColors.darkBrown,
                                    ),
                                  ),
                                  if (m.location.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      m.location,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.caption.copyWith(fontSize: 12),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (selected)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                                color: AppColors.deepBurgundy,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEditorialHero(
    BuildContext context,
    AppLocalizations l10n,
    int? id, {
    bool isActiveVisit = false,
  }) {
    final topInset = MediaQuery.paddingOf(context).top;
    final museums = AppServices.catalog.museums;
    final selectedMuseum = museums.where((m) => m.id == _museumId).firstOrNull ?? museums.firstOrNull;
    final museumName = selectedMuseum?.name ?? (l10n.isEn ? 'Select museum' : 'Chọn bảo tàng');
    final heroUrl = ApiConfig.mediaUrl(selectedMuseum?.imageUrl);

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Color(0xFF1D1412),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: heroUrl.isNotEmpty
                ? Image.network(
                    heroUrl,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF331D1A), Color(0xFF1B1210)],
                        ),
                      ),
                    ),
                  )
                : const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF331D1A), Color(0xFF1B1210)],
                      ),
                    ),
                  ),
          ),
          // Cinematic dark museum atmospheric scrim
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFF140D0B).withValues(alpha: 0.72),
                    const Color(0xFF1A100E).withValues(alpha: 0.56),
                    const Color(0xFF170F0D).withValues(alpha: 0.94),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          // Subtle heritage watermark in upper right
          Positioned(
            right: -18,
            top: topInset + 22,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.08,
                child: const HeritageSeal(size: 118),
              ),
            ),
          ),
          // Foreground Hero Content (extra bottom padding for curved gallery sheet overlap)
          Padding(
            padding: EdgeInsets.fromLTRB(20, topInset + 12, 20, 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Bar: Optional Back + Real Optical Frosted Museum Switcher + Quick Bookmarks
                Row(
                  children: [
                    if (widget.standalone) ...[
                      _FrostedGlassPill(
                        radius: 999,
                        padding: EdgeInsets.zero,
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const SizedBox(
                          width: 38,
                          height: 38,
                          child: Icon(Icons.arrow_back_rounded, size: 19, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _FrostedGlassPill(
                          radius: 999,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          onTap: museums.isNotEmpty
                              ? () {
                                  HapticFeedback.selectionClick();
                                  _openMuseumPickerSheet(context, l10n);
                                }
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.location_on_outlined,
                                size: 15,
                                color: Color(0xFFE6C88E),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  museumName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                              if (museums.length > 1) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: Colors.white.withValues(alpha: 0.85),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FutureBuilder<List<Map<String, dynamic>>?>(
                      future: _saved,
                      builder: (context, snap) {
                        final rows = snap.data ?? const <Map<String, dynamic>>[];
                        return _FrostedGlassPill(
                          radius: 999,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          onTap: snap.connectionState == ConnectionState.done
                              ? () {
                                  HapticFeedback.selectionClick();
                                  _openAllSavedRoutesSheet(context, l10n, rows);
                                }
                              : null,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.bookmarks_outlined,
                                size: 16,
                                color: Color(0xFFE6C88E),
                              ),
                              if (rows.isNotEmpty) ...[
                                const SizedBox(width: 5),
                                Text(
                                  '${rows.length}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                Text(
                  isActiveVisit
                      ? (l10n.isEn ? 'Live museum tour' : 'Chuyến tham quan đang diễn ra')
                      : (l10n.isEn ? 'Curated museum journeys' : 'Hành trình bảo tàng'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: const Color(0xFFE8CA93),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isActiveVisit
                      ? (l10n.isEn
                          ? 'Your visit is\nin progress'
                          : 'Hành trình của bạn\nđang diễn ra')
                      : (l10n.isEn
                          ? 'Explore heritage\nat your own pace'
                          : 'Khám phá di sản\ntheo nhịp của bạn'),
                  style: AppTextStyles.pageTitle.copyWith(
                    color: Colors.white,
                    fontSize: 27,
                    height: 1.18,
                    letterSpacing: -0.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (id != null && !isActiveVisit) ...[
                  const SizedBox(height: 16),
                  TourPassStatusBanner(
                    museumId: id,
                    refreshToken: _passRefreshToken,
                    onDarkHero: true,
                    onPassChanged: () {
                      if (mounted) setState(() => _passRefreshToken++);
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTourDiscoveryBuilder(
    BuildContext context,
    AppLocalizations l10n,
    int? id, {
    Map<String, dynamic>? otherMuseumVisit,
  }) {
    final chips = <String>{
      ..._topics,
      if (_topics.isEmpty) ...[
        l10n.isEn ? 'History' : 'Lịch sử',
        l10n.isEn ? 'Ceramics' : 'Gốm sứ',
        l10n.isEn ? 'Fine Arts' : 'Nghệ thuật',
        l10n.isEn ? 'Culture' : 'Văn hóa',
        l10n.isEn ? 'Science' : 'Khoa học',
      ],
      ..._selected,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // LAYER 1: FULL-BLEED ARCHITECTURAL MUSEUM HERO
        _buildEditorialHero(context, l10n, id),

        // LAYER 2+: CRISP LEVEL GALLERY SHEET RISING OVER HERO
        Transform.translate(
          offset: const Offset(0, -24),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (otherMuseumVisit != null && otherMuseumVisit['id'] is int) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: Material(
                      color: const Color(0xFFFAF4EC),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          final otherVisitId = otherMuseumVisit['id'] as int;
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => VisitProgressScreen(visitId: otherVisitId),
                            ),
                          );
                          if (mounted) {
                            setState(() => _activeVisitRefreshKey++);
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE5D4BE)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFF16A34A),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  l10n.isEn
                                      ? 'Ongoing visit at ${AppServices.catalog.museumName(otherMuseumVisit['museumId'].toString())}'
                                      : 'Đang có chuyến đi tại ${AppServices.catalog.museumName(otherMuseumVisit['museumId'].toString())}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.darkBrown,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                l10n.isEn ? 'Resume ›' : 'Tiếp tục ›',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.deepBurgundy,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (id == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 20, 4),
                    child: Notice(
                      l10n.isEn
                          ? 'No museum selected. Please reload catalog or contact staff.'
                          : 'Chưa có bảo tàng. Hãy tải lại danh mục hoặc liên hệ nhân viên.',
                    ),
                  ),

                // LAYER 2: SPOTLIGHT EXHIBITION CAROUSEL (PURE GALLERY WHITE)
                if (id != null) ...[
                  const SizedBox(height: 22),
                  _buildOfficialToursCarousel(context, l10n, id, isPreviewForNextVisit: false),
                  const SizedBox(height: 24),
                ] else
                  const SizedBox(height: 18),

                // LAYER 3: ARCHITECTURAL WARM LIMESTONE PERSONALIZATION SECTION
                Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF6F2EC),
                    border: Border(
                      top: BorderSide(color: Color(0xFFEAE1D5)),
                      bottom: BorderSide(color: Color(0xFFEAE1D5)),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 26, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 18,
                            height: 2,
                            decoration: BoxDecoration(
                              color: AppColors.mutedGold,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              l10n.isEn ? 'PERSONALIZE' : 'CÁ NHÂN HÓA',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                                color: AppColors.deepBurgundy,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.isEn ? 'Design your route' : 'Thiết kế lộ trình riêng',
                        style: AppTextStyles.sectionTitle.copyWith(
                          fontSize: 23,
                          fontWeight: FontWeight.w600,
                          color: AppColors.darkBrown,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.isEn
                            ? 'Choose your time and interests for a curated or AI itinerary'
                            : 'Chọn thời gian và chủ đề để nhận tuyến phù hợp hoặc tạo lộ trình AI',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.secondaryText,
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFEAE1D5)),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF2A1610).withValues(alpha: 0.055),
                              blurRadius: 24,
                              offset: const Offset(0, 8),
                            ),
                            BoxShadow(
                              color: const Color(0xFF2A1610).withValues(alpha: 0.03),
                              blurRadius: 3,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildTimeSelector(l10n),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 18),
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                color: Color(0xFFF0E8DD),
                              ),
                            ),
                            _buildTopicSelector(l10n, chips),
                          ],
                        ),
                      ),

                      if (_validationError != null) ...[
                        const SizedBox(height: 14),
                        Notice(_validationError!),
                      ],
                      if (_curatedError != null) ...[
                        const SizedBox(height: 14),
                        Notice(_curatedError!),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Notice(_error!),
                      ],
                      const SizedBox(height: 18),

                      // TẦNG 3: KẾT QUẢ GỢI Ý HOẶC 2 NÚT HÀNH ĐỘNG
                      if (_curatedRecommendation != null)
                        _buildCuratedResultCard(context, l10n, id)
                      else
                        _buildActionButtons(l10n, id),
                    ],
                  ),
                ),

                // LAYER 4: SERENE GALLERY FOOTER — SAVED ROUTES
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                  child: _buildSavedRoutesSection(context, l10n),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOfficialToursCarousel(
    BuildContext context,
    AppLocalizations l10n,
    int museumId, {
    bool isPreviewForNextVisit = false,
  }) {
    return BackendPanel(
      resourceKey: 'published-tours:${context.l10n.locale.languageCode}:$museumId',
      load: () async {
        try {
          final tours = await BackendApi.list('tours?museumId=$museumId');
          await AppServices.ensureArtifactsLoaded([
            for (final t in tours)
              if (t['items'] is List)
                for (final it in (t['items'] as List))
                  if (it is Map) it['artifactId'],
          ]);
          return tours;
        } catch (_) {
          return <Map<String, dynamic>>[];
        }
      },
      builder: (data, reload) {
        final tours = (data as List).cast<Map<String, dynamic>>();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          isPreviewForNextVisit
                              ? (l10n.isEn ? 'More Routes' : 'Lộ trình khác')
                              : (l10n.isEn ? 'Featured Tours' : 'Tuyến nổi bật'),
                          style: AppTextStyles.sectionTitle.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w500,
                            color: AppColors.darkBrown,
                            letterSpacing: -0.35,
                          ),
                        ),
                      ),
                      if (tours.isNotEmpty)
                        InkWell(
                          onTap: () => openPage(
                            context,
                            PublishedToursScreen(museumId: museumId),
                          ),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  l10n.isEn ? 'See all' : 'Xem tất cả',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.deepBurgundy,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 18,
                                  color: AppColors.deepBurgundy,
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (tours.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      l10n.isEn
                          ? '${tours.length} official museum ${tours.length == 1 ? 'route' : 'routes'}'
                          : '${tours.length} tuyến tham quan chính thức của bảo tàng',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.secondaryText,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (tours.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Notice(
                  l10n.isEn
                      ? 'No official tours available for this museum yet.'
                      : 'Hiện chưa có tour chính thức nào được công bố.',
                ),
              )
            else
              _FeaturedToursSpotlight(
                tours: tours,
                l10n: l10n,
                resolveCoverUrl: _resolveArtifactImageUrl,
                onSeeAll: () => openPage(
                  context,
                  PublishedToursScreen(museumId: museumId),
                ),
                onOpenTour: (tourId) async {
                  HapticFeedback.selectionClick();
                  await _pushTourPage(
                    context,
                    PublishedTourDetailScreen(tourId: tourId),
                  );
                  if (mounted) {
                    final nextSaved = _loadSaved();
                    setState(() {
                      _saved = nextSaved;
                      _activeVisitRefreshKey++;
                      _passRefreshToken++;
                    });
                  }
                },
              ),
          ],
        );
      },
    );
  }

  Widget _buildTimeSelector(AppLocalizations l10n) {
    return TourDurationSelector(
      embedded: true,
      stepNumber: 1,
      minutes: _minutes,
      enabled: !(_busy || _isRecommendingCurated),
      onChanged: (v) => setState(() {
        _minutes = v;
        if (_curatedRecommendation != null) _curatedSelectionDirty = true;
        _validationError = null;
      }),
    );
  }

  Widget _buildTopicTile(String topic, AppLocalizations l10n) {
    final isSelected = _selected.contains(topic);
    final matchedMap = _topicsMap.firstWhere(
      (m) => (m['name'] ?? '').toString() == topic,
      orElse: () => <String, dynamic>{},
    );
    final topicId = matchedMap['id'] as int?;
    final disabled = _busy || _isRecommendingCurated;

    return Semantics(
      button: true,
      selected: isSelected,
      label: topic,
      child: _TactilePress(
        enabled: !disabled,
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            _validationError = null;
            if (isSelected) {
              _selected.remove(topic);
              if (topicId != null) _selectedTopicIds.remove(topicId);
              if (_curatedRecommendation != null) _curatedSelectionDirty = true;
            } else if (_selected.length < 8) {
              _selected.add(topic);
              if (topicId != null) _selectedTopicIds.add(topicId);
              if (_curatedRecommendation != null) _curatedSelectionDirty = true;
            } else {
              _error = l10n.isEn
                  ? 'You can select up to 8 interests.'
                  : 'Bạn có thể chọn tối đa 8 sở thích.';
            }
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: const Cubic(0.23, 1, 0.32, 1),
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8.5),
          decoration: BoxDecoration(
            color: isSelected
                ? AppColors.deepBurgundy
                : const Color(0xFFF5F1EB),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: isSelected
                  ? AppColors.deepBurgundy
                  : const Color(0xFFE8E0D4),
              width: 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.2),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSelected) ...[
                const Icon(
                  Icons.check_rounded,
                  size: 14,
                  color: Colors.white,
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  topic,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: isSelected
                        ? Colors.white
                        : AppColors.darkBrown.withValues(alpha: 0.9),
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    fontSize: 13,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddInterestChip(AppLocalizations l10n) {
    final disabled = _busy || _isRecommendingCurated;
    return _TactilePress(
      enabled: !disabled,
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _showCustomInterestInput = true);
      },
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: AppColors.deepBurgundy.withValues(alpha: 0.35),
            width: 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.add_rounded,
              size: 15,
              color: AppColors.deepBurgundy,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                l10n.isEn ? 'Other' : 'Khác',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.deepBurgundy,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopicSelector(AppLocalizations l10n, Set<String> chips) {
    final rawList = chips.toList();
    final baseSet = <String>{
      ..._topics,
      if (_topics.isEmpty) ...[
        l10n.isEn ? 'History' : 'Lịch sử',
        l10n.isEn ? 'Ceramics' : 'Gốm sứ',
        l10n.isEn ? 'Fine Arts' : 'Nghệ thuật',
        l10n.isEn ? 'Culture' : 'Văn hóa',
        l10n.isEn ? 'Science' : 'Khoa học',
      ],
    };
    final indexOf = <String, int>{
      for (var i = 0; i < rawList.length; i++) rawList[i]: i,
    };
    final baseChips = rawList.where(baseSet.contains).toList()
      ..sort((a, b) {
        final byLen = a.length.compareTo(b.length);
        return byLen != 0 ? byLen : (indexOf[a] ?? 0).compareTo(indexOf[b] ?? 0);
      });
    final customChips = rawList.where((c) => !baseSet.contains(c)).toList();
    final chipList = [...baseChips, ...customChips];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Text(
                    '2',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.deepBurgundy,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    l10n.isEn ? 'Exhibition themes' : 'Chủ đề quan tâm',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.darkBrown,
                    ),
                  ),
                ),
              ],
            ),
            if (_selected.isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF3F2),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: AppColors.deepBurgundy.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Text(
                      l10n.isEn
                          ? '${_selected.length}/8 selected'
                          : 'Đã chọn ${_selected.length}/8',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: _busy || _isRecommendingCurated
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _selected.clear();
                              _selectedTopicIds.clear();
                              if (_curatedRecommendation != null) {
                                _curatedSelectionDirty = true;
                              }
                            });
                          },
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                      child: Text(
                        l10n.isEn ? 'Clear' : 'Bỏ chọn',
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.secondaryText,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            else
              Text(
                l10n.isEn ? 'Select 1 or more' : 'Chọn từ 1 chủ đề',
                style: AppTextStyles.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.secondaryText,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loadingTopics)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.deepBurgundy,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.isEn ? 'Loading museum themes…' : 'Đang tải chủ đề của bảo tàng…',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (_topicsError != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE7DDD0)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.isEn
                        ? 'Could not load museum themes.'
                        : 'Chưa tải được chủ đề của bảo tàng.',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.secondaryText,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _loadTopics,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.deepBurgundy,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    l10n.isEn ? 'Retry' : 'Tải lại',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
              ],
            ),
          )
        else ...[
          if (_topics.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                l10n.isEn
                    ? 'Suggested keywords (this museum has no custom themes yet):'
                    : 'Gợi ý từ khóa phổ biến (bảo tàng chưa cấu hình chủ đề riêng):',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.secondaryText,
                  fontSize: 11.5,
                ),
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 9,
            children: [
              ...chipList.map((topic) => _buildTopicTile(topic, l10n)),
              if (!_showCustomInterestInput) _buildAddInterestChip(l10n),
            ],
          ),
        ],
        if (_showCustomInterestInput) ...[
          const SizedBox(height: 10),
          _buildCustomInterestField(l10n),
        ],
      ],
    );
  }

  Widget _buildCustomInterestField(AppLocalizations l10n) {
    if (!_showCustomInterestInput) {
      return Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          onTap: _busy || _isRecommendingCurated
              ? null
              : () => setState(() => _showCustomInterestInput = true),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: AppColors.deepBurgundy,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    l10n.isEn ? 'Add custom interest' : 'Thêm sở thích khác',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.deepBurgundy,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return TextField(
      controller: _interestInput,
      maxLength: 80,
      enabled: !_busy && !_isRecommendingCurated,
      style: const TextStyle(fontSize: 13.5),
      decoration: InputDecoration(
        counterText: '',
        isDense: true,
        hintText: l10n.isEn
            ? 'E.g.: patterns, bronze, music…'
            : 'Nhập sở thích (vd: hoa văn, đồ đồng…)',
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE7DDD0)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.deepBurgundy, width: 1.4),
        ),
        suffixIcon: IconButton(
          onPressed: _busy || _isRecommendingCurated ? null : _addInterest,
          icon: const Icon(Icons.add_rounded, color: AppColors.deepBurgundy, size: 20),
        ),
      ),
      onSubmitted: (_) {
        if (!_busy && !_isRecommendingCurated) _addInterest();
      },
    );
  }

  Widget _buildActionButtons(AppLocalizations l10n, int? id) {
    final disabled = id == null || _isRecommendingCurated || _busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 52,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: disabled
                ? null
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFF7B3333), Color(0xFF5D2222)],
                  ),
            color: disabled
                ? AppColors.deepBurgundy.withValues(alpha: 0.4)
                : null,
            boxShadow: disabled
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF5D2222).withValues(alpha: 0.22),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
          ),
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white.withValues(alpha: 0.85),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: disabled
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    _onRecommendCurated(id, l10n);
                  },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isRecommendingCurated) ...[
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    _isRecommendingCurated
                        ? (l10n.isEn ? 'Finding best route…' : 'Đang tìm tuyến…')
                        : (l10n.isEn ? 'Match curated tour' : 'Gợi ý tuyến phù hợp'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
                if (!_isRecommendingCurated) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded, size: 18),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xFFFAF5EC),
              foregroundColor: AppColors.deepBurgundy,
              disabledBackgroundColor: const Color(0xFFF6F2EC),
              disabledForegroundColor:
                  AppColors.deepBurgundy.withValues(alpha: 0.45),
              side: BorderSide(
                color: disabled
                    ? const Color(0xFFE4DDD3)
                    : AppColors.mutedGold.withValues(alpha: 0.72),
                width: 1.1,
              ),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: disabled
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    _onGenerateAITour(id, l10n);
                  },
            icon: const Icon(Icons.auto_awesome_outlined, size: 18),
            label: Text(
              _busy
                  ? (l10n.isEn ? 'Generating…' : 'Đang tạo lộ trình…')
                  : (l10n.isEn ? 'Create AI Route' : 'Tạo lộ trình AI'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 12),
          SoftEntrance(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    AppColors.deepBurgundy.withValues(alpha: 0.06),
                    AppColors.mutedGold.withValues(alpha: 0.15),
                  ],
                ),
                borderRadius: BorderRadius.circular(VisitorRadius.lg),
                border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.auto_awesome, size: 18, color: AppColors.deepBurgundy),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.isEn
                              ? 'AI is optimizing your $_minutes-minute route…'
                              : 'Trợ lý AI đang tối ưu lộ trình $_minutes phút cho bạn…',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBurgundy,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: const LinearProgressIndicator(
                      minHeight: 4,
                      backgroundColor: Colors.white54,
                      valueColor: AlwaysStoppedAnimation<Color>(AppColors.deepBurgundy),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  void _openAllSavedRoutesSheet(
    BuildContext context,
    AppLocalizations l10n,
    List<Map<String, dynamic>> rows,
  ) {
    final searchCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: VisitorColors.surface1,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(VisitorRadius.xxl)),
      ),
      builder: (sheetCtx) {
        var keyword = '';
        var filterKind = 'all'; // 'all' | 'curated' | 'ai'
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = rows.where((p) {
              final isCurated = p['_itemKind'] == 'curated_saved';
              if (filterKind == 'curated' && !isCurated) return false;
              if (filterKind == 'ai' && isCurated) return false;
              if (keyword.isEmpty) return true;
              final title = _formatSavedRouteTitle(p, l10n).toLowerCase();
              return title.contains(keyword);
            }).toList();

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.94,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.bookmarks_rounded,
                              color: AppColors.deepBurgundy,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.isEn ? 'Saved Journeys' : 'Hành trình đã lưu',
                                  style: AppTextStyles.cardTitle.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  l10n.isEn
                                      ? '${rows.length} routes in your personal collection'
                                      : '${rows.length} lộ trình trong bộ sưu tập của bạn',
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.darkBrown.withValues(alpha: 0.7),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.pop(sheetCtx),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: searchCtrl,
                        onChanged: (val) => setSheetState(() {
                          keyword = val.trim().toLowerCase();
                        }),
                        decoration: InputDecoration(
                          hintText: l10n.isEn
                              ? 'Search saved route name...'
                              : 'Tìm kiếm tên hành trình đã lưu...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 20),
                          suffixIcon: keyword.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    searchCtrl.clear();
                                    setSheetState(() => keyword = '');
                                  },
                                )
                              : null,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          for (final tab in [
                            ('all', l10n.isEn ? 'All (${rows.length})' : 'Tất cả (${rows.length})'),
                            (
                              'curated',
                              l10n.isEn
                                  ? 'Museum Tours (${rows.where((r) => r['_itemKind'] == 'curated_saved').length})'
                                  : 'Tour bảo tàng (${rows.where((r) => r['_itemKind'] == 'curated_saved').length})'
                            ),
                            (
                              'ai',
                              l10n.isEn
                                  ? 'AI Routes (${rows.where((r) => r['_itemKind'] != 'curated_saved').length})'
                                  : 'Tour AI (${rows.where((r) => r['_itemKind'] != 'curated_saved').length})'
                            ),
                          ]) ...[
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  tab.$2,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: filterKind == tab.$1
                                        ? AppColors.antiqueIvory
                                        : AppColors.darkBrown,
                                  ),
                                ),
                                selected: filterKind == tab.$1,
                                selectedColor: AppColors.deepBurgundy,
                                backgroundColor: VisitorColors.surface2,
                                showCheckmark: false,
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => setSheetState(() => filterKind = tab.$1),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: filtered.isEmpty
                            ? Center(
                                child: Text(
                                  l10n.isEn
                                      ? 'No matching saved routes found.'
                                      : 'Không tìm thấy lộ trình đã lưu phù hợp.',
                                  style: AppTextStyles.bodySmall,
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) => const SizedBox(height: 10),
                                itemBuilder: (_, idx) {
                                  final p = filtered[idx];
                                  final isCurated = p['_itemKind'] == 'curated_saved';
                                  final title = _formatSavedRouteTitle(p, l10n);
                                  final artifactIds = isCurated
                                      ? (p['artifactIds'] as List?)
                                      : (p['stops'] as List?);
                                  final stopCount = artifactIds?.length ?? 0;
                                  final estMin = isCurated
                                      ? (p['estimatedMinutes'] ?? p['availableMinutes'] ?? 45)
                                      : tourMinutes((p['estimatedMinutes'] as num?) ?? 45);
                                  final thumbUrl = _resolveArtifactImageUrl(artifactIds);
                                  final artKinds = ['artifact_1', 'artifact_2', 'artifact_3', 'museum'];
                                  final fallbackKind = artKinds[idx % artKinds.length];
                                  final verStatus = (p['versionStatus'] ?? '').toString().toLowerCase();
                                  final opStatus = (p['tourOperationalStatus'] ?? 'active').toString().toLowerCase();
                                  final unavailCount = (p['unavailableStopCount'] as num?)?.toInt() ?? 0;
                                  final isWithdrawn = isCurated && verStatus == 'withdrawn';
                                  String? warnLabel;
                                  if (isCurated) {
                                    if (isWithdrawn) {
                                      warnLabel = l10n.isEn ? 'Version withdrawn' : 'Phiên bản đã thu hồi';
                                    } else if (opStatus == 'archived') {
                                      warnLabel = l10n.isEn ? 'Tour archived' : 'Tuyến đã lưu trữ';
                                    } else if (opStatus == 'paused') {
                                      warnLabel = l10n.isEn ? 'Temporarily paused' : 'Đang tạm ngưng';
                                    } else if (unavailCount > 0) {
                                      warnLabel = l10n.isEn
                                          ? '$unavailCount stop(s) in maintenance'
                                          : '$unavailCount trạm đang bảo trì';
                                    }
                                  }

                                  return InkWell(
                                    onTap: () {
                                      Navigator.pop(sheetCtx);
                                      if (isCurated) {
                                        _openOrStartSavedCuratedRoute(p);
                                      } else {
                                        _openOrStartSavedAiRoute(p);
                                      }
                                    },
                                    borderRadius: BorderRadius.circular(VisitorRadius.lg),
                                    child: Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(VisitorRadius.lg),
                                        border: Border.all(
                                          color: warnLabel != null
                                              ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
                                              : AppColors.mutedGold.withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          _buildTourThumbnail(
                                            thumbUrl,
                                            width: 56,
                                            height: 56,
                                            radius: 10,
                                            fallbackArtKind: fallbackKind,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: AppTextStyles.cardTitle.copyWith(
                                                    fontSize: 14.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                const SizedBox(height: 5),
                                                Row(
                                                  children: [
                                                    Icon(
                                                      Icons.flag_outlined,
                                                      size: 12.5,
                                                      color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      l10n.isEn ? '$stopCount stops' : '$stopCount điểm dừng',
                                                      style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
                                                    ),
                                                    const SizedBox(width: 10),
                                                    Icon(
                                                      Icons.schedule_rounded,
                                                      size: 12.5,
                                                      color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Text(
                                                      l10n.isEn ? '$estMin mins' : '$estMin phút',
                                                      style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
                                                    ),
                                                  ],
                                                ),
                                                if (warnLabel != null) ...[
                                                  const SizedBox(height: 5),
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                                    decoration: BoxDecoration(
                                                      color: isWithdrawn
                                                          ? const Color(0xFFFEF2F2)
                                                          : const Color(0xFFFFFBEB),
                                                      borderRadius: BorderRadius.circular(999),
                                                      border: Border.all(
                                                        color: isWithdrawn
                                                            ? const Color(0xFFFECACA)
                                                            : const Color(0xFFF59E0B).withValues(alpha: 0.55),
                                                      ),
                                                    ),
                                                    child: Text(
                                                      warnLabel,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        fontWeight: FontWeight.w700,
                                                        color: isWithdrawn
                                                            ? const Color(0xFFB91C1C)
                                                            : const Color(0xFF92400E),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          IconButton(
                                            tooltip: l10n.isEn ? 'Remove from saved' : 'Bỏ lưu lộ trình này',
                                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                            padding: const EdgeInsets.all(8),
                                            icon: Icon(
                                              Icons.bookmark_remove_outlined,
                                              size: 20,
                                              color: AppColors.darkBrown.withValues(alpha: 0.65),
                                            ),
                                            onPressed: () async {
                                              if (isCurated) {
                                                final tourKey = '${p['tourId'] ?? p['title'] ?? ''}';
                                                await PersonalizedTourApi.hideSavedId('curated:$tourKey');
                                                if (p['id'] != null) {
                                                  await PersonalizedTourApi.hideSavedId('curated_id:${p['id']}');
                                                }
                                              } else {
                                                final aiId = (p['id'] ?? '').toString();
                                                await PersonalizedTourApi.unsave(aiId);
                                              }
                                              if (!context.mounted) return;
                                              setSheetState(() {
                                                rows.remove(p);
                                              });
                                              if (mounted) {
                                                final nextSaved = _loadSaved();
                                                setState(() => _saved = nextSaved);
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  SnackBar(
                                                    content: Text(
                                                      l10n.isEn
                                                          ? 'Removed from saved journeys'
                                                          : 'Đã bỏ lưu hành trình',
                                                    ),
                                                  ),
                                                );
                                              }
                                            },
                                          ),
                                          const SizedBox(width: 4),
                                          Container(
                                            width: 30,
                                            height: 30,
                                            decoration: BoxDecoration(
                                              color: isWithdrawn
                                                  ? const Color(0xFFB45309)
                                                  : (warnLabel != null
                                                      ? AppColors.darkBrown.withValues(alpha: 0.4)
                                                      : AppColors.deepBurgundy),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              isWithdrawn
                                                  ? Icons.update_rounded
                                                  : (warnLabel != null
                                                      ? Icons.info_outline_rounded
                                                      : Icons.play_arrow_rounded),
                                              size: 16,
                                              color: AppColors.antiqueIvory,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildSavedRoutesSection(BuildContext context, AppLocalizations l10n) {
    return FutureBuilder<List<Map<String, dynamic>>?>(
      future: _saved,
      builder: (context, snapshot) {
        final isLoading = snapshot.connectionState != ConnectionState.done;
        final rows = snapshot.data ?? const <Map<String, dynamic>>[];
        final latestTitle = rows.isNotEmpty
            ? _formatSavedRouteTitle(rows.first, l10n)
            : '';

        return Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFFFFFF), Color(0xFFFAF4EC)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE5D6C5)),
            boxShadow: [
              BoxShadow(
                color: AppColors.darkBrown.withValues(alpha: 0.06),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: isLoading
                  ? null
                  : () => _openAllSavedRoutesSheet(context, l10n, rows),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(15, 14, 14, 14),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF6B2828), Color(0xFF4B1A1A)],
                        ),
                        borderRadius: BorderRadius.circular(13),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.deepBurgundy.withValues(alpha: 0.22),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.bookmarks_rounded,
                        color: Color(0xFFE8C996),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.isEn
                                ? 'Saved Journeys & History'
                                : 'Hành trình đã lưu',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.darkBrown,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isLoading
                                ? (l10n.isEn
                                    ? 'Loading saved routes…'
                                    : 'Đang tải danh sách đã lưu…')
                                : rows.isEmpty
                                    ? (l10n.isEn
                                        ? 'Tap to view your saved tour collection'
                                        : 'Chưa có lộ trình nào được lưu')
                                    : (latestTitle.isNotEmpty
                                        ? (l10n.isEn
                                            ? 'Latest: $latestTitle'
                                            : 'Gần nhất: $latestTitle')
                                        : (l10n.isEn
                                            ? '${rows.length} saved journeys'
                                            : '${rows.length} lộ trình đã lưu')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.secondaryText,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (isLoading)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.deepBurgundy,
                        ),
                      )
                    else ...[
                      if (rows.isNotEmpty) ...[
                        Container(
                          constraints: const BoxConstraints(minWidth: 26),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.deepBurgundy,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${rows.length}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.antiqueIvory,
                              height: 1.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Container(
                        width: 28,
                        height: 28,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF1E4D5),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: rows.isNotEmpty
                              ? AppColors.deepBurgundy
                              : AppColors.deepBurgundy.withValues(alpha: 0.65),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openRecommendedTourDetails(int tourId) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PublishedTourDetailScreen(
          tourId: tourId,
          selectedTopicIds: _selectedTopicIds.toList(),
          availableMinutes: _minutes,
        ),
      ),
    );
    if (mounted) {
      final nextSaved = _loadSaved();
      setState(() {
        _saved = nextSaved;
      });
    }
  }

  Widget _buildCuratedResultCard(
    BuildContext context,
    AppLocalizations l10n,
    int? museumId,
  ) {
    return CuratedTourRecommendationCard(
      recommendationResult: _curatedRecommendation!,
      availableMinutes: _minutes,
      selectedTopicIds: _selectedTopicIds,
      selectedTopicLabels: _selected,
      topicsCatalog: _topicsMap,
      resolveCoverUrl: _resolveArtifactImageUrl,
      isBusy: _busy || _isRecommendingCurated,
      isSaving: _savingCuratedRoute,
      isSaved: (versionId) => _savedCuratedVersionIds.contains(versionId),
      isSelectionDirty: _curatedSelectionDirty,
      canStart: museumId != null,
      onStartRoute: (tourId, tourVersionId) async {
        if (museumId == null) return;
        await _startCuratedVisit(
          museumId,
          tourId,
          tourVersionId: tourVersionId,
        );
      },
      onOpenDetails: _openRecommendedTourDetails,
      onSaveRoute: _saveRecommendedCuratedRoute,
      onRefresh: museumId == null
          ? null
          : () => _onRecommendCurated(museumId, l10n),
      onReset: () => setState(() {
        _curatedRecommendation = null;
        _curatedSelectionDirty = false;
      }),
      onGenerateAi: museumId == null
          ? null
          : () => _onGenerateAITour(museumId, l10n),
    );
  }
}

class PersonalizedTourDetailScreen extends StatefulWidget {
  const PersonalizedTourDetailScreen({
    super.key,
    required this.plan,
    this.isNewlyGenerated = false,
  });

  final Map<String, dynamic> plan;
  final bool isNewlyGenerated;

  @override
  State<PersonalizedTourDetailScreen> createState() =>
      _PersonalizedTourDetailScreenState();
}

class _PersonalizedTourDetailScreenState
    extends State<PersonalizedTourDetailScreen> {
  late Map<String, dynamic> _plan = Map.from(widget.plan);
  bool _busy = false;
  String? _error;
  int? _matchingActiveVisitId;

  @override
  void initState() {
    super.initState();
    _checkActiveVisit();
    if (widget.isNewlyGenerated) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) HapticFeedback.mediumImpact();
      });
    }
  }

  Future<void> _checkActiveVisit() async {
    final planId = _plan['id']?.toString();
    final museumId = _plan['museumId'];
    if (planId == null || planId.isEmpty) return;

    final existing = VisitorSession.activeVisit;
    if (existing != null &&
        existing['personalizedTourId']?.toString() == planId &&
        existing['status'] == 'InProgress') {
      if (mounted) {
        setState(() => _matchingActiveVisitId = existing['id'] as int?);
      }
      return;
    }

    try {
      final list = await BackendApi.list('visits/me?status=InProgress');
      final matched = list.cast<Map<String, dynamic>>().firstWhere(
        (v) =>
            (museumId == null || v['museumId'] == museumId) &&
            v['personalizedTourId']?.toString() == planId,
        orElse: () => <String, dynamic>{},
      );
      if (mounted) {
        setState(() {
          _matchingActiveVisitId = matched.isNotEmpty ? (matched['id'] as int?) : null;
        });
      }
    } catch (_) {}
  }

  Future<void> _showActiveVisitConflictDialog(Map<String, dynamic> active) async {
    final isEn = AppPreferences.instance.language == 'en';
    final activeId = active['id'] as int;
    final museumName = _plan['museumName'] as String? ?? (isEn ? 'this museum' : 'bảo tàng này');

    // If the active visit is ALREADY for this exact AI tour, just open it directly without showing a conflict popup!
    if (active['personalizedTourId']?.toString() == _plan['id']?.toString()) {
      await _pushTourPage(
        context,
        VisitProgressScreen(visitId: activeId),
      );
      return;
    }

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(VisitorRadius.xxl)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.route_rounded,
                      color: AppColors.deepBurgundy,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn ? 'Ongoing Tour Detected' : 'Đang có hành trình diễn ra',
                          style: AppTextStyles.cardTitle.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.darkBrown,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          museumName,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: VisitorColors.surface1,
                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                  border: Border.all(
                    color: AppColors.mutedGold.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  isEn
                      ? 'You are currently walking another tour at $museumName. Would you like to continue your active tour, or switch to this new journey?'
                      : 'Bạn đang có một hành trình khác chưa kết thúc tại $museumName. Bạn muốn tiếp tục hành trình đang đi hay chuyển sang hành trình mới này?',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.darkBrown,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.deepBurgundy,
                    foregroundColor: AppColors.antiqueIvory,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'continue'),
                  icon: const Icon(Icons.navigation_rounded, size: 19),
                  label: Text(
                    isEn ? 'Continue Current Tour' : 'Tiếp tục hành trình đang đi',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 46,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.deepBurgundy,
                    side: BorderSide(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.45),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'end_and_start'),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 19),
                  label: Text(
                    isEn ? 'Cancel Current & Start This Tour' : 'Hủy tour cũ & Bắt đầu hành trình này',
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || action == null || action == 'cancel') return;

    if (action == 'continue') {
      await _pushTourPage(
        context,
        VisitProgressScreen(visitId: activeId),
      );
      if (mounted) _checkActiveVisit();
    } else if (action == 'end_and_start') {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await VisitorExperienceApi.abandonVisit(activeId);
        VisitorSession.clear();
        if (_plan['isSaved'] != true) {
          try {
            final saved = await PersonalizedTourApi.save(_plan['id'] as String);
            if (mounted) setState(() => _plan = saved);
          } catch (_) {
            await PersonalizedTourApi.unhideSavedId('ai:${_plan['id']}');
          }
        } else {
          await PersonalizedTourApi.unhideSavedId('ai:${_plan['id']}');
        }
        final newVisit = await VisitorExperienceApi.startVisit(
          _plan['museumId'] as int,
          personalizedTourId: _plan['id'] as String,
        );
        if (!mounted) return;
        await _pushTourPage(
          context,
          VisitProgressScreen(visitId: newVisit['id'] as int),
        );
        if (mounted) _checkActiveVisit();
      } catch (e) {
        if (mounted) {
          final cleanErr = BackendApi.formatErrorMessage(e);
          setState(() {
            _error = isEn
                ? 'Could not switch tour: $cleanErr'
                : 'Không thể chuyển hành trình: $cleanErr';
          });
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _toggleSave() async {
    final isEn = AppPreferences.instance.language == 'en';
    final planId = (_plan['id'] ?? '').toString();
    if (planId.isEmpty) return;

    if (_plan['isSaved'] != true) {
      final planMuseumId = _plan['museumId'] as int?;
      if (planMuseumId != null) {
        final unlocked = await TourPassGate.ensureUnlocked(
          context,
          museumId: planMuseumId,
          museumName: _plan['museumName'] as String?,
        );
        if (!unlocked || !mounted) return;
      }
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_plan['isSaved'] == true) {
        await PersonalizedTourApi.unsave(planId);
        if (!mounted) return;
        setState(() {
          _plan = {..._plan, 'isSaved': false};
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Removed from saved journeys' : 'Đã bỏ lưu khỏi hành trình của bạn',
            ),
          ),
        );
      } else {
        try {
          final saved = await PersonalizedTourApi.save(planId);
          if (!mounted) return;
          setState(() => _plan = saved);
        } catch (e) {
          final msg = BackendApi.formatErrorMessage(e).toLowerCase();
          final alreadySaved = msg.contains('đã lưu') || msg.contains('already saved');
          if (!alreadySaved) rethrow;
          await PersonalizedTourApi.unhideSavedId('ai:$planId');
          if (!mounted) return;
          setState(() => _plan = {..._plan, 'isSaved': true});
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isEn ? 'Saved to your personal journeys' : 'Đã lưu vào hành trình của bạn',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = BackendApi.formatErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _act({bool start = false}) async {
    if (!(start && _matchingActiveVisitId != null)) {
      final planMuseumId = _plan['museumId'] as int?;
      if (planMuseumId != null) {
        final unlocked = await TourPassGate.ensureUnlocked(
          context,
          museumId: planMuseumId,
          museumName: _plan['museumName'] as String?,
        );
        if (!unlocked || !mounted) return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_plan['isSaved'] != true) {
        final saved = await PersonalizedTourApi.save(_plan['id'] as String);
        if (!mounted) return;
        setState(() => _plan = saved);
        if (!start) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppPreferences.instance.language == 'en'
                    ? 'Saved to your personal journeys'
                    : 'Đã lưu vào hành trình của bạn',
              ),
            ),
          );
        }
      }
      if (start) {
        if (_matchingActiveVisitId != null) {
          if (!mounted) return;
          await _pushTourPage(
            context,
            VisitProgressScreen(visitId: _matchingActiveVisitId!),
          );
          if (mounted) _checkActiveVisit();
          return;
        }
        Map<String, dynamic>? visit;
        final existing = VisitorSession.activeVisit;
        if (existing?['personalizedTourId'] == _plan['id'] &&
            existing?['status'] == 'InProgress') {
          visit = existing!;
        } else {
          try {
            visit = await VisitorExperienceApi.startVisit(
              _plan['museumId'] as int,
              personalizedTourId: _plan['id'] as String,
            );
          } catch (e) {
            final msg = e.toString();
            if (msg.contains('đang có lượt tham quan') || msg.contains('409')) {
              try {
                final list = await BackendApi.list('visits/me?status=InProgress');
                final active = list.firstWhere(
                  (v) => v['museumId'] == _plan['museumId'],
                  orElse: () => list.isNotEmpty ? list.first : <String, dynamic>{},
                );
                if (active.isNotEmpty && mounted) {
                  await _showActiveVisitConflictDialog(active);
                  return;
                }
              } catch (e) {
          debugPrint('Auto saveRoute failed: $e');
        }
            }
            rethrow;
          }
        }
        if (!mounted) return;
        await _pushTourPage(
          context,
          VisitProgressScreen(visitId: visit['id'] as int),
        );
        if (mounted) _checkActiveVisit();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stops = (_plan['stops'] as List).cast<Map<String, dynamic>>();
    final interests = (_plan['interests'] as List).cast<String>();
    final estMinutes = _plan['estimatedMinutes'] as num? ?? 0;
    final availMinutes = _plan['availableMinutes'] as num? ?? 60;
    final museumId = _plan['museumId'];
    final catalogMuseumName = museumId != null
        ? AppServices.catalog.museums
              .where((m) => m.id == '$museumId')
              .firstOrNull
              ?.name
        : null;
    final rawMuseumName = _plan['museumName'] as String?;
    final museumName = (catalogMuseumName != null && catalogMuseumName.trim().isNotEmpty)
        ? catalogMuseumName.trim()
        : (rawMuseumName != null && rawMuseumName.trim().isNotEmpty)
            ? rawMuseumName.trim()
            : (l10n.isEn ? 'Museum' : 'Bảo tàng');

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.darkBrown,
        elevation: 0,
        title: Text(
          l10n.isEn ? 'AI Journey' : 'Hành trình AI cá nhân',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Celebration banner shown right after AI finishes generating a fresh tour
              if (widget.isNewlyGenerated && stops.isNotEmpty) ...[
                SoftEntrance(
                  offset: 8,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          AppColors.mutedGold.withValues(alpha: 0.2),
                          AppColors.antiqueIvory,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(VisitorRadius.lg),
                      border: Border.all(color: AppColors.mutedGold.withValues(alpha: 0.55)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: AppColors.deepBurgundy,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.auto_awesome,
                            size: 16,
                            color: AppColors.mutedGold,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            l10n.isEn
                                ? 'AI curated ${stops.length} stops (${tourMinutes(estMinutes)} mins) just for you!'
                                : 'AI đã thiết kế xong lộ trình ${stops.length} trạm (${tourMinutes(estMinutes)} phút) dành riêng cho bạn!',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.deepBurgundy,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              // 1. Luxury Heritage + AI Hero Banner
              SoftEntrance(
                offset: 12,
                child: _buildHeroItineraryCard(
                  stops,
                  interests,
                  estMinutes,
                  availMinutes,
                  museumName,
                  l10n,
                ),
              ),

              // 2. Indoor Map Banner (consistent with Curated Tours, opens VisitorDirectoryScreen)
              if (museumId != null)
                SoftEntrance(
                  offset: 14,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: InkWell(
                      onTap: () {
                        final firstArtifactId = stops.isNotEmpty
                            ? (stops.first['artifactId'] as num?)?.toInt()
                            : null;
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => VisitorDirectoryScreen(
                              museumId: (museumId as num).toInt(),
                              museumName: museumName,
                              initialArtifactId: firstArtifactId,
                            ),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(VisitorRadius.xl),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: VisitorColors.surface1,
                          borderRadius: BorderRadius.circular(VisitorRadius.xl),
                          border: Border.all(
                            color: AppColors.mutedGold.withValues(alpha: 0.35),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.deepBurgundy.withValues(alpha: 0.04),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE8F5E9),
                                borderRadius: BorderRadius.circular(VisitorRadius.md),
                                border: Border.all(
                                  color: const Color(0xFF81C784).withValues(alpha: 0.5),
                                ),
                              ),
                              child: const Icon(
                                Icons.map_rounded,
                                color: Color(0xFF2E7D32),
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.isEn ? 'Indoor Map Navigation' : 'Sơ đồ bảo tàng số',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: AppColors.darkBrown,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    l10n.isEn
                                        ? 'Locate galleries and stops before you start.'
                                        : 'Xem vị trí các tầng và gian phòng trước khi đi.',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.caption.copyWith(
                                      color: AppColors.darkBrown.withValues(alpha: 0.7),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                              decoration: BoxDecoration(
                                color: AppColors.deepBurgundy,
                                borderRadius: BorderRadius.circular(VisitorRadius.md),
                              ),
                              child: Text(
                                l10n.isEn ? 'Open Map' : 'Mở sơ đồ',
                                style: const TextStyle(
                                  color: AppColors.antiqueIvory,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              const SizedBox(height: 18),

              // 3. Section Heading
              SectionHeading(l10n.isEn ? 'Itinerary Stations' : 'Lộ trình các trạm dừng'),
              const SizedBox(height: 12),

              // 4. Connected Timeline Stations (cleanly aligned & overflow-safe)
              for (var i = 0; i < stops.length; i++) ...[
                if (i > 0) _buildTravelConnector(stops[i], l10n),
                SoftEntrance(
                  offset: (10 + i * 4).clamp(10, 26).toDouble(),
                  child: _buildStationNode(stops[i], i + 1, museumName, l10n),
                ),
              ],

              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: VisitorColors.surface1,
                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                  border: Border.all(
                    color: AppColors.border.withValues(alpha: 0.7),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.auto_awesome_outlined,
                      size: 16,
                      color: AppColors.secondaryText.withValues(alpha: 0.85),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ((_plan['usedFallback'] == true || stops.isEmpty) &&
                                (_plan['notice']?.toString().trim() ?? '').isNotEmpty)
                            ? _plan['notice'].toString().trim()
                            : (l10n.isEn
                                ? 'This AI itinerary is generated strictly from published museum content; visit and walking durations are estimates.'
                                : 'Lộ trình AI được tổng hợp từ tư liệu đã xuất bản của bảo tàng; thời lượng tham quan và di chuyển mang tính tham khảo.'),
                        style: AppTextStyles.caption.copyWith(
                          fontSize: 11.5,
                          color: AppColors.secondaryText,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 5. Error Notice if any
              if (_error != null) ...[
                Notice(_error!),
                if (_error!.contains('lượt tham quan') || _error!.contains('visit')) ...[
                  const SizedBox(height: 8),
                  SecondaryButton(
                    label: l10n.isEn ? 'View Current Visit Progress' : 'Mở tiến độ chuyến đi đang diễn ra',
                    icon: Icons.map_outlined,
                    onPressed: () async {
                      final list =
                          await BackendApi.list('visits/me?status=InProgress');
                      final active = list.firstWhere(
                        (v) => v['museumId'] == _plan['museumId'],
                        orElse: () =>
                            list.isNotEmpty ? list.first : <String, dynamic>{},
                      );
                      if (active.isNotEmpty && context.mounted) {
                        await _pushTourPage(
                          context,
                          VisitProgressScreen(visitId: active['id'] as int),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
      bottomNavigationBar: stops.isEmpty
          ? null
          : Container(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 12,
                bottom: MediaQuery.of(context).padding.bottom + 12,
              ),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(
                    color: AppColors.mutedGold.withValues(alpha: 0.3),
                    width: 1,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
              child: Row(
                children: [
                  // Save Button
                  Flexible(
                    flex: 0,
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: VisitorColors.surface2,
                          foregroundColor: AppColors.deepBurgundy,
                          side: BorderSide(
                            color: _plan['isSaved'] == true
                                ? AppColors.deepBurgundy
                                : AppColors.mutedGold.withValues(alpha: 0.5),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.lg),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: _busy ? null : _toggleSave,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _plan['isSaved'] == true ? Icons.bookmark : Icons.bookmark_outline,
                              size: 18,
                              color: AppColors.deepBurgundy,
                            ),
                            const SizedBox(width: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                _plan['isSaved'] == true
                                    ? (l10n.isEn ? 'Unsave' : 'Bỏ lưu')
                                    : (l10n.isEn ? 'Save for later' : 'Lưu để đi sau'),
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Primary Action: Start or Continue Journey
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _matchingActiveVisitId != null
                              ? const Color(0xFF2E7D32)
                              : AppColors.deepBurgundy,
                          foregroundColor: AppColors.antiqueIvory,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.lg),
                          ),
                        ),
                        onPressed: _busy ? null : () => _act(start: true),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              _busy
                                  ? Icons.hourglass_empty
                                  : (_matchingActiveVisitId != null
                                      ? Icons.navigation_rounded
                                      : Icons.play_arrow_rounded),
                              size: 20,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _busy
                                      ? (l10n.isEn ? 'Processing…' : 'Đang xử lý…')
                                      : (_matchingActiveVisitId != null
                                          ? (l10n.isEn ? 'Continue Journey' : 'Tiếp tục hành trình đang đi')
                                          : (l10n.isEn ? 'Start Journey' : 'Bắt đầu hành trình')),
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildHeroItineraryCard(
    List<Map<String, dynamic>> stops,
    List<String> interests,
    num estMinutes,
    num availMinutes,
    String museumName,
    AppLocalizations l10n,
  ) {
    // Find a representative artifact photo for cover image
    String heroImageUrl = '';
    for (final s in stops) {
      final id = s['artifactId']?.toString() ?? '';
      final art = AppServices.catalog.artifacts.where((a) => a.id == id).firstOrNull;
      if (art != null && art.imageUrl.trim().isNotEmpty) {
        heroImageUrl = art.imageUrl.trim();
        break;
      }
    }
    if (heroImageUrl.isEmpty) {
      heroImageUrl = AppServices.catalog.museums
              .where((m) => m.name == museumName)
              .firstOrNull
              ?.imageUrl
              .trim() ??
          '';
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.deepBurgundy,
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 148,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                heroImageUrl.isNotEmpty
                    ? Image.network(
                        heroImageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const HeritageArt(
                          kind: 'artifact_1',
                          height: 148,
                        ),
                      )
                    : const HeritageArt(
                        kind: 'artifact_1',
                        height: 148,
                      ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.15),
                        AppColors.deepBurgundy.withValues(alpha: 0.94),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(VisitorRadius.xs),
                      border: Border.all(
                        color: AppColors.mutedGold,
                        width: 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.auto_awesome,
                          size: 12,
                          color: AppColors.mutedGold,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          l10n.isEn ? 'AI PERSONALIZED TOUR' : 'LỘ TRÌNH AI CÁ NHÂN HÓA',
                          style: AppTextStyles.caption.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.6,
                            color: AppColors.antiqueIvory,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.isEn ? 'Tailored Museum Journey' : 'Hành trình khám phá theo sở thích',
                  style: AppTextStyles.cardTitle.copyWith(
                    fontSize: 20,
                    color: AppColors.antiqueIvory,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (museumName.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    museumName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.antiqueIvory.withValues(alpha: 0.82),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                if (interests.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: interests
                        .map(
                          (item) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(VisitorRadius.full),
                              border: Border.all(
                                color: AppColors.mutedGold.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              item,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppColors.antiqueIvory,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
                const SizedBox(height: 14),
                const Divider(color: Colors.white24, height: 1),
                const SizedBox(height: 12),

                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 16,
                          color: AppColors.mutedGold,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          l10n.isEn
                              ? '${tourMinutes(estMinutes)} mins'
                              : '${tourMinutes(estMinutes)} phút',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.antiqueIvory,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.museum_outlined,
                          size: 16,
                          color: AppColors.mutedGold,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          l10n.isEn
                              ? '${stops.length} stops'
                              : '${stops.length} điểm dừng',
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.antiqueIvory,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTravelConnector(Map<String, dynamic> nextStop, AppLocalizations l10n) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            margin: const EdgeInsets.only(left: 29),
            width: 2,
            height: 24,
            color: AppColors.mutedGold.withValues(alpha: 0.5),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              l10n.isEn ? 'Proceed to next stop' : 'Di chuyển sang điểm tiếp theo',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.darkBrown.withValues(alpha: 0.5),
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _localizeAiStopReason(Map<String, dynamic> stop, AppLocalizations l10n) {
    final raw = (stop['reason'] ?? '').toString().trim();
    if (!l10n.isEn || raw.isEmpty) return raw;

    final matched = (stop['matchedInterests'] as List?)
            ?.map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    if (raw.startsWith('Phù hợp sở thích:')) {
      var detail = raw.substring('Phù hợp sở thích:'.length).trim();
      final hasSameRoom = detail.contains('Cùng phòng với điểm trước');
      final hasSameFloor = detail.contains('Cùng tầng với điểm trước');
      detail = detail
          .replaceAll(RegExp(r'Cùng phòng với điểm trước[^.]*\.?'), '')
          .replaceAll(RegExp(r'Cùng tầng với điểm trước[^.]*\.?'), '')
          .trim();
      final topicText = detail.isNotEmpty ? detail : matched.join(', ');
      final base = topicText.isNotEmpty
          ? 'Matches your interest: $topicText'
          : 'Matches your selected interests';
      final suffix = hasSameRoom
          ? ' Same gallery as the previous stop.'
          : (hasSameFloor ? ' Same floor as the previous stop.' : '');
      return '$base$suffix';
    }
    if (raw.contains('Gợi ý bổ sung')) {
      return 'Recommended highlight for this itinerary';
    }
    if (raw.contains('thời gian')) {
      return 'Fits your available schedule';
    }
    if (matched.isNotEmpty) {
      return 'Matches your interest: ${matched.join(', ')}';
    }
    return raw;
  }

  Widget _buildStationNode(
    Map<String, dynamic> stop,
    int orderNo,
    String museumName,
    AppLocalizations l10n,
  ) {
    final artifactId = stop['artifactId']?.toString() ?? '';
    final artifact = AppServices.catalog.artifacts
        .where((a) => a.id == artifactId)
        .firstOrNull;

    final rawGallery = (stop['galleryName'] as String? ?? '').trim();
    final gallery = l10n.isEn
        ? (artifact != null && artifact.location.trim().isNotEmpty
            ? artifact.location.trim()
            : (rawGallery == 'Chưa có thông tin phòng' || rawGallery.isEmpty
                ? 'Gallery'
                : rawGallery))
        : (rawGallery.isNotEmpty ? rawGallery : 'Gian trưng bày');
    final name = (l10n.isEn && artifact != null && artifact.name.trim().isNotEmpty)
        ? artifact.name.trim()
        : (stop['name'] as String? ?? (l10n.isEn ? 'Artifact' : 'Hiện vật'));
    final reason = _localizeAiStopReason(stop, l10n);

    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: BoxDecoration(
        color: VisitorColors.surface1,
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
        border: Border.all(
          color: AppColors.mutedGold.withValues(alpha: 0.35),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepBurgundy.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(VisitorRadius.xl),
          onTap: artifact != null
              ? () => openPage(
                    context,
                    ArtifactDetailScreen(
                      artifact: artifact,
                      museumName: museumName,
                      requireScanToUnlock: true,
                    ),
                  )
              : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Order Circle
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: AppColors.deepBurgundy,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.mutedGold, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.deepBurgundy.withValues(alpha: 0.25),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      '$orderNo',
                      style: const TextStyle(
                        color: AppColors.antiqueIvory,
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),

                // 2. Center: Title, Location, AI Reason Tag & Detail Link
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: AppTextStyles.cardTitle.copyWith(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.darkBrown,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.room_outlined,
                            size: 13,
                            color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              gallery,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.secondaryText,
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (reason.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.mutedGold.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: AppColors.mutedGold.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.auto_awesome,
                                size: 11,
                                color: AppColors.mutedGold,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  reason,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                    color: AppColors.darkBrown,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (artifact != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.lock_outline_rounded,
                              size: 12,
                              color: AppColors.deepBurgundy,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                l10n.isEn ? 'Preview stop (Scan QR on-site)' : 'Xem trước vị trí (Quét QR tại trạm)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.deepBurgundy,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 14,
                              color: AppColors.deepBurgundy,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // 3. Right: Square Rounded Thumbnail
                ClipRRect(
                  borderRadius: BorderRadius.circular(VisitorRadius.md),
                  child: Container(
                    width: 58,
                    height: 58,
                    color: AppColors.antiqueIvory,
                    child: artifact?.imageUrl.isNotEmpty == true
                        ? Image.network(
                            artifact!.imageUrl,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.museum_outlined,
                              size: 26,
                              color: AppColors.deepBurgundy,
                            ),
                          )
                        : const Icon(
                            Icons.museum_outlined,
                            size: 26,
                            color: AppColors.deepBurgundy,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FrostedGlassPill extends StatelessWidget {
  const _FrostedGlassPill({
    required this.child,
    this.radius = 999,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.onTap,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: Material(
          color: Colors.black.withValues(alpha: 0.32),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.24),
              width: 0.85,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: padding,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _TactilePress extends StatefulWidget {
  const _TactilePress({
    required this.child,
    this.onTap,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  State<_TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<_TactilePress> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = reduceHeritageMotion(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => _setPressed(true) : null,
      onTapUp: widget.enabled ? (_) => _setPressed(false) : null,
      onTapCancel: widget.enabled ? () => _setPressed(false) : null,
      onTap: widget.enabled ? widget.onTap : null,
      child: AnimatedScale(
        scale: (_pressed && !reduced) ? 0.97 : 1.0,
        duration: Duration(milliseconds: _pressed ? 100 : 180),
        curve: const Cubic(0.23, 1, 0.32, 1),
        child: widget.child,
      ),
    );
  }
}

class _FeaturedToursSpotlight extends StatefulWidget {
  const _FeaturedToursSpotlight({
    required this.tours,
    required this.l10n,
    required this.resolveCoverUrl,
    required this.onOpenTour,
    required this.onSeeAll,
  });

  final List<Map<String, dynamic>> tours;
  final AppLocalizations l10n;
  final String Function(List<dynamic>) resolveCoverUrl;
  final Future<void> Function(int tourId) onOpenTour;
  final VoidCallback onSeeAll;

  @override
  State<_FeaturedToursSpotlight> createState() => _FeaturedToursSpotlightState();
}

class _FeaturedToursSpotlightState extends State<_FeaturedToursSpotlight> {
  late final PageController _pageController = PageController(viewportFraction: 0.78);
  int _activeIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tours = widget.tours;
    final hasOverflowTile = tours.length > 6;
    final itemCount = hasOverflowTile ? 7 : tours.length;
    final indicatorCount = tours.length.clamp(0, 6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 282,
          child: PageView.builder(
            controller: _pageController,
            padEnds: false,
            physics: const BouncingScrollPhysics(),
            itemCount: itemCount,
            onPageChanged: (idx) {
              if (_activeIndex != idx) {
                setState(() => _activeIndex = idx);
              }
            },
            itemBuilder: (context, index) {
              return RepaintBoundary(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    index == 0 ? 20 : 6,
                    4,
                    index == itemCount - 1 ? 20 : 6,
                    16,
                  ),
                  child: (index == 6 && hasOverflowTile)
                      ? _buildSeeAllPoster(tours.length)
                      : _buildExhibitionCard(tours[index], index),
                ),
              );
            },
          ),
        ),
        if (indicatorCount > 1) ...[
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(indicatorCount, (i) {
              final active = _activeIndex == i;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: const Cubic(0.23, 1, 0.32, 1),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active
                      ? AppColors.deepBurgundy
                      : const Color(0xFFDCD5CB),
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildSeeAllPoster(int totalCount) {
    return _TactilePress(
      onTap: widget.onSeeAll,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFFF6F2EB),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xFFE7DDD0)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: const BoxDecoration(
                color: AppColors.deepBurgundy,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.arrow_forward_rounded,
                color: Color(0xFFF3D69D),
                size: 22,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.l10n.isEn
                  ? 'View all\n$totalCount tours'
                  : 'Xem tất cả\n$totalCount tuyến',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.deepBurgundy,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExhibitionCard(Map<String, dynamic> tour, int index) {
    final l10n = widget.l10n;
    final tourId = tour['id'] as int;
    final title = (tour['title'] ?? '').toString();
    final desc = (tour['description'] ?? '').toString();
    final minutes = tour['estimatedMinutes'] ?? 45;
    final tourItems = (tour['items'] as List?) ?? const [];
    final stopCount = tourItems.length;
    final operationalStatus = (tour['operationalStatus'] ?? 'active').toString().toLowerCase();
    final unavailableStopCount = (tour['unavailableStopCount'] as num?)?.toInt() ?? 0;
    final isPausedOrMaint = operationalStatus == 'paused' ||
        operationalStatus == 'archived' ||
        unavailableStopCount > 0;
    final coverUrl = widget.resolveCoverUrl(tourItems);
    final artKinds = ['artifact_1', 'artifact_2', 'artifact_3', 'museum'];
    final fallbackKind = artKinds[index % artKinds.length];

    return _TactilePress(
      onTap: () => widget.onOpenTour(tourId),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1F1614),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF211411).withValues(alpha: 0.10),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            coverUrl.isNotEmpty
                ? Image.network(
                    coverUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => HeritageArt(
                      kind: fallbackKind,
                      height: 264,
                    ),
                  )
                : HeritageArt(
                    kind: fallbackKind,
                    height: 264,
                  ),
            // Smooth multi-stop gallery scrim
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFF140D0B).withValues(alpha: 0.22),
                    Colors.transparent,
                    const Color(0xFF1A110E).withValues(alpha: 0.45),
                    const Color(0xFF130B09).withValues(alpha: 0.93),
                  ],
                  stops: const [0.0, 0.36, 0.64, 1.0],
                ),
              ),
            ),
            // Top bar: Real Optical Frosted Duration Pill + Editorial Plate Index
            Positioned(
              top: 14,
              left: 14,
              right: 14,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.38),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            l10n.isEn
                                ? '$minutes min · $stopCount stops'
                                : '$minutes phút · $stopCount trạm',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 11,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (isPausedOrMaint)
              Positioned(
                top: 48,
                left: 14,
                right: 14,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7).withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      operationalStatus == 'paused'
                          ? (l10n.isEn ? 'Paused' : 'Tạm ngưng')
                          : (l10n.isEn
                              ? 'Paused · $unavailableStopCount in maintenance'
                              : 'Tạm ngưng · $unavailableStopCount bảo trì'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                ),
              ),
            // Bottom editorial caption + nested circular glass arrow
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.cardTitle.copyWith(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w500,
                            height: 1.22,
                          ),
                        ),
                        if (desc.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            desc,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.caption.copyWith(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.arrow_forward_rounded,
                      size: 17,
                      color: AppColors.deepBurgundy,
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
}
