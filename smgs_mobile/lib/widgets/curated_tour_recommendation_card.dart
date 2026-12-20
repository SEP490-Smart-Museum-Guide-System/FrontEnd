import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/localization/app_localizations.dart';
import '../core/network/api_config.dart';
import 'heritage_wave.dart';
import 'museum_ui.dart';

/// Editorial museum card presenting curated tour recommendations (and fallback
/// suggestions) in a clean, calm, non-repetitive visual hierarchy.
class CuratedTourRecommendationCard extends StatelessWidget {
  const CuratedTourRecommendationCard({
    super.key,
    required this.recommendationResult,
    required this.availableMinutes,
    required this.selectedTopicIds,
    this.selectedTopicLabels = const <String>{},
    required this.topicsCatalog,
    required this.resolveCoverUrl,
    required this.onStartRoute,
    required this.onOpenDetails,
    this.onSaveRoute,
    this.isSaved,
    this.isBusy = false,
    this.isSaving = false,
    this.isSelectionDirty = false,
    this.onRefresh,
    this.onReset,
    this.onGenerateAi,
    this.canStart = true,
  });

  final Map<String, dynamic> recommendationResult;
  final int availableMinutes;
  final Set<int> selectedTopicIds;
  final Set<String> selectedTopicLabels;
  final List<Map<String, dynamic>> topicsCatalog;
  final String Function(List<dynamic>? artifactIds) resolveCoverUrl;
  final Future<void> Function(int tourId, int? tourVersionId) onStartRoute;
  final Future<void> Function(int tourId) onOpenDetails;
  final Future<void> Function(int tourId, int tourVersionId)? onSaveRoute;
  final bool Function(int tourVersionId)? isSaved;
  final bool isBusy;
  final bool isSaving;
  final bool isSelectionDirty;
  final VoidCallback? onRefresh;
  final VoidCallback? onReset;
  final VoidCallback? onGenerateAi;
  final bool canStart;

  List<String> _resolveMatchedTopicNames(Map<String, dynamic> rec) {
    final matchedIds = (rec['matchedTopicIds'] as List?)
            ?.map((e) => e is int ? e : int.tryParse('$e'))
            .whereType<int>()
            .toList() ??
        const <int>[];
    final names = <String>[];
    for (final id in matchedIds) {
      final entry = topicsCatalog.firstWhere(
        (m) => m['id'] == id,
        orElse: () => const <String, dynamic>{},
      );
      final name = (entry['name'] ?? entry['nameEn'] ?? '').toString().trim();
      if (name.isNotEmpty && !names.contains(name)) {
        names.add(name);
      }
    }
    return names;
  }

  String _buildInsightHeadline(
    Map<String, dynamic> rec,
    List<String> matchedTopicNames,
    AppLocalizations l10n,
  ) {
    final matchedIds = (rec['matchedTopicIds'] as List?)
            ?.map((e) => e is int ? e : int.tryParse('$e'))
            .whereType<int>()
            .toList() ??
        const <int>[];
    final requestedCount = selectedTopicIds.length;

    if (requestedCount > 0 && matchedIds.isNotEmpty) {
      if (matchedIds.length >= requestedCount) {
        return l10n.isEn
            ? 'Matches all selected themes · fits $availableMinutes min'
            : 'Khớp trọn vẹn chủ đề bạn chọn · Vừa quỹ $availableMinutes phút';
      }
      return l10n.isEn
          ? 'Matches ${matchedIds.length}/$requestedCount selected themes · fits $availableMinutes min'
          : 'Khớp ${matchedIds.length}/$requestedCount chủ đề bạn chọn · Vừa quỹ $availableMinutes phút';
    }

    if (selectedTopicLabels.isNotEmpty && selectedTopicIds.isEmpty) {
      return l10n.isEn
          ? 'Signature museum route · fits your $availableMinutes-min visit'
          : 'Tuyến tiêu biểu của bảo tàng · Gọn trong quỹ $availableMinutes phút';
    }

    return l10n.isEn
        ? 'Popular highlight route · fits your $availableMinutes-min visit'
        : 'Tuyến nổi bật được yêu thích · Gọn trong quỹ $availableMinutes phút';
  }

  String _localizedFallbackExplanation(
    Map<String, dynamic>? suggestion,
    AppLocalizations l10n,
  ) {
    final raw = (recommendationResult['fallbackExplanation'] ?? '').toString().trim();
    if (!l10n.isEn) {
      if (raw.isNotEmpty) return raw;
      return 'Chưa có tuyến chính thức khớp hoàn toàn với lựa chọn hiện tại.';
    }
    final code = recommendationResult['fallbackCode'] as String?;
    final sugTitle = (suggestion?['title'] ?? 'Suggested Route').toString();
    final sugMins = suggestion?['estimatedMinutes'] is num
        ? (suggestion!['estimatedMinutes'] as num).round()
        : 0;
    if (code == 'NO_PUBLIC_TOUR') {
      return 'This museum does not have a published curated route yet.';
    }
    if (code == 'TIME_TOO_SHORT' && suggestion != null) {
      final extra = (sugMins - availableMinutes).clamp(1, 1440);
      return 'No official route fits within $availableMinutes min. The shortest route is "$sugTitle" ($sugMins min, needs $extra more min).';
    }
    if (code == 'NO_INTEREST_MATCH' && suggestion != null) {
      return 'No official route within $availableMinutes min matches those exact themes. Here is a popular highlight route instead.';
    }
    return raw.isNotEmpty ? raw : 'No official route matches your current filters.';
  }

  String _resolvedImage(List<dynamic>? artifactIds) {
    final raw = resolveCoverUrl(artifactIds).trim();
    if (raw.isEmpty) return '';
    return ApiConfig.mediaUrl(raw);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final recs = (recommendationResult['recommendations'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const <Map<String, dynamic>>[];

    return SoftEntrance(
      offset: 10,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionEyebrow(l10n, hasMatch: recs.isNotEmpty),
          if (isSelectionDirty && onRefresh != null) ...[
            const SizedBox(height: 8),
            _buildDirtySelectionBanner(l10n),
          ],
          const SizedBox(height: 8),
          if (recs.isEmpty)
            _buildFallbackCard(context, l10n)
          else ...[
            _buildPrimaryRecommendationCard(context, l10n, recs.first),
            if (recs.length > 1) ...[
              const SizedBox(height: 18),
              _buildAlternativeRoutesList(context, l10n, recs.skip(1).toList()),
            ],
          ],
          if (onGenerateAi != null) ...[
            const SizedBox(height: 10),
            _buildAiCompanionFooter(l10n),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionEyebrow(AppLocalizations l10n, {required bool hasMatch}) {
    return Row(
      children: [
        Container(
          width: 18,
          height: 1.8,
          decoration: BoxDecoration(
            color: AppColors.mutedGold,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            hasMatch
                ? (l10n.isEn ? 'Recommended for you' : 'Gợi ý dành cho bạn')
                : (l10n.isEn ? 'Route suggestion' : 'Kết quả gợi ý'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodyMedium.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppColors.darkBrown,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDirtySelectionBanner(AppLocalizations l10n) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBF2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE7D6B8)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.tune_rounded,
            size: 16,
            color: AppColors.mutedGold,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.isEn
                  ? 'Filters changed — refresh your match'
                  : 'Lựa chọn đã thay đổi',
              style: AppTextStyles.caption.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.darkBrown,
              ),
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: isBusy
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    onRefresh!();
                  },
            style: TextButton.styleFrom(
              backgroundColor: AppColors.deepBurgundy,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: isBusy
                ? const SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh_rounded, size: 15),
            label: Text(
              isBusy
                  ? (l10n.isEn ? 'Updating…' : 'Đang tìm…')
                  : (l10n.isEn ? 'Update' : 'Cập nhật'),
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrimaryRecommendationCard(
    BuildContext context,
    AppLocalizations l10n,
    Map<String, dynamic> rec,
  ) {
    final tourId = rec['tourId'] as int;
    final tourVersionId = rec['tourVersionId'] as int?;
    final totalScore =
        rec['totalScore'] is num ? (rec['totalScore'] as num).toDouble() : 1.0;
    final matchPercent = (totalScore * 100).round().clamp(0, 100);
    final estMinutes = rec['estimatedMinutes'] is num
        ? (rec['estimatedMinutes'] as num).round()
        : availableMinutes;
    final recArtifactIds = (rec['artifactIds'] as List?) ?? const [];
    final stopCount = recArtifactIds.length;
    final coverUrl = _resolvedImage(recArtifactIds);
    final title = (rec['title'] ?? '').toString().trim();
    final description = (rec['description'] ?? '').toString().trim();
    final matchedTopicNames = _resolveMatchedTopicNames(rec);
    final insightText = _buildInsightHeadline(rec, matchedTopicNames, l10n);
    final saved =
        tourVersionId != null && (isSaved?.call(tourVersionId) ?? false);
    final fitsBudget = estMinutes <= availableMinutes;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.mutedGold.withValues(alpha: 0.85),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepBurgundy.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Compact Editorial Cover Header with Subtle Wave Cutout
          SizedBox(
            height: 124,
            child: Stack(
              fit: StackFit.expand,
              children: [
                coverUrl.isNotEmpty
                    ? Image.network(
                        coverUrl,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const HeritageArt(
                          kind: 'artifact_1',
                          height: 124,
                        ),
                      )
                    : const HeritageArt(
                        kind: 'artifact_1',
                        height: 124,
                      ),
                // Soft museum scrim so overlaid badges stay crisp on any photo
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        const Color(0xFF170F0D).withValues(alpha: 0.44),
                        Colors.transparent,
                        const Color(0xFF170F0D).withValues(alpha: 0.22),
                      ],
                      stops: const [0.0, 0.5, 1.0],
                    ),
                  ),
                ),
                Positioned(
                  top: 10,
                  left: 10,
                  right: 10,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: _EditorialFrostedBadge(
                          backgroundColor:
                              const Color(0xFF1A110E).withValues(alpha: 0.54),
                          borderColor: Colors.white.withValues(alpha: 0.22),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                size: 13.5,
                                color: Color(0xFFF3D69D),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  l10n.isEn ? 'Top Pick' : 'Đề xuất hàng đầu',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _EditorialFrostedBadge(
                        backgroundColor:
                            AppColors.deepBurgundy.withValues(alpha: 0.88),
                        borderColor:
                            const Color(0xFFE8CA93).withValues(alpha: 0.4),
                        child: Text(
                          l10n.isEn
                              ? '$matchPercent% match'
                              : 'Khớp $matchPercent%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: -1,
                  child: IgnorePointer(
                    child: HeritageWaveDivider(
                      topColor: Colors.transparent,
                      bottomColor: Colors.white,
                      height: 16,
                      showSecondaryRipple: false,
                      showGoldHairline: true,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Compact Refined Body
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 8, 15, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.cardTitle.copyWith(
                    fontSize: 17.5,
                    fontWeight: FontWeight.w600,
                    height: 1.24,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 8),

                // Single-line Compact Metrics Row
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _MetricChip(
                      icon: Icons.schedule_rounded,
                      label: l10n.isEn ? '$estMinutes min' : '$estMinutes phút',
                    ),
                    _MetricChip(
                      icon: Icons.flag_outlined,
                      label: l10n.isEn
                          ? '$stopCount stops'
                          : '$stopCount điểm dừng',
                    ),
                    if (fitsBudget)
                      _MetricChip(
                        icon: Icons.check_circle_outline_rounded,
                        label: l10n.isEn
                            ? 'Fits ${availableMinutes}m'
                            : 'Vừa quỹ ${availableMinutes}p',
                        backgroundColor: const Color(0xFFEDF6F0),
                        foregroundColor: const Color(0xFF215B3C),
                      ),
                  ],
                ),

                if (description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 13,
                      height: 1.42,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ],

                // Compact Curated Insight Strip
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: VisitorColors.surface1,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFEBE2D5)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 3,
                          color: AppColors.mutedGold,
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.only(top: 1.5),
                                      child: Icon(
                                        Icons.verified_outlined,
                                        size: 14,
                                        color: AppColors.deepBurgundy,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        insightText,
                                        style: AppTextStyles.caption.copyWith(
                                          fontSize: 12.2,
                                          height: 1.38,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.darkBrown,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (matchedTopicNames.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 5,
                                    children: matchedTopicNames
                                        .map((name) => _MatchedTopicTag(label: name))
                                        .toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Primary CTA
                const SizedBox(height: 12),
                _PrimaryRouteCta(
                  label: l10n.isEn ? 'Start This Journey' : 'Bắt đầu hành trình',
                  height: 46,
                  enabled: canStart && !isBusy,
                  onPressed: () {
                    HapticFeedback.mediumImpact();
                    onStartRoute(tourId, tourVersionId);
                  },
                ),

                // Secondary Actions Row
                const SizedBox(height: 8),
                if (onSaveRoute != null && tourVersionId != null)
                  Row(
                    children: [
                      Expanded(
                        child: _SecondaryRouteAction(
                          icon: Icons.visibility_outlined,
                          label: l10n.isEn ? 'Details' : 'Xem chi tiết',
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            onOpenDetails(tourId);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _SecondaryRouteAction(
                          icon: saved
                              ? Icons.bookmark_added_rounded
                              : Icons.bookmark_add_outlined,
                          label: isSaving
                              ? (l10n.isEn ? 'Saving…' : 'Đang lưu…')
                              : saved
                                  ? (l10n.isEn ? 'Saved' : 'Đã lưu')
                                  : (l10n.isEn ? 'Save route' : 'Lưu lộ trình'),
                          highlighted: saved,
                          loading: isSaving,
                          enabled: !isSaving,
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            onSaveRoute!(tourId, tourVersionId);
                          },
                        ),
                      ),
                    ],
                  )
                else
                  _SecondaryRouteAction(
                    icon: Icons.visibility_outlined,
                    label: l10n.isEn ? 'View tour details' : 'Xem chi tiết lộ trình',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onOpenDetails(tourId);
                    },
                  ),

                // Back / Choose Different Topics Button
                if (onReset != null) ...[
                  const SizedBox(height: 8),
                  _BackSelectionButton(
                    label: l10n.isEn
                        ? 'Choose Different Topics'
                        : 'Quay lại chọn chủ đề khác',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onReset!();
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

  Widget _buildAlternativeRoutesList(
    BuildContext context,
    AppLocalizations l10n,
    List<Map<String, dynamic>> alternatives,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.isEn
              ? 'Other matching routes (${alternatives.length})'
              : 'Lựa chọn phù hợp khác (${alternatives.length})',
          style: AppTextStyles.bodySmall.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.darkBrown,
          ),
        ),
        const SizedBox(height: 10),
        ...alternatives.asMap().entries.map((entry) {
          final index = entry.key;
          final alt = entry.value;
          final altTourId = alt['tourId'] as int;
          final altScore = alt['totalScore'] is num
              ? (alt['totalScore'] as num).toDouble()
              : 0.8;
          final altPercent = (altScore * 100).round().clamp(0, 100);
          final altArtifactIds = (alt['artifactIds'] as List?) ?? const [];
          final altStops = altArtifactIds.length;
          final altMinutes = alt['estimatedMinutes'] is num
              ? (alt['estimatedMinutes'] as num).round()
              : availableMinutes;
          final altCover = _resolvedImage(altArtifactIds);
          final fallbackArt = index.isEven ? 'artifact_2' : 'artifact_3';

          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  onOpenDetails(altTourId);
                },
                child: Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFEAE1D4)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: Container(
                          width: 52,
                          height: 52,
                          color: const Color(0xFFE6D8C1),
                          child: altCover.isNotEmpty
                              ? Image.network(
                                  altCover,
                                  width: 52,
                                  height: 52,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => HeritageArt(
                                    kind: fallbackArt,
                                    height: 52,
                                  ),
                                )
                              : HeritageArt(
                                  kind: fallbackArt,
                                  height: 52,
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (alt['title'] ?? '').toString().trim(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.darkBrown,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              l10n.isEn
                                  ? '$altMinutes min · $altStops stops'
                                  : '$altMinutes phút · $altStops điểm dừng',
                              style: AppTextStyles.caption.copyWith(
                                fontSize: 12,
                                color: AppColors.secondaryText,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: VisitorColors.surfaceBrand,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$altPercent%',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBurgundy,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppColors.darkBrown.withValues(alpha: 0.45),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildFallbackCard(BuildContext context, AppLocalizations l10n) {
    final fallbackSuggestion =
        recommendationResult['fallbackSuggestion'] is Map
            ? Map<String, dynamic>.from(
                recommendationResult['fallbackSuggestion'] as Map,
              )
            : null;
    final fallbackCode = recommendationResult['fallbackCode'] as String?;
    final explanation = _localizedFallbackExplanation(fallbackSuggestion, l10n);
    final fbTourId = fallbackSuggestion?['tourId'] as int?;
    final fbVersionId = fallbackSuggestion?['tourVersionId'] as int?;
    final fbArtifactIds = (fallbackSuggestion?['artifactIds'] as List?) ?? const [];
    final fbStopCount = fbArtifactIds.length;
    final fbMinutes = fallbackSuggestion?['estimatedMinutes'] is num
        ? (fallbackSuggestion!['estimatedMinutes'] as num).round()
        : 0;
    final fbCover = _resolvedImage(fbArtifactIds);

    final isTimeTooShort = fallbackCode == 'TIME_TOO_SHORT';
    final headline = isTimeTooShort
        ? (l10n.isEn ? 'Time budget is quite tight' : 'Quỹ thời gian hiện hơi ngắn')
        : fallbackCode == 'NO_PUBLIC_TOUR'
            ? (l10n.isEn ? 'No published routes yet' : 'Chưa có tuyến chính thức')
            : (l10n.isEn ? 'No exact topic match' : 'Chưa có tuyến khớp chính xác');

    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.mutedGold.withValues(alpha: 0.85),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.deepBurgundy.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 5),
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
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: VisitorColors.surfaceBrand,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  isTimeTooShort
                      ? Icons.schedule_rounded
                      : Icons.explore_outlined,
                  size: 20,
                  color: AppColors.deepBurgundy,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      headline,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.darkBrown,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      explanation,
                      style: AppTextStyles.bodySmall.copyWith(
                        fontSize: 13,
                        height: 1.45,
                        color: AppColors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (fallbackSuggestion != null && fbTourId != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: VisitorColors.surface1,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFEBE2D5)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.isEn
                        ? 'Closest alternative route'
                        : 'Lộ trình thay thế phù hợp nhất',
                    style: AppTextStyles.caption.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.deepBurgundy,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 60,
                          height: 60,
                          color: const Color(0xFFE6D8C1),
                          child: fbCover.isNotEmpty
                              ? Image.network(
                                  fbCover,
                                  width: 60,
                                  height: 60,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => const HeritageArt(
                                    kind: 'artifact_1',
                                    height: 60,
                                  ),
                                )
                              : const HeritageArt(
                                  kind: 'artifact_1',
                                  height: 60,
                                ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (fallbackSuggestion['title'] ?? '').toString().trim(),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.cardTitle.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                height: 1.28,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _MetricChip(
                                  icon: Icons.schedule_rounded,
                                  label: l10n.isEn
                                      ? '$fbMinutes min'
                                      : '$fbMinutes phút',
                                  backgroundColor: Colors.white,
                                ),
                                _MetricChip(
                                  icon: Icons.flag_outlined,
                                  label: l10n.isEn
                                      ? '$fbStopCount stops'
                                      : '$fbStopCount điểm dừng',
                                  backgroundColor: Colors.white,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _PrimaryRouteCta(
                    label: l10n.isEn ? 'Start Route' : 'Bắt đầu hành trình',
                    enabled: canStart && !isBusy,
                    height: 46,
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      onStartRoute(fbTourId, fbVersionId);
                    },
                  ),
                  const SizedBox(height: 8),
                  _SecondaryRouteAction(
                    icon: Icons.visibility_outlined,
                    label: l10n.isEn ? 'View details' : 'Xem chi tiết',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onOpenDetails(fbTourId);
                    },
                  ),
                ],
              ),
            ),
          ],
          if (onReset != null) ...[
            const SizedBox(height: 10),
            _BackSelectionButton(
              label: l10n.isEn ? 'Back to Selection' : 'Quay lại chọn chủ đề khác',
              onPressed: () {
                HapticFeedback.selectionClick();
                onReset!();
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAiCompanionFooter(AppLocalizations l10n) {
    return Material(
      color: Colors.white.withValues(alpha: 0.78),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isBusy
            ? null
            : () {
                HapticFeedback.mediumImpact();
                onGenerateAi!();
              },
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE5DACB)),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: VisitorColors.surfaceBrand,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.auto_awesome_outlined,
                  size: 17,
                  color: AppColors.deepBurgundy,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.isEn
                          ? 'Want a custom itinerary?'
                          : 'Muốn lộ trình riêng theo sở thích?',
                      style: AppTextStyles.caption.copyWith(
                        fontSize: 11.5,
                        color: AppColors.secondaryText,
                      ),
                    ),
                    Text(
                      l10n.isEn ? 'Create AI Route' : 'Tạo lộ trình AI',
                      style: AppTextStyles.bodySmall.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 17,
                color: AppColors.deepBurgundy,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorialFrostedBadge extends StatelessWidget {
  const _EditorialFrostedBadge({
    required this.backgroundColor,
    required this.borderColor,
    required this.child,
  });

  final Color backgroundColor;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({
    required this.icon,
    required this.label,
    this.backgroundColor = const Color(0xFFF5EFE6),
    this.foregroundColor = AppColors.darkBrown,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13,
            color: foregroundColor == AppColors.darkBrown
                ? AppColors.deepBurgundy
                : foregroundColor,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: foregroundColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MatchedTopicTag extends StatelessWidget {
  const _MatchedTopicTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: VisitorColors.surfaceBrand,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: AppColors.deepBurgundy.withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_rounded,
            size: 12,
            color: AppColors.deepBurgundy,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.deepBurgundy,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryRouteCta extends StatelessWidget {
  const _PrimaryRouteCta({
    required this.label,
    required this.onPressed,
    this.enabled = true,
    this.height = 50,
  });

  final String label;
  final VoidCallback onPressed;
  final bool enabled;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minHeight: height),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: enabled
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF7B3333), Color(0xFF5D2323)],
              )
            : null,
        color: enabled ? null : AppColors.deepBurgundy.withValues(alpha: 0.4),
        boxShadow: enabled
            ? [
                BoxShadow(
                  color: AppColors.deepBurgundy.withValues(alpha: 0.24),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          minimumSize: Size(double.infinity, height),
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        onPressed: enabled ? onPressed : null,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.play_arrow_rounded, size: 20),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SecondaryRouteAction extends StatelessWidget {
  const _SecondaryRouteAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.highlighted = false,
    this.loading = false,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool highlighted;
  final bool loading;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 42),
        backgroundColor: highlighted ? VisitorColors.surfaceBrand : Colors.white,
        foregroundColor:
            highlighted ? AppColors.deepBurgundy : AppColors.darkBrown,
        side: BorderSide(
          color: highlighted
              ? AppColors.deepBurgundy.withValues(alpha: 0.28)
              : const Color(0xFFE5DACB),
        ),
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      onPressed: enabled ? onPressed : null,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (loading)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.deepBurgundy,
              ),
            )
          else
            Icon(
              icon,
              size: 16.5,
              color: highlighted
                  ? AppColors.deepBurgundy
                  : AppColors.deepBurgundy.withValues(alpha: 0.85),
            ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: highlighted ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackSelectionButton extends StatelessWidget {
  const _BackSelectionButton({
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 40),
        backgroundColor: VisitorColors.surface1,
        foregroundColor: AppColors.darkBrown,
        side: const BorderSide(color: Color(0xFFE5DACB)),
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(
            Icons.arrow_back_rounded,
            size: 15,
            color: AppColors.secondaryText,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
