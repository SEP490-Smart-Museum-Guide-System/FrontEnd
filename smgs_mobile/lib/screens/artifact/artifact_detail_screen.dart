import '../../core/localization/app_localizations.dart';
import '../../services/app_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_config.dart';
import '../../widgets/museum_ui.dart';
import '../../widgets/artifact_gallery.dart';
import '../../models/artifact.dart';
import '../../services/app_services.dart';
import '../../services/backend_api.dart';
import '../../services/discovery_api_service.dart';
import '../../services/visitor_experience_api.dart';
import '../../data/visit_store.dart';
import '../ai_guide/ai_guide_screen.dart';
import 'artifact_listening_screen.dart';
import '../profile/services_screen.dart';
import '../profile/support_refund_screen.dart';
import 'artifact_3d_screen.dart';
import 'daily_quiz_screen.dart';
import 'artifact_qr_scanner.dart';

enum _PremiumFeature { audio, model3d }

class ArtifactDetailScreen extends StatefulWidget {
  const ArtifactDetailScreen({
    super.key,
    required this.artifact,
    required this.museumName,
    this.visitId,
    this.isVisited = false,
    this.requireScanToUnlock = false,
  });
  final Artifact artifact;
  final String museumName;
  final int? visitId;
  final bool isVisited;
  final bool requireScanToUnlock;
  @override
  State<ArtifactDetailScreen> createState() => _ArtifactDetailScreenState();
}

class _ArtifactDetailScreenState extends State<ArtifactDetailScreen> {
  bool _skipQuiz = false;
  Map<String, dynamic>? _publishedContent;
  String? _contentError;
  bool _isContent403 = false;
  bool? _hasDigitalPass;
  Artifact? _detail;
  bool _photoError = false;
  bool _loadingPhotos = false;
  late bool _isStopVisited = widget.isVisited;

  Future<void> _scanThisStop(BuildContext context, int visitId) async {
    final scanned = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ArtifactQrScanner(
          visitId: visitId,
          direct: true,
          popOnSuccess: true,
          expectedArtifactId: widget.artifact.id,
        ),
      ),
    );
    if (!context.mounted) return;
    if (scanned == true) {
      setState(() => _isStopVisited = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPreferences.instance.language == 'en'
                ? 'Stop confirmed & content unlocked!'
                : 'Đã xác nhận điểm dừng & mở khóa thuyết minh!',
          ),
          backgroundColor: const Color(0xFF2E7D32),
        ),
      );
    } else if (scanned == false) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppPreferences.instance.language == 'en'
                ? 'Scanned another exhibit. Scan "${widget.artifact.name}" QR to unlock this stop.'
                : 'Bạn vừa quét mã của hiện vật khác. Hãy quét đúng mã QR của "${widget.artifact.name}" để mở khóa trạm này.',
          ),
          backgroundColor: AppColors.deepBurgundy,
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      VisitStore.instance.view(widget.artifact);
      final id = int.tryParse(widget.artifact.id);
      if (id == null || id <= 0) return;
      try {
        await VisitorExperienceApi.recordDetailView(id, ScanRequest.uuid());
      } on Exception {
        // A failed analytics request must leave the artifact readable.
      }
    });
    _loadPublishedContent();
    _loadPhotos();
    _loadPassStatus();
  }

  Future<void> _loadPassStatus() async {
    if (widget.artifact.accessLevel != 'premium') return;
    if (AppServices.auth.user == null) {
      if (mounted) setState(() => _hasDigitalPass = false);
      return;
    }
    try {
      final passes = await BackendApi.list('commerce/passes/me');
      final now = DateTime.now().toUtc();
      final museumId = widget.artifact.museumId;
      final active = passes.any((p) {
        final sameMuseum =
            museumId.isEmpty || p['museumId']?.toString() == museumId;
        if (!sameMuseum) return false;
        if (p['isValid'] != true) return false;
        final claimedAt = DateTime.tryParse('${p['claimedAt'] ?? ''}');
        if (claimedAt != null && claimedAt.toUtc().isAfter(now)) return false;
        final expiresAt = DateTime.tryParse('${p['expiresAt'] ?? ''}');
        if (expiresAt != null && !expiresAt.toUtc().isAfter(now)) return false;
        return true;
      });
      if (mounted) setState(() => _hasDigitalPass = active);
    } catch (_) {
      // Keep unknown if pass lookup fails so valid visitors are not wrongly blocked.
    }
  }

  Future<void> _openServices() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ServicesScreen(
          museumName: widget.museumName,
          museumId: widget.artifact.museumId.isEmpty
              ? null
              : widget.artifact.museumId,
          initialDigitalOnly: true,
        ),
      ),
    );
    if (!mounted) return;
    await Future.wait([
      _loadPublishedContent(),
      _loadPhotos(),
      _loadPassStatus(),
    ]);
  }

  Future<void> _loadPhotos() async {
    final id = int.tryParse(widget.artifact.id);
    if (id == null) return;
    if (_photoError) {
      for (final url in (_detail?.photos ?? widget.artifact.photos)) {
        if (Uri.tryParse(url)?.hasScheme == true) {
          PaintingBinding.instance.imageCache.evict(NetworkImage(url));
        }
      }
    }
    setState(() {
      _loadingPhotos = true;
      _photoError = false;
    });
    try {
      final json = await DiscoveryApiService.fetchArtifactDetail(id);
      if (mounted) {
        setState(() => _detail = Artifact.fromBackendJson(json));
      }
    } catch (_) {
      if (mounted) setState(() => _photoError = true);
    } finally {
      if (mounted) setState(() => _loadingPhotos = false);
    }
  }

  Future<void> _loadPublishedContent() async {
    final aId = int.tryParse(widget.artifact.id);
    if (aId != null) {
      try {
        final content = await DiscoveryApiService.fetchPublishedContent(
          aId,
          languageCode: AppPreferences.instance.language,
        );
        if (mounted) {
          setState(() {
            _publishedContent = content;
            _contentError = null;
            _isContent403 = false;
          });
        }
      } catch (e) {
        if (mounted) {
          final msg = e.toString().toLowerCase();
          final is403 =
              (e is BackendResponseException && e.statusCode == 403) ||
              msg.contains('403') ||
              msg.contains('premium') ||
              msg.contains('pass');
          setState(() {
            _isContent403 = is403;
            if (is403) _hasDigitalPass = false;
            _contentError =
                is403 || widget.artifact.story.trim().isNotEmpty
                    ? null
                    : 'Chưa tải được nội dung thuyết minh. Vui lòng thử lại.';
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final a = widget.artifact;
    final summary = _publishedContent?['title'] as String? ?? a.summary;
    final story = _publishedContent?['description'] as String? ?? a.story;
    final detail = _detail;
    final photos = detail != null && detail.photos.isNotEmpty
        ? detail.photos
        : a.photos;
    final modelArtifact = detail?.modelUrl?.trim().isNotEmpty == true
        ? detail!
        : a;
    final modelUrl = modelArtifact.modelUrl?.trim() ?? '';
    final uri = Uri.tryParse(modelUrl);
    final hasModel = modelUrl.startsWith('assets/models/') ||
        (uri != null &&
            {'https', 'http'}.contains(uri.scheme) &&
            uri.host.isNotEmpty);
    void model() =>
        openPage(context, Artifact3DScreen(artifact: modelArtifact));
    void ask() => openPage(context, AiGuideScreen(artifact: a));
    final audio = ApiConfig.mediaUrl(_publishedContent?['audioUrl'] as String?);
    final narration = (_publishedContent?['narrationText'] as String?)?.trim();
    final script = narration?.isNotEmpty == true
        ? narration!
        : (_publishedContent?['description'] as String? ?? '');
    final metadata = <String, String>{};
    final paragraphs = <String>[];
    for (final line in (story.trim().isEmpty ? summary : story).split('\n')) {
      final match = RegExp(
        r'^\s*[-*]?\s*(Tên hiện vật|Tên tiếng Anh|Chất liệu|Niên đại|Đặc điểm)\s*:\s*(.+)$',
        caseSensitive: false,
      ).firstMatch(line);
      if (match == null) {
        paragraphs.add(line);
      } else {
        final key = match[1]!.toLowerCase();
        final value = match[2]!.trim();
        metadata[key] = value;
        if (key == 'chất liệu' || key == 'niên đại') paragraphs.add(line);
        if (key == 'đặc điểm') paragraphs.add(value);
      }
    }
    if (!metadata.containsKey('niên đại') && a.period.trim().isNotEmpty) {
      paragraphs.add('Niên đại: ${a.period.trim()}');
    }
    final storyText = paragraphs.join('\n').trim();
    final hasNarration = audio.isNotEmpty ||
        ((a.accessLevel == 'free' || _hasDigitalPass == true) &&
            script.trim().isNotEmpty);
    final isPremiumPreviewOnly =
        a.accessLevel == 'premium' &&
        audio.isEmpty &&
        !hasModel &&
        (_isContent403 || _hasDigitalPass == false);
    final activeVisitId = widget.visitId ?? (VisitorSession.activeVisit?['id'] as int?);
    final isCurrentMuseum = VisitorSession.activeVisit == null ||
        VisitorSession.activeVisit?['museumId'] == null ||
        widget.artifact.museumId.isEmpty ||
        VisitorSession.activeVisit?['museumId']?.toString() == widget.artifact.museumId;
    final effectiveVisitId = isCurrentMuseum ? activeVisitId : null;
    final isStopLocked = widget.requireScanToUnlock && !_isStopVisited;
    final teaserText = storyText.length > 130
        ? '${storyText.substring(0, 130).trimRight()}…'
        : storyText;

    final children = <Widget>[
      if (_loadingPhotos) const LinearProgressIndicator(),
      if (_photoError)
        Row(
          children: [
            const Expanded(child: Text('Chưa tải đủ ảnh hiện vật.')),
            TextButton(onPressed: _loadPhotos, child: const Text('Thử lại')),
          ],
        ),
      Row(
        children: [
          Expanded(
            child: Eyebrow(l10n.isEn ? 'MUSEUM ARTIFACT' : 'HIỆN VẬT BẢO TÀNG'),
          ),
          if (isPremiumPreviewOnly) ...[
            const SizedBox(width: 8),
            _buildPremiumHeaderBadge(),
          ],
        ],
      ),
      const SizedBox(height: 8),
      Text(a.name, style: AppTextStyles.pageTitle.copyWith(height: 1.2)),
      if (metadata['tên tiếng anh'] case final String name)
        Text(
          name,
          style: AppTextStyles.caption.copyWith(fontStyle: FontStyle.italic),
        ),
      const SizedBox(height: 8),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.location_on_outlined, size: 17),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              [
                widget.museumName,
                a.location,
              ].where((value) => value.isNotEmpty).join(' · '),
              style: AppTextStyles.caption,
            ),
          ),
        ],
      ),
      if (l10n.isEn &&
          ((_publishedContent != null &&
                  _publishedContent?['languageCode'] != null &&
                  _publishedContent?['languageCode'] != 'en') ||
              (a.languageCode != null && a.languageCode != 'en'))) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: VisitorColors.surface2,
            borderRadius: BorderRadius.circular(VisitorRadius.sm),
            border: Border.all(color: VisitorColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.info_outline,
                size: 14,
                color: VisitorColors.secondaryText,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  l10n.fallbackTranslationNote,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 12,
                    color: VisitorColors.secondaryText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 20),
      if (_contentError != null && story.trim().isEmpty) ...[
        Notice(_contentError!),
        TextButton(
          onPressed: () {
            setState(() => _contentError = null);
            _loadPublishedContent();
          },
          child: const Text('Thử lại'),
        ),
      ],
      if (isStopLocked) ...[
        if (teaserText.isNotEmpty) ...[
          Eyebrow(l10n.isEn ? 'Stop Preview' : 'Giới thiệu điểm dừng'),
          const SizedBox(height: 6),
          Text(
            teaserText,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.secondaryText,
              height: 1.5,
              fontStyle: FontStyle.italic,
            ),
          ),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: VisitorColors.surface1,
            borderRadius: BorderRadius.circular(VisitorRadius.xl),
            border: Border.all(
              color: AppColors.deepBurgundy.withValues(alpha: 0.35),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.deepBurgundy.withValues(alpha: 0.05),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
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
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      color: AppColors.deepBurgundy,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.isEn
                          ? 'On-Site Stop Content Locked'
                          : 'Nội dung thuyết minh tại trạm đang khóa',
                      style: AppTextStyles.cardTitle.copyWith(
                        fontSize: 15.5,
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                effectiveVisitId != null
                    ? (l10n.isEn
                        ? 'Move to this exhibit location (${a.location.isEmpty ? "Gallery" : a.location}) and scan the on-site QR plaque to check in, earn tour points, and unlock the full historical story, AI audio narration, Q&A chatbot, and quiz.'
                        : 'Hãy di chuyển đến vị trí trưng bày (${a.location.isEmpty ? "Phòng trưng bày" : a.location}) và quét mã QR tại hiện vật để xác nhận điểm dừng, tích điểm hành trình và mở khóa toàn bộ câu chuyện lịch sử, thuyết minh âm thanh, hỏi đáp AI cùng thử thách Quiz.')
                    : (l10n.isEn
                        ? 'This is a preview of a tour station. Start the tour and scan the on-site QR code at the exhibit to unlock the full story, audio guide, AI Q&A, and quiz.'
                        : 'Đây là thông tin nhận diện trước của trạm dừng trong tour. Hãy bấm "Bắt đầu hành trình" và quét mã QR trực tiếp tại hiện vật để mở khóa toàn bộ câu chuyện lịch sử, thuyết minh âm thanh, hỏi đáp AI và Quiz.'),
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.darkBrown,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildLockedFeaturePill(
                    Icons.menu_book_outlined,
                    l10n.isEn ? 'Full Story' : 'Câu chuyện đầy đủ',
                  ),
                  _buildLockedFeaturePill(
                    Icons.headphones_outlined,
                    l10n.isEn ? 'Audio Guide' : 'Thuyết minh âm thanh',
                  ),
                  _buildLockedFeaturePill(
                    Icons.chat_bubble_outline,
                    l10n.isEn ? 'Ask AI Guide' : 'Hỏi đáp AI',
                  ),
                  _buildLockedFeaturePill(
                    Icons.quiz_outlined,
                    l10n.isEn ? 'Artifact Quiz' : 'Thử thách Quiz',
                  ),
                ],
              ),
            ],
          ),
        ),
      ] else ...[
        if (isPremiumPreviewOnly) ...[
          _buildPremiumUpgradeShowcase(context, l10n.isEn),
          const SizedBox(height: 20),
        ],
        if (storyText.isNotEmpty) ...[
          Eyebrow(l10n.isEn ? 'Story' : 'Câu chuyện'),
          const Text(
            '“',
            style: TextStyle(fontSize: 42, height: 1, color: AppColors.mutedGold),
          ),
          Text(
            storyText,
            style: AppTextStyles.titleMedium.copyWith(
              fontWeight: FontWeight.w400,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 18),
        ],
        if (!_skipQuiz && !isPremiumPreviewOnly)
          Panel(
            gold: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.isEn ? 'Finished exploring?' : 'Bạn đã tìm hiểu xong?',
                  style: AppTextStyles.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.isEn
                      ? 'Try a few quick questions about this artifact.'
                      : 'Thử vài câu hỏi ngắn về hiện vật này.',
                  style: AppTextStyles.caption,
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: l10n.isEn ? 'Take Quiz Now' : 'Làm Quiz ngay',
                  onPressed: () =>
                      openPage(context, DailyQuizScreen(artifactId: a.id)),
                ),
                TextButton(
                  onPressed: () => setState(() => _skipQuiz = true),
                  child: Text(l10n.isEn ? 'Later' : 'Để sau'),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        TextButton.icon(
          label: Text(
            l10n.isEn ? 'Feedback on this artifact' : 'Góp ý về hiện vật này',
          ),
          icon: const Icon(Icons.chat_bubble_outline, size: 16),
          onPressed: () => openPage(
            context,
            SupportRefundScreen(
              initialCategory: 'service',
              initialSubject: l10n.isEn
                  ? 'Artifact feedback: ${a.name}'
                  : 'Góp ý về hiện vật: ${a.name}',
            ),
          ),
        ),
      ],
    ];

    return Scaffold(
      backgroundColor: Colors.white,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            centerTitle: true,
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            expandedHeight: (MediaQuery.sizeOf(context).height * .46).clamp(
              240.0,
              420.0,
            ),
            title: LayoutBuilder(
              builder: (context, _) {
                final bar = context
                    .dependOnInheritedWidgetOfExactType<
                      FlexibleSpaceBarSettings
                    >();
                return bar == null || bar.currentExtent <= bar.minExtent + 1
                    ? Text(
                        a.name,
                        style: AppTextStyles.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      )
                    : const SizedBox.shrink();
              },
            ),
            leadingWidth: 60,
            leading: Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Center(
                child: IconButton.filledTonal(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  style: IconButton.styleFrom(
                    shape: const CircleBorder(),
                    backgroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.maybePop(context),
                  icon: const BackButtonIcon(),
                ),
              ),
            ),
            actions: [
              IconButton.filledTonal(
                tooltip: l10n.isEn ? 'Share artifact' : 'Chia sẻ hiện vật',
                style: IconButton.styleFrom(
                  shape: const CircleBorder(),
                  backgroundColor: Colors.white,
                ),
                onPressed: () async {
                  try {
                    await SystemChannels.platform.invokeMethod<void>(
                      'Share.invoke',
                      '${a.name} · ${widget.museumName}',
                    );
                    return;
                  } on MissingPluginException {
                    // Copy the details on platforms without a share sheet.
                  }
                  await Clipboard.setData(
                    ClipboardData(text: '${a.name} · ${widget.museumName}'),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          l10n.isEn
                              ? 'Copied artifact details.'
                              : 'Đã sao chép thông tin hiện vật.',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.ios_share_outlined),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: ListenableBuilder(
                  listenable: VisitStore.instance,
                  builder: (context, _) {
                    final saved = VisitStore.instance.saved.contains(a.id);
                    return IconButton.filledTonal(
                      tooltip: saved
                          ? (l10n.isEn ? 'Remove bookmark' : 'Bỏ lưu hiện vật')
                          : (l10n.isEn ? 'Save artifact' : 'Lưu hiện vật'),
                      style: IconButton.styleFrom(
                        shape: const CircleBorder(),
                        backgroundColor: Colors.white,
                      ),
                      isSelected: saved,
                      selectedIcon: const Icon(Icons.bookmark),
                      icon: const Icon(Icons.bookmark_border),
                      onPressed: () => VisitStore.instance.toggleSave(a.id),
                    );
                  },
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              collapseMode: CollapseMode.pin,
              background: ArtifactGallery(
                photos: photos,
                name: a.name,
                cover: true,
                onModel: hasModel && !isStopLocked ? model : null,
                onLockedModel: isPremiumPreviewOnly && !isStopLocked
                    ? () => _showPremiumUpgradeSheet(
                        context,
                        focus: _PremiumFeature.model3d,
                      )
                    : null,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Transform.translate(
              offset: const Offset(0, -14),
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 9, 18, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 34,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.mutedGold.withValues(alpha: .35),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ...children,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (effectiveVisitId != null && (widget.requireScanToUnlock || widget.isVisited)) ...[
                Padding(
                  padding: EdgeInsets.only(bottom: isStopLocked ? 0 : 8),
                  child: SizedBox(
                    width: double.infinity,
                    height: isStopLocked ? 52 : 48,
                    child: _isStopVisited
                        ? Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFE8F5E9),
                              borderRadius: BorderRadius.circular(VisitorRadius.full),
                              border: Border.all(
                                color: const Color(0xFF81C784).withValues(alpha: 0.6),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF2E7D32),
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  l10n.isEn ? 'Stop Confirmed in Visit' : 'Đã xác nhận điểm dừng này',
                                  style: const TextStyle(
                                    color: Color(0xFF2E7D32),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          )
                        : FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.deepBurgundy,
                              foregroundColor: AppColors.antiqueIvory,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(VisitorRadius.full),
                              ),
                            ),
                            icon: const Icon(Icons.qr_code_scanner, size: 20),
                            label: Text(
                              l10n.isEn
                                  ? 'Scan QR to Confirm & Unlock Stop'
                                  : 'Quét QR xác nhận & Mở khóa trạm này',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: () => _scanThisStop(context, effectiveVisitId),
                          ),
                  ),
                ),
              ],
              if (!isStopLocked)
                Row(
                  children: [
                    if (hasNarration) ...[
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 56),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.play_circle_fill),
                          label: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(l10n.playAudio, maxLines: 1),
                          ),
                          onPressed: () async {
                            final action = await Navigator.of(context)
                                .push<ListeningAction>(
                                  MaterialPageRoute(
                                    builder: (_) => ArtifactListeningScreen(
                                      artifact: a,
                                      photos: photos,
                                      modelUrl: hasModel ? modelUrl : null,
                                      description: story.trim().isEmpty
                                          ? summary
                                          : story,
                                      narration: script,
                                      audioUrl: audio.isEmpty ? null : audio,
                                    ),
                                  ),
                                );
                            if (!context.mounted) return;
                            if (action == ListeningAction.quiz) {
                              openPage(context, DailyQuizScreen(artifactId: a.id));
                            } else if (action == ListeningAction.ask) {
                              ask();
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                    ] else if (isPremiumPreviewOnly) ...[
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 56),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            backgroundColor: AppColors.deepBurgundy,
                            foregroundColor: AppColors.antiqueIvory,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () => _showPremiumUpgradeSheet(
                            context,
                            focus: _PremiumFeature.audio,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.headphones_rounded,
                                  size: 19,
                                  color: Color(0xFFF4EAD8),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  l10n.isEn
                                      ? 'Unlock Audio & 3D'
                                      : 'Mở khóa Audio & 3D',
                                  maxLines: 1,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.lock_rounded,
                                  size: 14,
                                  color: Color(0xFFE8C89B),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 56),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                        ),
                        onPressed: ask,
                        icon: const Icon(Icons.chat_bubble_outline, size: 17),
                        label: Text(
                          l10n.isEn ? 'Ask AI' : 'Hỏi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPremiumHeaderBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: VisitorColors.surfaceGold,
        borderRadius: BorderRadius.circular(VisitorRadius.full),
        border: Border.all(
          color: AppColors.mutedGold.withValues(alpha: 0.65),
        ),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.workspace_premium_rounded,
            size: 13.5,
            color: AppColors.deepBurgundy,
          ),
          SizedBox(width: 4),
          Text(
            'PREMIUM',
            style: TextStyle(
              fontFamily: AppTextStyles.sansFamily,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: AppColors.deepBurgundy,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPremiumUpgradeShowcase(BuildContext context, bool isEn) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [VisitorColors.surface1, VisitorColors.surfaceGold],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.mutedGold.withValues(alpha: 0.65),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.mutedGold.withValues(alpha: 0.12),
            blurRadius: 12,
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
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: AppColors.deepBurgundy.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  size: 17,
                  color: AppColors.deepBurgundy,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEn
                          ? 'Premium Experience'
                          : 'Trải nghiệm nâng cao',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.deepBurgundy,
                        height: 1.25,
                      ),
                    ),
                    Text(
                      isEn
                          ? 'Free preview active · Upgrade to unlock'
                          : 'Đang xem bản miễn phí · Nâng cấp để mở khóa',
                      style: const TextStyle(
                        fontFamily: AppTextStyles.sansFamily,
                        fontSize: 11.5,
                        color: VisitorColors.secondaryText,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _buildLockedUpgradeTile(
                    icon: Icons.headphones_rounded,
                    title: isEn ? 'AI Audio Guide' : 'Thuyết minh AI',
                    subtitle: isEn
                        ? 'Immersive narration'
                        : 'Giọng đọc sống động',
                    previewVisual: _buildMiniWaveform(),
                    onTap: () => _showPremiumUpgradeSheet(
                      context,
                      focus: _PremiumFeature.audio,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildLockedUpgradeTile(
                    icon: Icons.view_in_ar_rounded,
                    title: isEn ? '3D Model' : 'Mô hình 3D',
                    subtitle: isEn
                        ? 'Zoom & inspect details'
                        : 'Phóng to chi tiết',
                    previewVisual: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.threesixty_rounded,
                          size: 14,
                          color: AppColors.deepBurgundy.withValues(alpha: 0.78),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          isEn ? '360° View' : 'Xoay 360°',
                          style: TextStyle(
                            fontFamily: AppTextStyles.sansFamily,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.deepBurgundy.withValues(
                              alpha: 0.82,
                            ),
                          ),
                        ),
                      ],
                    ),
                    onTap: () => _showPremiumUpgradeSheet(
                      context,
                      focus: _PremiumFeature.model3d,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.quiz_outlined,
                size: 14,
                color: AppColors.deepBurgundy.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isEn
                      ? 'Includes interactive exhibit Quiz & Group Key support'
                      : 'Kèm Quiz tương tác · Hỗ trợ nhập Mã nhóm',
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: AppColors.darkBrown,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.deepBurgundy,
              foregroundColor: AppColors.antiqueIvory,
              minimumSize: const Size(double.infinity, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _openServices,
            icon: const Icon(
              Icons.card_membership_outlined,
              size: 17,
              color: Color(0xFFF4EAD8),
            ),
            label: Text(
              isEn
                  ? 'Buy / Activate Digital Pass'
                  : 'Mua hoặc kích hoạt Gói dịch vụ số',
              style: const TextStyle(
                fontFamily: AppTextStyles.sansFamily,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockedUpgradeTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Widget previewVisual,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.mutedGold.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: VisitorColors.surfaceBrand,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(icon, size: 17, color: AppColors.deepBurgundy),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: VisitorColors.surfaceGold,
                      borderRadius: BorderRadius.circular(VisitorRadius.full),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_rounded,
                          size: 11,
                          color: AppColors.deepBurgundy,
                        ),
                        SizedBox(width: 3),
                        Text(
                          'PRO',
                          style: TextStyle(
                            fontFamily: AppTextStyles.sansFamily,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.deepBurgundy,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: const TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.darkBrown,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 4),
              previewVisual,
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  fontFamily: AppTextStyles.sansFamily,
                  fontSize: 11,
                  color: VisitorColors.secondaryText,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMiniWaveform() {
    const heights = [6.0, 12.0, 9.0, 15.0, 11.0, 14.0, 7.0, 11.0, 8.0];
    return SizedBox(
      height: 16,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < heights.length; i++) ...[
            Container(
              width: 2.5,
              height: heights[i],
              decoration: BoxDecoration(
                color: i < 4
                    ? AppColors.deepBurgundy.withValues(alpha: 0.72)
                    : AppColors.mutedGold.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            if (i < heights.length - 1) const SizedBox(width: 2.5),
          ],
        ],
      ),
    );
  }

  Future<void> _showPremiumUpgradeSheet(
    BuildContext context, {
    required _PremiumFeature focus,
  }) async {
    final isEn = context.l10n.isEn;
    final headline = switch (focus) {
      _PremiumFeature.model3d =>
        isEn ? 'Unlock 360° Interactive 3D' : 'Mở khóa Mô hình 3D 360°',
      _PremiumFeature.audio =>
        isEn ? 'Unlock AI Audio Narration' : 'Mở khóa Thuyết minh âm thanh AI',
    };
    final subtitle = isEn
        ? 'You already enjoy free photos & story of "${widget.artifact.name}". Upgrade with a Digital Guide Pass for the full immersive experience.'
        : 'Bạn đã có thể xem miễn phí ảnh & mô tả của "${widget.artifact.name}". Nâng cấp Gói dịch vụ số để mở khóa trải nghiệm trọn vẹn hơn.';

    final shouldOpenServices = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.mutedGold.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _buildPremiumHeaderBadge(),
                ),
                const SizedBox(height: 10),
                Text(
                  headline,
                  style: AppTextStyles.sectionTitle.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.deepBurgundy,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  subtitle,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.darkBrown,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: VisitorColors.surface1,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: VisitorColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn
                            ? 'FREE PREVIEW (CURRENT)'
                            : 'BẢN MIỄN PHÍ (ĐANG XEM)',
                        style: const TextStyle(
                          fontFamily: AppTextStyles.sansFamily,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: VisitorColors.secondaryText,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildTierCompareItem(
                        icon: Icons.check_circle_outline_rounded,
                        iconColor: VisitorColors.secondaryText,
                        title: isEn
                            ? 'Exhibit photos & historical description'
                            : 'Xem hình ảnh & câu chuyện mô tả',
                      ),
                      const SizedBox(height: 4),
                      _buildTierCompareItem(
                        icon: Icons.check_circle_outline_rounded,
                        iconColor: VisitorColors.secondaryText,
                        title: isEn
                            ? 'Basic Q&A with AI Guide'
                            : 'Hỏi đáp cơ bản với Trợ lý AI',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [VisitorColors.surface1, VisitorColors.surfaceGold],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.mutedGold.withValues(alpha: 0.75),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn
                            ? 'DIGITAL GUIDE PASS (UPGRADE)'
                            : 'GÓI DỊCH VỤ SỐ (NÂNG CẤP)',
                        style: const TextStyle(
                          fontFamily: AppTextStyles.sansFamily,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: AppColors.deepBurgundy,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _buildTierCompareItem(
                        icon: Icons.headphones_rounded,
                        iconColor: AppColors.deepBurgundy,
                        title: isEn
                            ? 'AI Audio Narration'
                            : 'Thuyết minh âm thanh AI',
                        subtitle: isEn
                            ? 'Listen hands-free while admiring the artifact'
                            : 'Nghe kể chuyện sống động, không cần đọc chữ dài',
                        highlighted: focus == _PremiumFeature.audio,
                      ),
                      const SizedBox(height: 8),
                      _buildTierCompareItem(
                        icon: Icons.view_in_ar_rounded,
                        iconColor: AppColors.deepBurgundy,
                        title: isEn
                            ? 'Interactive 360° 3D Model'
                            : 'Mô hình 3D tương tác 360°',
                        subtitle: isEn
                            ? 'Rotate and zoom in on intricate craftsmanship'
                            : 'Xoay, thu phóng và ngắm cận cảnh từng hoa văn',
                        highlighted: focus == _PremiumFeature.model3d,
                      ),
                      const SizedBox(height: 8),
                      _buildTierCompareItem(
                        icon: Icons.quiz_outlined,
                        iconColor: AppColors.deepBurgundy,
                        title: isEn
                            ? 'Artifact Quiz & Heritage Points'
                            : 'Thử thách Quiz & tích điểm khám phá',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.deepBurgundy,
                    foregroundColor: AppColors.antiqueIvory,
                    minimumSize: const Size(double.infinity, 52),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                  icon: const Icon(
                    Icons.card_membership_outlined,
                    size: 19,
                    color: Color(0xFFF4EAD8),
                  ),
                  label: Text(
                    isEn
                        ? 'Buy / Activate Digital Pass'
                        : 'Mua hoặc kích hoạt Gói dịch vụ số',
                    style: const TextStyle(
                      fontFamily: AppTextStyles.sansFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(false),
                  child: Text(
                    isEn ? 'Continue Free Preview' : 'Để sau, tiếp tục xem miễn phí',
                    style: const TextStyle(color: VisitorColors.secondaryText),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (shouldOpenServices == true && mounted) {
      await _openServices();
    }
  }

  Widget _buildTierCompareItem({
    required IconData icon,
    required Color iconColor,
    required String title,
    String? subtitle,
    bool highlighted = false,
  }) {
    return Container(
      padding: highlighted
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 6)
          : EdgeInsets.zero,
      decoration: highlighted
          ? BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.mutedGold.withValues(alpha: 0.65),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 17, color: iconColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: AppTextStyles.sansFamily,
                    fontSize: 13.5,
                    fontWeight:
                        highlighted ? FontWeight.w700 : FontWeight.w600,
                    color: AppColors.darkBrown,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: AppTextStyles.sansFamily,
                      fontSize: 12,
                      color: VisitorColors.secondaryText,
                      height: 1.35,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockedFeaturePill(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: VisitorColors.surface2,
        borderRadius: BorderRadius.circular(VisitorRadius.full),
        border: Border.all(
          color: AppColors.mutedGold.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 13.5,
            color: AppColors.deepBurgundy.withValues(alpha: 0.75),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.darkBrown,
            ),
          ),
        ],
      ),
    );
  }
}
