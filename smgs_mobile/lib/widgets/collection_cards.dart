import 'artifact_photo.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../models/museum.dart';
import '../models/artifact.dart';
import '../services/app_services.dart';
import '../screens/museum/museum_detail_screen.dart';
import '../screens/artifact/artifact_detail_screen.dart';
import 'museum_ui.dart';

class MuseumCard extends StatelessWidget {
  const MuseumCard({
    super.key,
    required this.museum,
    this.featured = false,
    this.compact = false,
  });
  final Museum museum;
  final bool featured;
  final bool compact;
  String get _heroTag =>
      'museum-photo:${featured ? 'home' : 'collection'}:${museum.id}';

  String get _displayCity {
    if (museum.cityCode == '01' ||
        museum.location.toLowerCase().contains('hà nội')) {
      return 'HÀ NỘI';
    }
    if (museum.cityCode == '79' ||
        museum.location.toLowerCase().contains('hồ chí minh') ||
        museum.location.toLowerCase().contains('hcm')) {
      return 'TP. HỒ CHÍ MINH';
    }
    if (museum.cityCode == '48' ||
        museum.location.toLowerCase().contains('đà nẵng')) {
      return 'ĐÀ NẴNG';
    }
    if (museum.cityCode == '46' ||
        museum.location.toLowerCase().contains('huế')) {
      return 'THỪA THIÊN HUẾ';
    }
    if (museum.cityCode == '31' ||
        museum.location.toLowerCase().contains('hải phòng')) {
      return 'HẢI PHÒNG';
    }
    if (museum.location.isNotEmpty) {
      final parts = museum.location.split(',');
      if (parts.isNotEmpty) return parts.last.trim().toUpperCase();
    }
    return 'VIỆT NAM';
  }

  @override
  Widget build(BuildContext context) => HoverLift(
    child: Material(
      color: VisitorColors.surface1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VisitorRadius.xl),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPage(
          context,
          MuseumDetailScreen(museum: museum, heroTag: _heroTag),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                HeroMode(
                  enabled: !reduceHeritageMotion(context),
                  child: Hero(
                    tag: _heroTag,
                    flightShuttleBuilder:
                        (context, animation, direction, from, to) =>
                            MuseumPhoto(
                              museumId: museum.id,
                              imageUrl: museum.imageUrl,
                              height: 300,
                            ),
                    child: compact
                        ? AspectRatio(
                            aspectRatio: 16 / 9,
                            child: MuseumPhoto(
                              museumId: museum.id,
                              imageUrl: museum.imageUrl,
                            ),
                          )
                        : ParallaxPhoto(
                            height: featured ? 238 : 200,
                            child: MuseumPhoto(
                              museumId: museum.id,
                              imageUrl: museum.imageUrl,
                              height: featured ? 238 : 200,
                            ),
                          ),
                  ),
                ),
                Positioned(
                  top: 14,
                  left: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(VisitorRadius.xs),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: 16,
                          color: AppColors.deepBurgundy,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _displayCity,
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.deepBurgundy,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                        if (museum.distanceKm != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: VisitorColors.surface2,
                              borderRadius: BorderRadius.circular(
                                VisitorRadius.xs,
                              ),
                            ),
                            child: Text(
                              museum.formattedDistance,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.deepBurgundy,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (featured)
                  Positioned(
                    bottom: 0,
                    right: 18,
                    child: Container(
                      width: 48,
                      height: 58,
                      color: AppColors.deepBurgundy,
                      alignment: Alignment.center,
                      child: const HeritageSeal(size: 34, light: true),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!compact) ...[
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 1,
                          color: AppColors.mutedGold,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Eyebrow('${museum.category} · Di sản Việt'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    museum.name,
                    style: AppTextStyles.cardTitle.copyWith(
                      color: AppColors.deepBurgundy,
                      fontSize: 25,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (compact && museum.categories.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final category in museum.categories.take(3))
                          _CategoryTag(
                            category.label(isEnglish: context.l10n.isEn),
                          ),
                        if (museum.categories.length > 3)
                          _CategoryTag('+${museum.categories.length - 3}'),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (museum.shortIntro.isNotEmpty)
                    Text(
                      museum.shortIntro,
                      maxLines: compact ? 3 : null,
                      overflow: compact ? TextOverflow.ellipsis : null,
                      style: AppTextStyles.bodyMedium,
                    ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: const BoxDecoration(
                      border: Border(top: BorderSide(color: AppColors.border)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.account_balance_outlined,
                          size: 19,
                          color: AppColors.deepBurgundy,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Bước vào bảo tàng',
                            style: AppTextStyles.buttonText.copyWith(
                              color: AppColors.deepBurgundy,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward,
                          size: 22,
                          color: AppColors.deepBurgundy,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ArtifactCard extends StatelessWidget {
  const ArtifactCard({super.key, required this.artifact});
  final Artifact artifact;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: HoverLift(
      child: Material(
        color: VisitorColors.surface1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VisitorRadius.xl),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPage(
            context,
            ArtifactDetailScreen(
              artifact: artifact,
              museumName: AppServices.catalog.museumName(artifact.museumId),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                SizedBox(
                  width: 86,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(VisitorRadius.md),
                    child: ArtifactPhoto(artifact: artifact, height: 108),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artifact.category.toUpperCase(),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.deepBurgundy,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        artifact.name,
                        style: AppTextStyles.sectionTitle.copyWith(
                          color: AppColors.deepBurgundy,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(artifact.period, style: AppTextStyles.bodySmall),
                      const SizedBox(height: 6),
                      Text(
                        AppServices.catalog.museumName(artifact.museumId),
                        style: AppTextStyles.caption,
                      ),
                      Text(artifact.location, style: AppTextStyles.caption),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.chevron_right, size: 20),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _CategoryTag extends StatelessWidget {
  const _CategoryTag(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: VisitorColors.surface2,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text(label, style: AppTextStyles.caption),
    ),
  );
}
