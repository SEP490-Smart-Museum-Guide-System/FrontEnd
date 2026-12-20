import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/localization/app_localizations.dart';
import '../../models/notification_item.dart';
import '../../services/app_preferences.dart';
import '../../services/notification_controller.dart';
import '../../widgets/museum_ui.dart';
import '../../widgets/backend_panel.dart';
import '../../widgets/tour_duration_selector.dart';
import '../../widgets/tour_pass_gate.dart';
import '../../services/backend_api.dart';
import '../../services/app_services.dart';
import '../../services/personalized_tour_api.dart';
import '../../services/visitor_experience_api.dart';
import '../museum/visit_progress_screen.dart';
import '../museum/visitor_directory_screen.dart';
import '../artifact/artifact_detail_screen.dart';

class PublishedToursScreen extends StatefulWidget {
  const PublishedToursScreen({
    super.key,
    required this.museumId,
    this.maxMinutes,
  });
  final int museumId;
  final int? maxMinutes;

  @override
  State<PublishedToursScreen> createState() => _PublishedToursScreenState();
}

class _PublishedToursScreenState extends State<PublishedToursScreen> {
  int _selectedTab = 0;
  int _availableMinutes = 60;
  final Set<int> _selectedTopicIds = {};
  List<Map<String, dynamic>> _topics = [];
  bool _loadingTopics = false;
  bool _isRecommending = false;
  Map<String, dynamic>? _recommendationResult;
  String? _recommendError;
  int _passRefreshToken = 0;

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
        .where((m) => m.id == widget.museumId.toString())
        .firstOrNull
        ?.imageUrl;
    return museumImg?.trim() ?? '';
  }

  Widget _buildThumb(String imageUrl, {double size = 56, String fallbackKind = 'artifact_1'}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: size,
        height: size,
        color: const Color(0xFFE6D8C1),
        child: imageUrl.isNotEmpty
            ? Image.network(
                imageUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => HeritageArt(kind: fallbackKind, height: size),
              )
            : HeritageArt(kind: fallbackKind, height: size),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadTopics();
  }

  Future<void> _loadTopics() async {
    setState(() => _loadingTopics = true);
    try {
      final topics = await VisitorExperienceApi.getMuseumTopics(widget.museumId);
      if (mounted) setState(() => _topics = topics);
    } catch (_) {
      // Ignored
    } finally {
      if (mounted) setState(() => _loadingTopics = false);
    }
  }

  Future<void> _onRecommend() async {
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: widget.museumId,
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    setState(() {
      _isRecommending = true;
      _recommendError = null;
    });
    try {
      final res = await VisitorExperienceApi.recommendCuratedTour(
        museumId: widget.museumId,
        availableMinutes: _availableMinutes,
        topicIds: _selectedTopicIds.toList(),
      );
      if (mounted) {
        setState(() => _recommendationResult = res);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _recommendError = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) {
        setState(() => _isRecommending = false);
      }
    }
  }

  Future<void> _startRecommendedVisit(int tourId, {int? tourVersionId}) async {
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: widget.museumId,
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    setState(() {
      _isRecommending = true;
      _recommendError = null;
    });
    try {
      // Tự động lưu vào lộ trình cá nhân đã lưu khi khách bấm Bắt đầu chuyến tham quan
      try {
        int? resolvedVersionId = tourVersionId;
        if (resolvedVersionId == null) {
          final verRes = await BackendApi.request('tours/$tourId/public-version');
          resolvedVersionId = verRes['id'] as int?;
        }
        if (resolvedVersionId != null) {
          final savedRoute = await VisitorExperienceApi.saveRoute(
            tourVersionId: resolvedVersionId,
            availableMinutes: _availableMinutes,
            topicIds: _selectedTopicIds.toList(),
          );
          await PersonalizedTourApi.unhideSavedId('curated:$tourId');
          if (savedRoute['id'] != null) {
            await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
          }
        }
      } catch (_) {}

      final visit = await VisitorExperienceApi.startVisit(
        widget.museumId,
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
      }
    } catch (e) {
      if (mounted) {
        setState(() => _recommendError = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isRecommending = false);
    }
  }

  Widget _buildTabItem(int index, String label, IconData icon) {
    final isSelected = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedTab = index),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.deepBurgundy : VisitorColors.surface2,
            borderRadius: BorderRadius.circular(VisitorRadius.md),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: isSelected ? AppColors.antiqueIvory : AppColors.darkBrown,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: isSelected ? AppColors.antiqueIvory : AppColors.darkBrown,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSmartMatchTab(BuildContext context, AppLocalizations l10n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: VisitorColors.surface2,
            borderRadius: BorderRadius.circular(VisitorRadius.md),
            border: Border.all(color: VisitorColors.borderSubtle),
          ),
          child: Row(
            children: [
              const Icon(Icons.verified_outlined, color: AppColors.deepBurgundy, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.isEn
                      ? 'Smart Match: Discover officially curated museum routes tailored to your schedule and favorite topics.'
                      : 'Gợi ý thông minh: Tìm và xếp hạng các tuyến tham quan chuẩn của bảo tàng phù hợp nhất với quỹ thời gian và chủ đề bạn yêu thích.',
                  style: AppTextStyles.caption.copyWith(color: AppColors.darkBrown, height: 1.3),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TourDurationSelector(
          title: l10n.isEn ? 'How much time do you have?' : 'Bạn có bao nhiêu thời gian?',
          requiredField: false,
          minutes: _availableMinutes,
          enabled: !_isRecommending,
          onChanged: (v) => setState(() => _availableMinutes = v),
        ),
        if (_loadingTopics) ...[
          const SizedBox(height: 14),
          const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())),
        ] else if (_topics.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            l10n.isEn ? 'Interested topics (optional):' : 'Chủ đề quan tâm (tùy chọn):',
            style: AppTextStyles.cardTitle,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _topics.map((t) {
              final id = t['id'] as int;
              final name = (t['name'] ?? '').toString();
              final isSel = _selectedTopicIds.contains(id);
              return FilterChip(
                label: Text(name),
                labelStyle: AppTextStyles.bodySmall.copyWith(
                  color: isSel ? AppColors.antiqueIvory : AppColors.darkBrown,
                  fontWeight: isSel ? FontWeight.w600 : FontWeight.normal,
                ),
                checkmarkColor: AppColors.antiqueIvory,
                selected: isSel,
                selectedColor: AppColors.deepBurgundy,
                backgroundColor: VisitorColors.surface2,
                onSelected: _isRecommending ? null : (selected) {
                  setState(() {
                    if (selected) {
                      _selectedTopicIds.add(id);
                    } else {
                      _selectedTopicIds.remove(id);
                    }
                  });
                },
              );
            }).toList(),
          ),
        ],
        const SizedBox(height: 18),
        PrimaryButton(
          label: _isRecommending
              ? (l10n.isEn ? 'Evaluating tours…' : 'Đang tìm tour phù hợp…')
              : (l10n.isEn ? 'Find Best Matching Tour' : 'Gợi ý tour phù hợp nhất'),
          icon: Icons.psychology_outlined,
          onPressed: _isRecommending ? null : _onRecommend,
        ),
        if (_recommendError != null) ...[
          const SizedBox(height: 14),
          Notice(_recommendError!),
        ],
        if (_recommendationResult != null) ...[
          const SizedBox(height: 18),
          _buildRecommendationResultView(context, l10n),
        ],
      ],
    );
  }

  String _localizedRecExplanation(Map<String, dynamic> rec, AppLocalizations l10n) {
    final raw = (rec['explanation'] ?? '').toString();
    if (!l10n.isEn) return raw;
    final matchedIds = (rec['matchedTopicIds'] as List?)
            ?.map((e) => e is int ? e : int.tryParse('$e'))
            .whereType<int>()
            .toList() ??
        const <int>[];
    final requestedCount = _selectedTopicIds.length;
    final estMinutes = rec['estimatedMinutes'] is num ? (rec['estimatedMinutes'] as num).round() : _availableMinutes;
    final stopCount = (rec['artifactIds'] as List?)?.length ?? 0;
    final matchedNames = <String>[];
    for (final id in matchedIds) {
      final t = _topics.firstWhere(
        (m) => m['id'] == id,
        orElse: () => <String, dynamic>{},
      );
      final name = (t['name'] ?? t['nameEn'] ?? '').toString().trim();
      if (name.isNotEmpty) matchedNames.add(name);
    }
    final topicPart = requestedCount == 0
        ? 'Suitable for general exploration'
        : matchedIds.isNotEmpty
            ? 'Matches ${matchedIds.length}/$requestedCount selected topic${requestedCount > 1 ? 's' : ''}'
                '${matchedNames.isNotEmpty ? ' (${matchedNames.join(', ')})' : ''}'
            : 'Does not match selected topics';
    return '$topicPart. Estimated duration $estMinutes/$_availableMinutes mins ($stopCount stops).';
  }

  Widget _buildRecommendationResultView(BuildContext context, AppLocalizations l10n) {
    final recs = (_recommendationResult!['recommendations'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final fallbackCode = _recommendationResult!['fallbackCode'] as String?;
    final rawFallbackExplanation = _recommendationResult!['fallbackExplanation'] as String?;
    final fallbackSuggestion = _recommendationResult!['fallbackSuggestion'] as Map<String, dynamic>?;
    String? fallbackExplanation = rawFallbackExplanation;
    if (l10n.isEn) {
      final sugTitle = (fallbackSuggestion?['title'] ?? 'Suggested Tour').toString();
      final sugMins = fallbackSuggestion?['estimatedMinutes'] is num
          ? (fallbackSuggestion!['estimatedMinutes'] as num).round()
          : 0;
      if (fallbackCode == 'NO_PUBLIC_TOUR') {
        fallbackExplanation = 'This museum currently has no published tour versions.';
      } else if (fallbackCode == 'TIME_TOO_SHORT' && fallbackSuggestion != null) {
        final extra = (sugMins - _availableMinutes).clamp(1, 1440);
        fallbackExplanation = 'No tour fits within $_availableMinutes mins. Shortest tour is "$sugTitle" ($sugMins mins, needs $extra more mins).';
      } else if (fallbackCode == 'NO_INTEREST_MATCH' && fallbackSuggestion != null) {
        fallbackExplanation = 'No tour within $_availableMinutes mins matches your selected topics. Suggested highlight tour: "$sugTitle" ($sugMins mins).';
      }
    }

    if (recs.isNotEmpty) {
      final rec = recs.first;
      final tourId = rec['tourId'] as int;
      final tourVersionId = rec['tourVersionId'] as int;
      final totalScore = rec['totalScore'] is num ? (rec['totalScore'] as num).toDouble() : 1.0;
      final matchPercent = (totalScore * 100).toInt().clamp(0, 100);
      final explanation = _localizedRecExplanation(rec, l10n);
      final artifactCount = (rec['artifactIds'] as List?)?.length ?? 0;

      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: VisitorColors.surface1,
          borderRadius: BorderRadius.circular(VisitorRadius.xl),
          border: Border.all(color: AppColors.mutedGold, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: AppColors.deepBurgundy.withValues(alpha: 0.06),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.deepBurgundy,
                    borderRadius: BorderRadius.circular(VisitorRadius.sm),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.star_rounded, size: 14, color: AppColors.antiqueIvory),
                      const SizedBox(width: 4),
                      Text(
                        l10n.isEn ? 'Best Match: $matchPercent%' : 'Khớp $matchPercent%',
                        style: const TextStyle(
                          color: AppColors.antiqueIvory,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Text(
                  l10n.isEn ? 'Recommended Route' : 'Đề xuất hàng đầu',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.mutedGold,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              rec['title'] ?? '',
              style: AppTextStyles.cardTitle.copyWith(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            if ((rec['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                rec['description'],
                style: AppTextStyles.bodySmall.copyWith(color: AppColors.darkBrown.withValues(alpha: 0.8)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule_rounded, size: 14, color: AppColors.darkBrown.withValues(alpha: 0.6)),
                    const SizedBox(width: 4),
                    Text(
                      l10n.isEn ? '${rec['estimatedMinutes']} mins' : '${rec['estimatedMinutes']} phút',
                      style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.flag_outlined, size: 14, color: AppColors.darkBrown.withValues(alpha: 0.6)),
                    const SizedBox(width: 4),
                    Text(
                      l10n.isEn ? '$artifactCount stops' : '$artifactCount điểm dừng',
                      style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ),
            if (explanation.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: VisitorColors.surface2,
                  borderRadius: BorderRadius.circular(VisitorRadius.md),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 16, color: AppColors.deepBurgundy),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        explanation,
                        style: AppTextStyles.caption.copyWith(color: AppColors.darkBrown),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            PrimaryButton(
              label: l10n.isEn ? 'Start Curated Tour' : 'Bắt đầu chuyến tham quan',
              icon: Icons.play_arrow_rounded,
              onPressed: _isRecommending
                  ? null
                  : () => _startRecommendedVisit(
                        tourId,
                        tourVersionId: tourVersionId,
                      ),
            ),
            const SizedBox(height: 8),
            SecondaryButton(
              label: l10n.isEn ? 'Tour Details' : 'Xem chi tiết',
              icon: Icons.visibility_outlined,
              onPressed: () => openPage(
                context,
                PublishedTourDetailScreen(
                  tourId: tourId,
                  selectedTopicIds: _selectedTopicIds.toList(),
                  availableMinutes: _availableMinutes,
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Fallback UI
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.deepBurgundy.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
        border: Border.all(color: AppColors.deepBurgundy.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, color: AppColors.deepBurgundy, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  fallbackExplanation ??
                      (l10n.isEn
                          ? 'No curated tour matches this duration.'
                          : 'Chưa có tour có sẵn nào khớp với thời gian này.'),
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.deepBurgundy,
                  ),
                ),
              ),
            ],
          ),
          if (fallbackSuggestion != null) ...[
            const SizedBox(height: 14),
            Text(
              l10n.isEn ? 'Closest museum tour available:' : 'Tour thay thế gần nhất của bảo tàng:',
              style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            InkWell(
              onTap: () => openPage(
                context,
                PublishedTourDetailScreen(tourId: fallbackSuggestion['tourId'] as int),
              ),
              borderRadius: BorderRadius.circular(VisitorRadius.md),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(VisitorRadius.md),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.deepBurgundy,
                        borderRadius: BorderRadius.circular(VisitorRadius.sm),
                      ),
                      child: const Icon(Icons.route_outlined, color: AppColors.antiqueIvory, size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            fallbackSuggestion['title'] ?? '',
                            style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            l10n.isEn
                                ? '${fallbackSuggestion['estimatedMinutes']} mins • ${(fallbackSuggestion['artifactIds'] as List?)?.length ?? 0} stops'
                                : '${fallbackSuggestion['estimatedMinutes']} phút • ${(fallbackSuggestion['artifactIds'] as List?)?.length ?? 0} điểm dừng',
                            style: AppTextStyles.caption,
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppColors.secondaryText),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          // Bridge to AI Personalized Route
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.antiqueIvory,
              borderRadius: BorderRadius.circular(VisitorRadius.md),
              border: Border.all(color: AppColors.mutedGold),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome, color: AppColors.deepBurgundy, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      l10n.isEn ? 'Need a flexible route?' : 'Bạn cần thời gian linh hoạt hơn?',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.isEn
                      ? 'AI can build an itinerary from scratch to match your exact $_availableMinutes minutes schedule.'
                      : 'AI có thể tự động nhặt các hiện vật lẻ để ghép lộ trình vừa khít với $_availableMinutes phút của bạn.',
                  style: AppTextStyles.caption.copyWith(color: AppColors.darkBrown),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16, color: AppColors.deepBurgundy),
                    label: Text(
                      l10n.isEn ? 'Create Custom AI Route' : 'Chuyển sang AI tạo lộ trình',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.deepBurgundy,
                      side: const BorderSide(color: AppColors.deepBurgundy),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final museumName = AppServices.catalog.museumName(widget.museumId.toString());

    return MuseumPage(
      back: true,
      title: l10n.isEn ? 'Curated Tours' : 'Các tuyến tham quan',
      subtitle: museumName,
      children: [
        Eyebrow(l10n.isEn ? 'THEMATIC EXPLORATION ROUTES' : 'TUYẾN KHÁM PHÁ CHỦ ĐỀ'),
        const SizedBox(height: 6),
        Text(l10n.isEn ? 'Available Curated Tours' : 'Tuyến tham quan có sẵn', style: AppTextStyles.pageTitle),
        if (widget.maxMinutes != null) ...[
          const SizedBox(height: 6),
          Text(
            l10n.isEn ? 'Filtered by max duration ${widget.maxMinutes} mins' : 'Lọc theo thời lượng tối đa ${widget.maxMinutes} phút',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.deepBurgundy,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 14),
        TourPassStatusBanner(
          museumId: widget.museumId,
          museumName: museumName,
          refreshToken: _passRefreshToken,
          onPassChanged: () {
            if (mounted) setState(() => _passRefreshToken++);
          },
        ),

        // Tabs: Tất cả tuyến vs Gợi ý thông minh (WF-02) vs Lộ trình đã lưu (F05)
        Row(
          children: [
            _buildTabItem(0, l10n.isEn ? 'All Tours' : 'Tất cả tuyến', Icons.list_alt_rounded),
            const SizedBox(width: 8),
            _buildTabItem(1, l10n.isEn ? 'Smart Match' : 'Gợi ý phù hợp', Icons.auto_awesome_outlined),
            const SizedBox(width: 8),
            _buildTabItem(2, l10n.isEn ? 'Saved' : 'Đã lưu', Icons.bookmark_outline),
          ],
        ),
        const SizedBox(height: 16),

        if (_selectedTab == 0)
        BackendPanel(
          resourceKey: 'published-tours:${l10n.locale.languageCode}:${widget.museumId}:${widget.maxMinutes}',
          load: () => BackendApi.list('tours?museumId=${widget.museumId}'),
          builder: (data, reload) {
            final rows = (data as List)
                .cast<Map<String, dynamic>>()
                .where(
                  (t) =>
                      widget.maxMinutes == null ||
                      (t['estimatedMinutes'] as num) <= widget.maxMinutes!,
                )
                .toList();
            return Column(
              children: [
                if (rows.isEmpty)
                  Notice(l10n.isEn ? 'No matching curated tours found.' : 'Chưa có tuyến đã xuất bản phù hợp.')
                else
                  for (var idx = 0; idx < rows.length; idx++)
                    () {
                      final tour = rows[idx];
                      final tourItems = (tour['items'] as List?) ?? const [];
                      final operationalStatus = (tour['operationalStatus'] ?? 'active').toString().toLowerCase();
                      final unavailableStopCount = (tour['unavailableStopCount'] as num?)?.toInt() ?? 0;
                      final isPausedOrMaint = operationalStatus == 'paused' ||
                          operationalStatus == 'archived' ||
                          unavailableStopCount > 0;
                      final thumbUrl = _resolveArtifactImageUrl(tourItems);
                      final artKinds = ['artifact_1', 'artifact_2', 'artifact_3', 'museum'];
                      final fallbackKind = artKinds[idx % artKinds.length];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: InkWell(
                          onTap: () => openPage(
                            context,
                            PublishedTourDetailScreen(tourId: tour['id'] as int),
                          ),
                          borderRadius: BorderRadius.circular(VisitorRadius.xl),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isPausedOrMaint
                                  ? const Color(0xFFFFFBF2)
                                  : VisitorColors.surface1,
                              borderRadius: BorderRadius.circular(VisitorRadius.xl),
                              border: Border.all(
                                color: isPausedOrMaint
                                    ? const Color(0xFFD97706).withValues(alpha: 0.45)
                                    : AppColors.mutedGold.withValues(alpha: 0.32),
                              ),
                            ),
                            child: Row(
                              children: [
                                _buildThumb(thumbUrl, size: 60, fallbackKind: fallbackKind),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        tour['title'] ?? '',
                                        style: AppTextStyles.cardTitle.copyWith(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (isPausedOrMaint) ...[
                                        const SizedBox(height: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFEF3C7),
                                            borderRadius: BorderRadius.circular(VisitorRadius.xs),
                                            border: Border.all(
                                              color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.build_circle_outlined,
                                                size: 12,
                                                color: Color(0xFF92400E),
                                              ),
                                              const SizedBox(width: 4),
                                              Flexible(
                                                child: Text(
                                                  operationalStatus == 'paused'
                                                      ? (l10n.isEn ? 'Temporarily paused' : 'Tạm ngưng nhận khách')
                                                      : operationalStatus == 'archived'
                                                          ? (l10n.isEn ? 'Archived' : 'Đã lưu trữ')
                                                          : (l10n.isEn
                                                              ? 'Paused · $unavailableStopCount stop(s) in maintenance'
                                                              : 'Tạm ngưng · $unavailableStopCount hiện vật bảo trì'),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF92400E),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 10,
                                        runSpacing: 4,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.schedule_rounded,
                                                size: 13,
                                                color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                l10n.isEn ? '${tour['estimatedMinutes']} mins' : '${tour['estimatedMinutes']} phút',
                                                style: AppTextStyles.caption.copyWith(
                                                  color: AppColors.darkBrown.withValues(alpha: 0.8),
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.flag_outlined,
                                                size: 13,
                                                color: AppColors.deepBurgundy.withValues(alpha: 0.75),
                                              ),
                                              const SizedBox(width: 4),
                                              Text(
                                                l10n.isEn ? '${tourItems.length} stops' : '${tourItems.length} điểm dừng',
                                                style: AppTextStyles.caption.copyWith(
                                                  color: AppColors.darkBrown.withValues(alpha: 0.8),
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  size: 14,
                                  color: AppColors.darkBrown.withValues(alpha: 0.35),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }(),
              ],
            );
          },
        )
        else if (_selectedTab == 1)
          _buildSmartMatchTab(context, l10n)
        else
          // Tab 2: Saved Routes (GET /api/tours/saved-routes)
          FutureBuilder<List<Map<String, dynamic>>>(
            future: VisitorExperienceApi.getSavedRoutes(museumId: widget.museumId),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ));
              }
              final saved = snapshot.data ?? [];
              if (saved.isEmpty) {
                return Column(
                  children: [
                    Notice(l10n.isEn
                        ? 'You have not saved any routes for this museum. Click "Save Route" when viewing a tour to remember.'
                        : 'Bạn chưa lưu lộ trình nào cho bảo tàng này. Khi xem chi tiết tuyến tham quan, bấm "Lưu lộ trình" để ghi nhớ.'),
                  ],
                );
              }
              return Column(
                children: [
                  for (final item in saved)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        onTap: () {
                          final tourId = item['tourId'] as int?;
                          if (tourId != null) {
                            openPage(
                              context,
                              PublishedTourDetailScreen(
                                tourId: tourId,
                                savedRoute: item,
                              ),
                            );
                          }
                        },
                        borderRadius: BorderRadius.circular(VisitorRadius.xl),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: VisitorColors.surface1,
                            borderRadius: BorderRadius.circular(VisitorRadius.xl),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: AppColors.mutedGold,
                                  borderRadius: BorderRadius.circular(VisitorRadius.md),
                                ),
                                child: const Icon(
                                  Icons.bookmark,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item['title'] ?? (l10n.isEn ? 'Saved Route' : 'Lộ trình đã lưu'),
                                      style: AppTextStyles.cardTitle.copyWith(
                                        fontSize: 16,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Text(
                                          l10n.isEn ? '${item['estimatedMinutes'] ?? item['availableMinutes']} mins' : '${item['estimatedMinutes'] ?? item['availableMinutes']} phút',
                                          style: AppTextStyles.caption.copyWith(
                                            color: AppColors.deepBurgundy,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(width: 14),
                                        Text(
                                          l10n.isEn ? '${(item['artifactIds'] as List?)?.length ?? 0} stops' : '${(item['artifactIds'] as List?)?.length ?? 0} trạm dừng',
                                          style: AppTextStyles.caption.copyWith(
                                            color: AppColors.darkBrown.withValues(alpha: 0.7),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    ...() {
                                      final verStatus = (item['versionStatus'] ?? '').toString().toLowerCase();
                                      final opStatus = (item['tourOperationalStatus'] ?? 'active').toString().toLowerCase();
                                      final unavailCount = (item['unavailableStopCount'] as num?)?.toInt() ?? 0;
                                      String? warnLabel;
                                      if (verStatus == 'withdrawn') {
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
                                      if (warnLabel == null) return const <Widget>[];
                                      return <Widget>[
                                        const SizedBox(height: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFFFBEB),
                                            borderRadius: BorderRadius.circular(999),
                                            border: Border.all(
                                              color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
                                            ),
                                          ),
                                          child: Text(
                                            warnLabel,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF92400E),
                                            ),
                                          ),
                                        ),
                                      ];
                                    }(),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.arrow_forward_ios_rounded,
                                size: 14,
                                color: AppColors.mutedGold,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        if (widget.maxMinutes != null)
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: () =>
                  openPage(context, PublishedToursScreen(museumId: widget.museumId)),
              child: Text(l10n.isEn ? 'View all available tours' : 'Xem tất cả tuyến tham quan'),
            ),
          ),
      ],
    );
  }
}

class PublishedTourDetailScreen extends StatefulWidget {
  const PublishedTourDetailScreen({
    super.key,
    required this.tourId,
    this.selectedTopicIds,
    this.availableMinutes,
    this.savedRoute,
  });
  final int tourId;
  final List<int>? selectedTopicIds;
  final int? availableMinutes;
  final Map<String, dynamic>? savedRoute;
  @override
  State<PublishedTourDetailScreen> createState() =>
      _PublishedTourDetailScreenState();
}

class _PublishedTourDetailScreenState extends State<PublishedTourDetailScreen> {
  bool _busy = false;
  bool _savingRoute = false;
  bool _routeSaved = false;
  String? _error;
  bool _savedVersionConflict = false;
  bool _isDescriptionExpanded = false;
  int? _matchingActiveVisitId;
  int _passRefreshToken = 0;
  int _liveRefreshKey = 0;
  StreamSubscription<NotificationItem>? _notifSub;

  Future<void> _saveRouteOnly(Map<String, dynamic> tour) async {
    if (_savingRoute) return;
    final museumId = tour['museumId'] as int;
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: museumId,
      museumName: AppServices.catalog.museumName('$museumId'),
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    setState(() {
      _savingRoute = true;
      _error = null;
    });
    try {
      final versionRes = await BackendApi.request('tours/${widget.tourId}/public-version');
      final versionId = versionRes['id'] as int?;
      if (versionId == null) {
        throw Exception('Không xác định được phiên bản tuyến để lưu.');
      }
      final minutes = widget.availableMinutes ??
          (tour['estimatedMinutes'] is num ? (tour['estimatedMinutes'] as num).toInt() : 60);
      final savedRoute = await VisitorExperienceApi.saveRoute(
        tourVersionId: versionId,
        availableMinutes: minutes,
        topicIds: widget.selectedTopicIds,
      );
      await PersonalizedTourApi.unhideSavedId('curated:${widget.tourId}');
      if (savedRoute['id'] != null) {
        await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
      }
      if (!mounted) return;
      setState(() => _routeSaved = true);
      final isEn = context.l10n.isEn;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isEn
                ? 'Saved to your Saved Journeys.'
                : 'Đã lưu hành trình vào mục Hành trình đã lưu.',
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
      if (mounted) setState(() => _savingRoute = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _checkActiveVisit();
    _notifSub = NotificationController.instance.onNewNotification.listen((item) {
      if (!mounted) return;
      if (item.type == 'TOUR_ARTIFACT_MAINTENANCE' ||
          item.type == 'TOUR_WITHDRAWN') {
        _checkActiveVisit();
        setState(() => _liveRefreshKey++);
      }
    });
  }

  @override
  void dispose() {
    _notifSub?.cancel();
    super.dispose();
  }

  Future<void> _checkActiveVisit() async {
    final existing = VisitorSession.activeVisit;
    if (existing != null &&
        existing['tourId'] == widget.tourId &&
        existing['status'] == 'InProgress') {
      if (mounted) {
        setState(() => _matchingActiveVisitId = existing['id'] as int?);
      }
      return;
    }

    try {
      final list = await BackendApi.list('visits/me?status=InProgress');
      final matched = list.cast<Map<String, dynamic>>().firstWhere(
        (v) => v['tourId'] == widget.tourId,
        orElse: () => <String, dynamic>{},
      );
      if (mounted) {
        setState(() {
          _matchingActiveVisitId = matched.isNotEmpty ? (matched['id'] as int?) : null;
        });
      }
    } catch (_) {}
  }

  Future<void> _autoSaveAndStartTour(Map<String, dynamic> tour) async {
    if (_matchingActiveVisitId != null) {
      try {
        final versionRes = await BackendApi.request('tours/${widget.tourId}/public-version');
        final versionId = versionRes['id'] as int?;
        final minutes = widget.availableMinutes ??
            (tour['estimatedMinutes'] is num ? (tour['estimatedMinutes'] as num).toInt() : 60);
        if (versionId != null) {
          final savedRoute = await VisitorExperienceApi.saveRoute(
            tourVersionId: versionId,
            availableMinutes: minutes,
            topicIds: widget.selectedTopicIds,
          );
          await PersonalizedTourApi.unhideSavedId('curated:${widget.tourId}');
          if (savedRoute['id'] != null) {
            await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
          }
        }
      } catch (e) {
        debugPrint('Auto saveRoute (active visit) failed: $e');
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => VisitProgressScreen(visitId: _matchingActiveVisitId!),
        ),
      );
      if (mounted) _checkActiveVisit();
      return;
    }
    final museumId = tour['museumId'] as int;
    final unlocked = await TourPassGate.ensureUnlocked(
      context,
      museumId: museumId,
      museumName: AppServices.catalog.museumName('$museumId'),
      onPassActivated: () {
        if (mounted) setState(() => _passRefreshToken++);
      },
    );
    if (!unlocked || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _savedVersionConflict = false;
    });
    try {
      final savedRouteId = widget.savedRoute?['id'] as int?;
      final Map<String, dynamic> visit;
      if (savedRouteId != null) {
        // Nếu mở từ Hành trình cá nhân đã lưu (đang ghim phiên bản cũ như v1),
        // bắt đầu chuyến tham quan theo đúng savedRouteId để giữ nguyên phiên bản v1 đã lưu!
        final res = await BackendApi.request(
          'visits',
          method: 'POST',
          body: {
            'museumId': museumId,
            'savedRouteId': savedRouteId,
          },
        );
        visit = Map<String, dynamic>.from(res as Map);
        VisitorSession.activeVisit = visit;
      } else {
        // Tự động lưu lộ trình vào Hành trình cá nhân đã lưu khi khách bấm Bắt đầu chuyến tham quan mới
        try {
          final versionRes = await BackendApi.request('tours/${widget.tourId}/public-version');
          final versionId = versionRes['id'] as int?;
          final minutes = widget.availableMinutes ??
              (tour['estimatedMinutes'] is num ? (tour['estimatedMinutes'] as num).toInt() : 60);
          if (versionId != null) {
            final savedRoute = await VisitorExperienceApi.saveRoute(
              tourVersionId: versionId,
              availableMinutes: minutes,
              topicIds: widget.selectedTopicIds,
            );
            await PersonalizedTourApi.unhideSavedId('curated:${widget.tourId}');
            if (savedRoute['id'] != null) {
              await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
            }
          }
        } catch (e) {
          debugPrint('Auto saveRoute failed: $e');
        }

        visit = await VisitorExperienceApi.startVisit(
          museumId,
          tourId: widget.tourId,
        );
      }
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VisitProgressScreen(
              visitId: visit['id'] as int,
            ),
          ),
        );
        if (mounted) _checkActiveVisit();
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      final lowerMsg = msg.toLowerCase();
      final isVersionOrStateError = lowerMsg.contains('thu hồi') ||
          lowerMsg.contains('bảo trì') ||
          lowerMsg.contains('tạm ngưng') ||
          lowerMsg.contains('lưu trữ') ||
          lowerMsg.contains('không còn khả dụng');
      if (widget.savedRoute != null && isVersionOrStateError) {
        if (mounted) {
          setState(() {
            _savedVersionConflict = true;
            _error = msg;
          });
          final isEn = AppPreferences.instance.language == 'en';
          final tourTitle = (tour['title'] ?? '').toString();
          final action = await showModalBottomSheet<String>(
            context: context,
            backgroundColor: Colors.white,
            showDragHandle: true,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(VisitorRadius.xxl),
              ),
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
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFFFCD34D),
                            ),
                          ),
                          child: const Icon(
                            Icons.history_toggle_off_rounded,
                            color: Color(0xFFB45309),
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isEn
                                    ? 'Saved Version Unavailable'
                                    : 'Phiên bản đã lưu không còn khả dụng',
                                style: AppTextStyles.cardTitle.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.darkBrown,
                                ),
                              ),
                              if (tourTitle.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  tourTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.secondaryText,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(VisitorRadius.lg),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        msg,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: const Color(0xFF78350F),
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
                        onPressed: () => Navigator.pop(ctx, 'switch_latest'),
                        icon: const Icon(Icons.update_rounded, size: 19),
                        label: Text(
                          isEn
                              ? 'Switch to Latest Version'
                              : 'Chuyển sang phiên bản mới nhất',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.darkBrown,
                          side: BorderSide(
                            color: AppColors.mutedGold.withValues(alpha: 0.5),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(VisitorRadius.lg),
                          ),
                        ),
                        onPressed: () => Navigator.pop(ctx, 'close'),
                        child: Text(
                          isEn ? 'Close' : 'Đóng',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          if (action == 'switch_latest' && mounted) {
            await Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => PublishedTourDetailScreen(
                  tourId: widget.tourId,
                ),
              ),
            );
          }
        }
        return;
      }
      if (msg.contains('đang có lượt tham quan') || (msg.contains('409') && !isVersionOrStateError)) {
        try {
          final list = await BackendApi.list('visits/me?status=InProgress');
          final active = list.firstWhere(
            (v) => v['museumId'] == museumId,
            orElse: () => list.isNotEmpty ? list.first : <String, dynamic>{},
          );
          if (active.isNotEmpty && mounted) {
            final isEn = AppPreferences.instance.language == 'en';
            final activeId = active['id'] as int;
            final museumName = AppServices.catalog.museumName(museumId.toString());

            if (active['tourId'] == widget.tourId) {
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VisitProgressScreen(visitId: activeId),
                ),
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
              await Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => VisitProgressScreen(visitId: activeId),
                ),
              );
            } else if (action == 'end_and_start') {
              setState(() {
                _busy = true;
                _error = null;
              });
              try {
                await VisitorExperienceApi.abandonVisit(activeId);
                VisitorSession.clear();
                try {
                  final versionRes = await BackendApi.request('tours/${widget.tourId}/public-version');
                  final versionId = versionRes['id'] as int?;
                  final minutes = widget.availableMinutes ??
                      (tour['estimatedMinutes'] is num ? (tour['estimatedMinutes'] as num).toInt() : 60);
                  if (versionId != null) {
                    final savedRoute = await VisitorExperienceApi.saveRoute(
                      tourVersionId: versionId,
                      availableMinutes: minutes,
                      topicIds: widget.selectedTopicIds,
                    );
                    await PersonalizedTourApi.unhideSavedId('curated:${widget.tourId}');
                    if (savedRoute['id'] != null) {
                      await PersonalizedTourApi.unhideSavedId('curated_id:${savedRoute['id']}');
                    }
                  }
                } catch (e) {
          debugPrint('Auto saveRoute failed: $e');
        }
                final newVisit = await VisitorExperienceApi.startVisit(
                  museumId,
                  tourId: widget.tourId,
                );
                if (!mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => VisitProgressScreen(visitId: newVisit['id'] as int),
                  ),
                );
              } catch (err) {
                if (mounted) {
                  setState(() => _error = BackendApi.formatErrorMessage(err));
                }
              } finally {
                if (mounted) setState(() => _busy = false);
              }
            }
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BackendPanel(
      resourceKey: 'tour:${l10n.locale.languageCode}:${widget.tourId}:${widget.savedRoute?['tourVersionId'] ?? 'latest'}:$_liveRefreshKey',
      load: () async {
        dynamic res;
        try {
          res = await BackendApi.request('tours/${widget.tourId}');
        } catch (e) {
          if (widget.savedRoute == null) rethrow;
          res = <String, dynamic>{
            'id': widget.tourId,
            'museumId': widget.savedRoute!['museumId'],
            'title': widget.savedRoute!['title'] ?? '',
            'description': widget.savedRoute!['description'] ?? '',
            'estimatedMinutes': widget.savedRoute!['estimatedMinutes'] ??
                widget.savedRoute!['availableMinutes'] ??
                60,
            'operationalStatus': widget.savedRoute!['tourOperationalStatus'] ?? 'active',
            'items': const <dynamic>[],
            '_tourUnavailable': true,
          };
        }
        final rawItems = (res is Map ? res['items'] as List? : null) ?? const [];
        await AppServices.ensureArtifactsLoaded([
          for (final it in rawItems)
            if (it is Map) it['artifactId'],
          ...?widget.savedRoute?['artifactIds'] as List?,
        ]);
        return res;
      },
      builder: (data, reload) {
        final rawTour = Map<String, dynamic>.from(data as Map);
        final saved = widget.savedRoute;
        final rawItemsList = ((rawTour['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        final rawItemByArtId = <String, Map<String, dynamic>>{
          for (final it in rawItemsList)
            if (it['artifactId'] != null) it['artifactId'].toString(): it,
        };
        final Map<String, dynamic> tour;
        final List<Map<String, dynamic>> items;
        if (saved != null) {
          final savedArtIds = (saved['artifactIds'] as List?) ?? const [];
          items = [
            for (var i = 0; i < savedArtIds.length; i++)
              () {
                final aid = savedArtIds[i];
                final aidStr = aid?.toString() ?? '';
                final rawMatch = rawItemByArtId[aidStr];
                final inPublicCatalog = AppServices.catalog.artifacts
                    .any((a) => a.id == aidStr);
                final isAvailable = rawMatch != null
                    ? (rawMatch['isAvailable'] != false && inPublicCatalog)
                    : inPublicCatalog;
                final reason = rawMatch?['unavailableReason']?.toString() ??
                    (!isAvailable
                        ? (l10n.isEn
                            ? 'Temporarily under maintenance'
                            : 'Tạm bảo trì / ngừng trưng bày')
                        : '');
                return <String, dynamic>{
                  'artifactId': aid,
                  'orderNo': i + 1,
                  if (rawMatch?['artifactName'] != null)
                    'artifactName': rawMatch!['artifactName'],
                  'isAvailable': isAvailable,
                  if (reason.isNotEmpty) 'unavailableReason': reason,
                };
              }(),
          ];
          tour = {
            ...rawTour,
            if (saved['title'] != null) 'title': saved['title'],
            if (saved['description'] != null) 'description': saved['description'],
            if (saved['estimatedMinutes'] != null) 'estimatedMinutes': saved['estimatedMinutes'],
            'items': items,
          };
        } else {
          tour = rawTour;
          items = rawItemsList.map((it) {
            final aidStr = it['artifactId']?.toString() ?? '';
            final inPublicCatalog = AppServices.catalog.artifacts
                .any((a) => a.id == aidStr);
            final isAvailable = it['isAvailable'] != false && inPublicCatalog;
            return <String, dynamic>{
              ...it,
              'isAvailable': isAvailable,
              if (!isAvailable && (it['unavailableReason']?.toString().isEmpty ?? true))
                'unavailableReason': l10n.isEn
                    ? 'Temporarily under maintenance'
                    : 'Tạm bảo trì / ngừng trưng bày',
            };
          }).toList()
            ..sort(
              (a, b) => (a['orderNo'] as int).compareTo(b['orderNo'] as int),
            );
        }
        final museumName =
            AppServices.catalog.museumName(tour['museumId'].toString());
        final operationalStatus = (rawTour['operationalStatus'] ?? saved?['tourOperationalStatus'] ?? 'active').toString().toLowerCase();
        final savedVersionStatus = (saved?['versionStatus'] ?? '').toString().toLowerCase();
        final isSavedWithdrawnOrUnavailable = saved != null &&
            (savedVersionStatus == 'withdrawn' || rawTour['_tourUnavailable'] == true);
        final rawUnavailableCount = (rawTour['unavailableStopCount'] as num?)?.toInt() ?? 0;
        final itemUnavailableCount = items.where((it) => it['isAvailable'] == false).length;
        final effectiveUnavailableCount = saved != null
            ? itemUnavailableCount
            : (rawUnavailableCount > 0 ? rawUnavailableCount : itemUnavailableCount);
        final isPaused = operationalStatus == 'paused';
        final isArchived = operationalStatus == 'archived';
        final hasMaintenanceBlock = effectiveUnavailableCount > 0;
        final isBlockedForNewStart = _matchingActiveVisitId == null &&
            (isPaused || isArchived || hasMaintenanceBlock || isSavedWithdrawnOrUnavailable);
        String heroCoverUrl = '';
        for (final it in items) {
          final idStr = it['artifactId']?.toString() ?? '';
          final art = AppServices.catalog.artifacts
              .where((a) => a.id == idStr)
              .firstOrNull;
          if (art != null && art.imageUrl.trim().isNotEmpty) {
            heroCoverUrl = art.imageUrl.trim();
            break;
          }
        }
        if (heroCoverUrl.isEmpty) {
          heroCoverUrl = AppServices.catalog.museums
                  .where((m) => m.id == tour['museumId'].toString())
                  .firstOrNull
                  ?.imageUrl
                  .trim() ??
              '';
        }

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            foregroundColor: AppColors.darkBrown,
            elevation: 0,
            title: Text(
              l10n.isEn ? 'Tour Details' : 'Tuyến tham quan',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
          body: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TourPassStatusBanner(
                    museumId: tour['museumId'] as int,
                    museumName: museumName,
                    refreshToken: _passRefreshToken,
                    onPassChanged: () {
                      if (mounted) setState(() => _passRefreshToken++);
                    },
                  ),
                  if (_error != null) ...[
                    if (_savedVersionConflict && saved != null)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(VisitorRadius.xl),
                          border: Border.all(
                            color: const Color(0xFFF59E0B).withValues(alpha: 0.55),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFB45309).withValues(alpha: 0.06),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(VisitorRadius.md),
                                    border: Border.all(
                                      color: const Color(0xFFFCD34D),
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.history_toggle_off_rounded,
                                    color: Color(0xFFB45309),
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        l10n.isEn
                                            ? 'Saved version is no longer available'
                                            : 'Phiên bản đã lưu không còn khả dụng',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                          color: Color(0xFF92400E),
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _error!,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          height: 1.45,
                                          color: Color(0xFF78350F),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.deepBurgundy,
                                foregroundColor: AppColors.antiqueIvory,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(VisitorRadius.lg),
                                ),
                              ),
                              onPressed: () {
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PublishedTourDetailScreen(
                                      tourId: widget.tourId,
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.update_rounded, size: 18),
                              label: Text(
                                l10n.isEn
                                    ? 'Switch to latest tour version'
                                    : 'Chuyển sang phiên bản mới nhất',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Notice(_error!),
                    const SizedBox(height: 12),
                  ],
                  if (isPaused || isArchived || hasMaintenanceBlock || isSavedWithdrawnOrUnavailable) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(VisitorRadius.lg),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            isSavedWithdrawnOrUnavailable
                                ? Icons.history_toggle_off_rounded
                                : Icons.build_circle_outlined,
                            color: const Color(0xFFB45309),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isSavedWithdrawnOrUnavailable
                                      ? (l10n.isEn ? 'Saved Version Withdrawn' : 'Phiên bản đã lưu đã bị thu hồi')
                                      : isArchived
                                          ? (l10n.isEn ? 'Tour Archived' : 'Tuyến tham quan đã lưu trữ')
                                          : isPaused
                                              ? (l10n.isEn ? 'Tour Temporarily Paused' : 'Tuyến đang tạm ngưng nhận khách')
                                              : (l10n.isEn
                                                  ? 'Maintenance Notice ($effectiveUnavailableCount stop(s))'
                                                  : 'Tạm ngưng — Có $effectiveUnavailableCount hiện vật bảo trì'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isSavedWithdrawnOrUnavailable
                                      ? (l10n.isEn
                                          ? 'This saved version was withdrawn by the museum and is no longer available for new visits.'
                                          : 'Phiên bản hành trình bạn đã lưu đã được bảo tàng thu hồi và không còn khả dụng để bắt đầu lượt mới.')
                                      : isArchived
                                          ? (l10n.isEn
                                              ? 'This curated tour has been archived by the museum and no longer accepts new visits.'
                                              : 'Tuyến tham quan này đã được bảo tàng lưu trữ và không còn mở cho lượt tham quan mới.')
                                          : isPaused
                                              ? (l10n.isEn
                                                  ? 'This tour is temporarily paused for new visitors. Please choose another tour or check back later.'
                                                  : 'Tuyến này hiện đang tạm ngưng nhận khách mới theo thông báo của bảo tàng. Bạn vui lòng chọn tuyến khác hoặc quay lại sau.')
                                              : (l10n.isEn
                                                  ? '$effectiveUnavailableCount artifact(s) on this route are currently under maintenance. New visits are paused until restoration is complete.'
                                                  : 'Hiện có $effectiveUnavailableCount hiện vật trong lộ trình đang tạm bảo trì. Tuyến tạm ngưng nhận khách mới cho đến khi hiện vật mở lại.'),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.4,
                                    color: Color(0xFF78350F),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
              // Hero Itinerary Header Card with Artifact Cover Photo
              Container(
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
                      height: 152,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          heroCoverUrl.isNotEmpty
                              ? Image.network(
                                  heroCoverUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const HeritageArt(
                                    kind: 'artifact_1',
                                    height: 152,
                                  ),
                                )
                              : const HeritageArt(
                                  kind: 'artifact_1',
                                  height: 152,
                                ),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.15),
                                  AppColors.deepBurgundy.withValues(alpha: 0.92),
                                ],
                              ),
                            ),
                          ),
                          Positioned(
                            top: 12,
                            left: 14,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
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
                                    Icons.stars_rounded,
                                    size: 13,
                                    color: AppColors.mutedGold,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    saved != null
                                        ? (l10n.isEn ? 'SAVED ROUTE' : 'HÀNH TRÌNH ĐÃ LƯU')
                                        : (l10n.isEn ? 'FEATURED TOUR' : 'TUYẾN TIÊU BIỂU'),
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
                            tour['title'] ?? '',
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
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.antiqueIvory.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                          if (tour['description'] != null &&
                              (tour['description'] as String).isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tour['description'],
                                  maxLines: _isDescriptionExpanded ? null : 3,
                                  overflow: _isDescriptionExpanded
                                      ? TextOverflow.visible
                                      : TextOverflow.ellipsis,
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    color: AppColors.antiqueIvory.withValues(alpha: 0.9),
                                    height: 1.4,
                                  ),
                                ),
                                if ((tour['description'] as String).length > 90) ...[
                                  const SizedBox(height: 4),
                                  GestureDetector(
                                    onTap: () => setState(() {
                                      _isDescriptionExpanded = !_isDescriptionExpanded;
                                    }),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 2),
                                      child: Text(
                                        _isDescriptionExpanded
                                            ? (l10n.isEn ? 'Collapse' : 'Thu gọn')
                                            : (l10n.isEn ? '...Read more' : '...Xem thêm'),
                                        style: const TextStyle(
                                          color: AppColors.mutedGold,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                          const SizedBox(height: 14),
                          const Divider(color: Colors.white24, height: 1),
                          const SizedBox(height: 12),

                          // Metrics row
                          Wrap(
                            spacing: 20,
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
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.isEn ? '${tour['estimatedMinutes']} mins' : '${tour['estimatedMinutes']} phút',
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
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.isEn ? '${items.length} stops' : '${items.length} điểm dừng',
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
              ),

                  // Indoor Map Banner / Floor Plan Callout (Clickable whole card + button)
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 8),
                    child: InkWell(
                      onTap: () {
                        final firstArtifactId = items.isNotEmpty
                            ? (items.first['artifactId'] as num?)?.toInt()
                            : null;
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => VisitorDirectoryScreen(
                              museumId: (tour['museumId'] as num).toInt(),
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
                                        ? 'Check floors and galleries on the certified indoor map.'
                                        : 'Xem các tầng và phòng trưng bày trên sơ đồ mặt bằng chuẩn.',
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
                            const SizedBox(width: 6),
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

                  const SizedBox(height: 16),
                  SectionHeading(l10n.isEn ? 'Tour Stops Route' : 'Lộ trình các điểm dừng'),
                  const SizedBox(height: 12),

                  // Connected Timeline stops with click-to-preview
                  for (var i = 0; i < items.length; i++) ...[
                    () {
                      final item = items[i];
                      final isStopAvailable = item['isAvailable'] != false;
                      final stopUnavailableReason = item['unavailableReason']?.toString() ?? '';
                      final artifact = AppServices.catalog.artifacts
                          .where((a) => a.id == item['artifactId'].toString())
                          .firstOrNull;
                      final itemName = item['artifactName']?.toString().trim() ?? '';
                      final artifactName = artifact?.name ??
                          (itemName.isNotEmpty
                              ? itemName
                              : (l10n.isEn ? 'Artifact #${item['artifactId']}' : 'Hiện vật #${item['artifactId']}'));
                      final location = artifact?.location ?? '';
                      final isLast = i == items.length - 1;

                      return Column(
                        children: [
                          InkWell(
                            onTap: (artifact != null && isStopAvailable)
                                ? () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => ArtifactDetailScreen(
                                          artifact: artifact,
                                          museumName: museumName,
                                          requireScanToUnlock: true,
                                        ),
                                      ),
                                    )
                                : null,
                            borderRadius: BorderRadius.circular(VisitorRadius.xl),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: !isStopAvailable
                                    ? const Color(0xFFFFFBEB)
                                    : VisitorColors.surface1,
                                borderRadius: BorderRadius.circular(VisitorRadius.xl),
                                border: Border.all(
                                  color: !isStopAvailable
                                      ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
                                      : AppColors.mutedGold.withValues(alpha: 0.3),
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
                                      color: !isStopAvailable
                                          ? const Color(0xFFD97706)
                                          : AppColors.deepBurgundy,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: !isStopAvailable
                                            ? const Color(0xFFFDE68A)
                                            : AppColors.mutedGold,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Center(
                                      child: !isStopAvailable
                                          ? const Icon(
                                              Icons.build_rounded,
                                              size: 16,
                                              color: Colors.white,
                                            )
                                          : Text(
                                              '${item['orderNo'] ?? (i + 1)}',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: AppColors.antiqueIvory,
                                              ),
                                            ),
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
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                        const SizedBox(height: 4),
                                        if (!isStopAvailable)
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.build_circle_outlined,
                                                size: 12.5,
                                                color: Color(0xFFB45309),
                                              ),
                                              const SizedBox(width: 4),
                                              Expanded(
                                                child: Text(
                                                  stopUnavailableReason.isNotEmpty
                                                      ? (l10n.isEn
                                                          ? 'Under maintenance: $stopUnavailableReason'
                                                          : 'Tạm bảo trì: $stopUnavailableReason')
                                                      : (l10n.isEn
                                                          ? 'Temporarily under maintenance'
                                                          : 'Tạm bảo trì / ngừng trưng bày'),
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: Color(0xFF92400E),
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          )
                                        else
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.lock_outline_rounded,
                                                size: 11.5,
                                                color: AppColors.deepBurgundy,
                                              ),
                                              const SizedBox(width: 4),
                                              Flexible(
                                                child: Text(
                                                  l10n.isEn ? 'Preview stop (Scan QR on-site)' : 'Xem trước vị trí (Quét QR tại trạm)',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: AppColors.deepBurgundy,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 2),
                                              const Icon(
                                                Icons.chevron_right_rounded,
                                                size: 13,
                                                color: AppColors.deepBurgundy,
                                              ),
                                            ],
                                          ),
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

                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
          bottomNavigationBar: Container(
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
                if (saved == null && !isBlockedForNewStart) ...[
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.deepBurgundy,
                        backgroundColor: _routeSaved
                            ? AppColors.deepBurgundy.withValues(alpha: 0.08)
                            : Colors.white,
                        side: BorderSide(
                          color: AppColors.deepBurgundy.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(VisitorRadius.lg),
                        ),
                      ),
                      onPressed: (_busy || _savingRoute)
                          ? null
                          : () => _saveRouteOnly(tour),
                      icon: Icon(
                        _savingRoute
                            ? Icons.hourglass_empty
                            : (_routeSaved
                                ? Icons.bookmark_added_rounded
                                : Icons.bookmark_add_outlined),
                        size: 19,
                      ),
                      label: Text(
                        _routeSaved
                            ? (l10n.isEn ? 'Saved' : 'Đã lưu')
                            : (l10n.isEn ? 'Save' : 'Lưu'),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _matchingActiveVisitId != null
                            ? const Color(0xFF2E7D32)
                            : (isBlockedForNewStart
                                ? const Color(0xFFD97706).withValues(alpha: 0.22)
                                : AppColors.deepBurgundy),
                        foregroundColor: isBlockedForNewStart
                            ? const Color(0xFF92400E)
                            : AppColors.antiqueIvory,
                        disabledBackgroundColor: const Color(0xFFFEF3C7),
                        disabledForegroundColor: const Color(0xFF92400E),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(VisitorRadius.lg),
                        ),
                      ),
                      onPressed: (_busy || isBlockedForNewStart)
                          ? null
                          : () {
                              if (_savedVersionConflict && saved != null) {
                                Navigator.of(context).pushReplacement(
                                  MaterialPageRoute<void>(
                                    builder: (_) => PublishedTourDetailScreen(
                                      tourId: widget.tourId,
                                    ),
                                  ),
                                );
                                return;
                              }
                              _autoSaveAndStartTour(tour);
                            },
                      icon: Icon(
                        _busy
                            ? Icons.hourglass_empty
                            : (_matchingActiveVisitId != null
                                ? Icons.navigation_rounded
                                : (_savedVersionConflict && saved != null
                                    ? Icons.update_rounded
                                    : (isBlockedForNewStart
                                        ? Icons.pause_circle_outline_rounded
                                        : Icons.play_arrow_rounded))),
                        size: 20,
                      ),
                      label: Text(
                        _busy
                            ? (l10n.isEn ? 'Starting…' : 'Đang bắt đầu…')
                            : (_matchingActiveVisitId != null
                                ? (l10n.isEn ? 'Continue Curated Tour' : 'Tiếp tục hành trình đang đi')
                                : (_savedVersionConflict && saved != null
                                    ? (l10n.isEn ? 'Open Latest Version' : 'Mở phiên bản mới nhất')
                                    : (isArchived
                                        ? (l10n.isEn ? 'Tour Archived' : 'Tuyến đã lưu trữ')
                                        : (isPaused
                                            ? (l10n.isEn ? 'Tour Temporarily Paused' : 'Tuyến đang tạm ngưng')
                                            : (hasMaintenanceBlock
                                                ? (l10n.isEn
                                                    ? 'Paused — Artifact Maintenance'
                                                    : 'Tạm ngưng — Có hiện vật bảo trì')
                                                : (l10n.isEn ? 'Start Curated Tour' : 'Bắt đầu chuyến tham quan')))))),
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
