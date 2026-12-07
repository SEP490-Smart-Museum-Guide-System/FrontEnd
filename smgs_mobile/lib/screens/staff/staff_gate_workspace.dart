import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../models/experience.dart';
import '../../services/app_services.dart';
import '../../services/backend_api.dart';
import '../../services/staff_admission_service.dart';
import '../../widgets/museum_ui.dart';

typedef StaffMuseumsLoader = Future<List<StaffMuseum>> Function();
typedef StaffTicketInspector = Future<AdmissionTicketInfo> Function(
  int museumId,
  String code,
);
typedef StaffTicketChecker = Future<AdmissionCheckInReceipt> Function({
  required int museumId,
  required String code,
  required int quantity,
  required String operationId,
});
typedef StaffQrImagePicker = Future<String?> Function();

String _formatVisitDate(String raw) {
  final clean = raw.trim();
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(clean);
  if (match != null) {
    return '${match[3]}/${match[2]}/${match[1]}';
  }
  final dt = DateTime.tryParse(clean);
  if (dt == null) return clean;
  final local = dt.toLocal();
  return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
}

class StaffGateWorkspace extends StatefulWidget {
  const StaffGateWorkspace({
    super.key,
    this.loadMuseums = StaffAdmissionService.fetchAssignedMuseums,
    this.inspectTicket = StaffAdmissionService.inspectTicket,
    this.checkInTicket = StaffAdmissionService.checkInTicket,
    this.pickQrFromImage,
    this.enableCamera,
  });

  final StaffMuseumsLoader loadMuseums;
  final StaffTicketInspector inspectTicket;
  final StaffTicketChecker checkInTicket;
  final StaffQrImagePicker? pickQrFromImage;

  /// Overrides live camera rendering; defaults to enabled outside Flutter tests.
  final bool? enableCamera;

  @override
  State<StaffGateWorkspace> createState() => _StaffGateWorkspaceState();
}

class _StaffGateWorkspaceState extends State<StaffGateWorkspace> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _historyFilterController =
      TextEditingController();

  MobileScannerController? _scannerController;
  bool _torchOn = false;
  bool _cameraPaused = false;
  int _tabIndex = 0;

  bool _loadingMuseums = true;
  String? _museumsError;
  List<StaffMuseum> _museums = const [];
  StaffMuseum? _activeMuseum;

  bool _inspecting = false;
  bool _pickingImage = false;
  bool _sheetOpen = false;
  String? _inlineError;
  String? _lastAutoCode;
  DateTime? _lastAutoAt;

  List<StaffCheckInLogEntry> _logs = const [];
  String _historyQuery = '';

  bool get _isTestBinding =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  bool get _shouldRunCamera =>
      (widget.enableCamera ?? !_isTestBinding) && !_cameraPaused;

  String get _staffEmail => AppServices.auth.user?.email ?? '';

  @override
  void initState() {
    super.initState();
    if (widget.enableCamera ?? !_isTestBinding) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        facing: CameraFacing.back,
        torchEnabled: false,
      );
    }
    _loadMuseums();
  }

  @override
  void dispose() {
    _codeController.dispose();
    _historyFilterController.dispose();
    _scannerController?.dispose();
    super.dispose();
  }

  Future<void> _loadMuseums() async {
    setState(() {
      _loadingMuseums = true;
      _museumsError = null;
    });
    try {
      final list = await widget.loadMuseums();
      if (!mounted) return;
      final selected = list.isNotEmpty
          ? (list.where((m) => m.id == _activeMuseum?.id).firstOrNull ??
                list.first)
          : null;
      setState(() {
        _museums = list;
        _activeMuseum = selected;
        _loadingMuseums = false;
      });
      if (selected != null) {
        await _loadLogsForMuseum(selected.id);
      } else {
        setState(() => _logs = const []);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMuseums = false;
        _museumsError = BackendApi.formatErrorMessage(error);
      });
    }
  }

  Future<void> _loadLogsForMuseum(int museumId) async {
    final loaded = await StaffAdmissionService.loadShiftLogs(
      _staffEmail,
      museumId,
    );
    if (!mounted) return;
    setState(() => _logs = loaded);
  }

  Future<void> _switchMuseum(StaffMuseum museum) async {
    if (_activeMuseum?.id == museum.id) return;
    setState(() {
      _activeMuseum = museum;
      _inlineError = null;
    });
    await _loadLogsForMuseum(museum.id);
  }

  Future<void> _openMuseumPicker() async {
    if (_museums.length <= 1) return;
    final picked = await showModalBottomSheet<StaffMuseum>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Chọn bảo tàng đang trực', style: AppTextStyles.sectionTitle),
              const SizedBox(height: 12),
              ..._museums.map((museum) {
                final selected = museum.id == _activeMuseum?.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: selected
                            ? AppColors.deepBurgundy
                            : AppColors.border,
                      ),
                    ),
                    tileColor: selected
                        ? AppColors.softSand
                        : AppColors.antiqueIvory,
                    leading: Icon(
                      Icons.museum_outlined,
                      color: selected
                          ? AppColors.deepBurgundy
                          : AppColors.darkBrown,
                    ),
                    title: Text(museum.name, style: AppTextStyles.cardTitle),
                    subtitle: museum.address?.isNotEmpty == true
                        ? Text(museum.address!, style: AppTextStyles.caption)
                        : null,
                    trailing: selected
                        ? const Icon(
                            Icons.check_circle,
                            color: AppColors.deepBurgundy,
                          )
                        : null,
                    onTap: () => Navigator.pop(context, museum),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      await _switchMuseum(picked);
    }
  }

  Future<void> _toggleTorch() async {
    final controller = _scannerController;
    if (controller == null) return;
    try {
      await controller.toggleTorch();
      if (!mounted) return;
      setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_inspecting || _sheetOpen || _tabIndex != 0) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final normalized = StaffAdmissionService.normalizeTicketCode(raw);
      if (normalized == null) {
        final now = DateTime.now();
        if (_lastAutoCode == raw &&
            _lastAutoAt != null &&
            now.difference(_lastAutoAt!) < const Duration(seconds: 3)) {
          return;
        }
        _lastAutoCode = raw;
        _lastAutoAt = now;
        setState(() {
          _inlineError =
              'QR này không phải vé vào cổng hợp lệ (cần mã 64 ký tự hex).';
        });
        return;
      }
      final now = DateTime.now();
      if (_lastAutoCode == normalized &&
          _lastAutoAt != null &&
          now.difference(_lastAutoAt!) < const Duration(seconds: 2)) {
        return;
      }
      _lastAutoCode = normalized;
      _lastAutoAt = now;
      _inspectRawCode(normalized);
      break;
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      setState(() => _inlineError = 'Bộ nhớ tạm chưa có mã vé nào.');
      return;
    }
    _codeController.text = text;
    setState(() => _inlineError = null);
  }

  Future<void> _scanFromGallery() async {
    if (_inspecting || _pickingImage || _sheetOpen || _activeMuseum == null) {
      return;
    }
    if (widget.pickQrFromImage == null && kIsWeb) {
      setState(() {
        _inlineError =
            'Trình duyệt web chưa hỗ trợ đọc QR từ ảnh. Hãy dùng camera hoặc nút Dán mã.';
      });
      return;
    }

    setState(() {
      _pickingImage = true;
      _inlineError = null;
    });

    MobileScannerController? tempController;
    String? decodedQr;
    bool userCancelled = false;

    try {
      if (widget.pickQrFromImage != null) {
        decodedQr = await widget.pickQrFromImage!();
        if (decodedQr == null) {
          userCancelled = true;
        }
      } else {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        if (picked == null) {
          userCancelled = true;
        } else {
          final controller =
              _scannerController ??
              (tempController = MobileScannerController(
                formats: const [BarcodeFormat.qrCode],
              ));
          final capture = await controller.analyzeImage(
            picked.path,
            formats: const [BarcodeFormat.qrCode],
          );
          decodedQr = capture?.barcodes.firstOrNull?.rawValue;
        }
      }
    } on UnsupportedError {
      if (mounted) {
        setState(() {
          _pickingImage = false;
          _inlineError =
              'Thiết bị này chưa hỗ trợ quét QR từ thư viện ảnh. Hãy dùng camera hoặc nút Dán mã.';
        });
      }
      return;
    } catch (error) {
      if (mounted) {
        setState(() {
          _pickingImage = false;
          _inlineError = BackendApi.formatErrorMessage(error);
        });
      }
      return;
    } finally {
      await tempController?.dispose();
    }

    if (!mounted) return;
    setState(() => _pickingImage = false);
    if (userCancelled) return;

    if (decodedQr == null || decodedQr.trim().isEmpty) {
      setState(() {
        _inlineError = 'Không tìm thấy mã QR trong ảnh đã chọn.';
      });
      return;
    }
    await _inspectRawCode(decodedQr);
  }

  Future<void> _inspectRawCode(String rawInput) async {
    final museum = _activeMuseum;
    if (museum == null || _inspecting || _sheetOpen) return;

    final normalized = StaffAdmissionService.normalizeTicketCode(rawInput);
    if (normalized == null) {
      setState(() {
        _inlineError =
            'Mã vé phải gồm đúng 64 ký tự hex (A–F, 0–9). Hãy kiểm tra lại QR khách đưa.';
      });
      return;
    }

    setState(() {
      _inspecting = true;
      _inlineError = null;
    });

    AdmissionTicketInfo? ticket;
    String? inspectError;
    try {
      ticket = await widget.inspectTicket(museum.id, normalized);
    } catch (error) {
      inspectError = BackendApi.formatErrorMessage(error);
    }

    if (!mounted) return;
    setState(() {
      _inspecting = false;
      _sheetOpen = true;
    });

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _TicketCheckInSheet(
        museum: museum,
        ticket: ticket,
        inspectError: inspectError,
        checkInTicket: widget.checkInTicket,
        onConfirmed: (receipt) async {
          _codeController.clear();
          final updated = await StaffAdmissionService.appendShiftLog(
            _staffEmail,
            receipt,
          );
          if (!mounted) return;
          setState(() => _logs = updated);
        },
      ),
    );

    if (!mounted) return;
    setState(() => _sheetOpen = false);
  }

  int get _todayCheckedInGuests {
    final now = DateTime.now();
    return _logs
        .where(
          (entry) =>
              entry.checkedInAt.year == now.year &&
              entry.checkedInAt.month == now.month &&
              entry.checkedInAt.day == now.day,
        )
        .fold<int>(0, (sum, entry) => sum + entry.checkedInQuantity);
  }

  Future<void> _confirmClearLogs() async {
    final museum = _activeMuseum;
    if (museum == null || _logs.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa lịch sử ca trên máy?'),
        content: const Text(
          'Thao tác này chỉ xóa danh sách đối chiếu lưu tạm trên điện thoại, không ảnh hưởng dữ liệu check-in trên máy chủ.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Giữ lại'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await StaffAdmissionService.clearShiftLogs(_staffEmail, museum.id);
      if (!mounted) return;
      setState(() => _logs = const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AppServices.auth.user;
    return Scaffold(
      backgroundColor: AppColors.scaffoldBackground,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _loadingMuseums
                  ? const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 12),
                          Text('Đang tải bảo tàng phụ trách…'),
                        ],
                      ),
                    )
                  : _museumsError != null
                  ? _buildMuseumErrorState()
                  : _activeMuseum == null
                  ? _buildNoMuseumState()
                  : IndexedStack(
                      index: _tabIndex,
                      children: [
                        _buildScannerTab(),
                        _buildHistoryAndAccountTab(user),
                      ],
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tabIndex,
        onTap: (index) => setState(() => _tabIndex = index),
        selectedItemColor: AppColors.deepBurgundy,
        unselectedItemColor: AppColors.secondaryText,
        backgroundColor: Colors.white,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.qr_code_scanner),
            label: 'Soát vé',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history),
            label: 'Lịch sử & Tài khoản',
          ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final museum = _activeMuseum;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: const BoxDecoration(
        color: AppColors.antiqueIvory,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(child: Eyebrow('CỔNG KIỂM SOÁT VÉ')),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.deepBurgundy.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Hôm nay: $_todayCheckedInGuests lượt',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.deepBurgundy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(
                    Icons.museum_outlined,
                    size: 18,
                    color: AppColors.deepBurgundy,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: _museums.length > 1 ? _openMuseumPicker : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              museum?.name ?? 'Cổng nhân viên bảo tàng',
                              style: AppTextStyles.cardTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (_museums.length > 1) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.swap_horiz,
                              size: 18,
                              color: AppColors.deepBurgundy,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tải lại bảo tàng',
                    onPressed: _loadingMuseums ? null : _loadMuseums,
                    icon: const Icon(Icons.refresh, size: 20),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMuseumErrorState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Notice(_museumsError!),
              const SizedBox(height: 16),
              PrimaryButton(
                label: 'Thử lại',
                icon: Icons.refresh,
                onPressed: _loadMuseums,
              ),
              const SizedBox(height: 12),
              SecondaryButton(
                label: 'Đăng xuất',
                icon: Icons.logout,
                onPressed: AppServices.auth.logout,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoMuseumState() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Notice(
                'Tài khoản chưa được phân công vào bảo tàng nào. Hãy nhờ Admin gán bảo tàng trên cổng web rồi thử lại.',
              ),
              const SizedBox(height: 16),
              PrimaryButton(
                label: 'Tải lại danh sách bảo tàng',
                icon: Icons.refresh,
                onPressed: _loadMuseums,
              ),
              const SizedBox(height: 12),
              SecondaryButton(
                label: 'Đăng xuất',
                icon: Icons.logout,
                onPressed: AppServices.auth.logout,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScannerTab() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          children: [
            _buildCameraCard(),
            const SizedBox(height: 12),
            _buildManualLookupCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraCard() {
    final canToggleCamera = widget.enableCamera ?? !_isTestBinding;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Quét QR vé khách hàng',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
              if (canToggleCamera) ...[
                IconButton(
                  tooltip: _torchOn ? 'Tắt đèn pin' : 'Bật đèn pin',
                  onPressed: _cameraPaused ? null : _toggleTorch,
                  icon: Icon(
                    _torchOn ? Icons.flash_on : Icons.flash_off,
                    color: _torchOn
                        ? AppColors.mutedGold
                        : AppColors.darkBrown,
                  ),
                ),
                IconButton(
                  tooltip: _cameraPaused ? 'Mở camera' : 'Tạm dừng camera',
                  onPressed: () => setState(() => _cameraPaused = !_cameraPaused),
                  icon: Icon(
                    _cameraPaused ? Icons.videocam : Icons.videocam_off,
                    color: AppColors.deepBurgundy,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 168,
              width: double.infinity,
              child: _shouldRunCamera && _scannerController != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        MobileScanner(
                          controller: _scannerController,
                          onDetect: _onBarcodeDetected,
                          errorBuilder: (_, error) => _buildCameraPlaceholder(
                            'Chưa mở được camera. Hãy cấp quyền máy ảnh hoặc dán mã vé bên dưới.',
                          ),
                        ),
                        IgnorePointer(
                          child: Center(
                            child: Container(
                              width: 170,
                              height: 170,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  width: 2.2,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : _buildCameraPlaceholder(
                      _cameraPaused
                          ? 'Camera đang tạm dừng. Bấm biểu tượng máy quay ở trên để bật lại.'
                          : 'Đặt mã QR vé vào khung camera để kiểm tra tự động.',
                    ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Thao tác quét chỉ đọc thông tin vé, chưa trừ lượt cho đến khi bạn xác nhận.',
            style: AppTextStyles.caption,
          ),
          const SizedBox(height: 10),
          SecondaryButton(
            label: _pickingImage
                ? 'Đang đọc mã QR từ ảnh…'
                : 'Chọn ảnh QR từ thư viện',
            icon: Icons.photo_library_outlined,
            height: 44,
            onPressed:
                (_inspecting || _pickingImage) ? null : _scanFromGallery,
          ),
        ],
      ),
    );
  }

  Widget _buildCameraPlaceholder(String message) {
    return Container(
      color: const Color(0xFF1F1918),
      padding: const EdgeInsets.all(14),
      child: Center(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.qr_code_scanner_rounded,
                size: 36,
                color: Colors.white.withValues(alpha: 0.8),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: AppTextStyles.caption.copyWith(
                  color: Colors.white.withValues(alpha: 0.85),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildManualLookupCard() {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Nhập hoặc dán mã vé thủ công',
                  style: AppTextStyles.cardTitle,
                ),
              ),
              TextButton.icon(
                onPressed: _inspecting ? null : _pasteFromClipboard,
                icon: const Icon(Icons.content_paste, size: 18),
                label: const Text('Dán mã'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _codeController,
            enabled: !_inspecting,
            maxLines: 2,
            minLines: 1,
            textCapitalization: TextCapitalization.characters,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              letterSpacing: 0.4,
            ),
            decoration: InputDecoration(
              labelText: 'Mã vé 64 ký tự',
              hintText: 'Ví dụ: 457DCEB02ADFB8D1...',
              suffixIcon: _codeController.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Xóa mã',
                      onPressed: () {
                        _codeController.clear();
                        setState(() => _inlineError = null);
                      },
                      icon: const Icon(Icons.clear),
                    )
                  : null,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: _inspectRawCode,
          ),
          if (_inlineError != null) ...[
            const SizedBox(height: 12),
            Notice(_inlineError!),
          ],
          const SizedBox(height: 14),
          PrimaryButton(
            label: _inspecting ? 'Đang kiểm tra vé…' : 'Kiểm tra vé',
            icon: Icons.fact_check_outlined,
            onPressed: _inspecting
                ? null
                : () => _inspectRawCode(_codeController.text),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryAndAccountTab(VisitorUser? user) {
    final normalizedQuery = _historyQuery.trim().toLowerCase();
    final filteredLogs = normalizedQuery.isEmpty
        ? _logs
        : _logs.where((entry) {
            return entry.orderId.toLowerCase().contains(normalizedQuery) ||
                entry.code.toLowerCase().contains(normalizedQuery) ||
                entry.visitDate.toLowerCase().contains(normalizedQuery);
          }).toList();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: AppColors.deepBurgundy.withValues(
                          alpha: 0.12,
                        ),
                        child: const Icon(
                          Icons.badge_outlined,
                          color: AppColors.deepBurgundy,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.name ?? 'Nhân viên bảo tàng',
                              style: AppTextStyles.cardTitle,
                            ),
                            Text(
                              user?.email ?? '',
                              style: AppTextStyles.caption,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.softSand,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Bảo tàng phụ trách: ${_activeMuseum?.name ?? ''}',
                      style: AppTextStyles.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SecondaryButton(
                    label: 'Đăng xuất',
                    icon: Icons.logout,
                    onPressed: AppServices.auth.logout,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Lịch sử check-in trên máy (${_logs.length})',
                    style: AppTextStyles.sectionTitle,
                  ),
                ),
                if (_logs.isNotEmpty)
                  TextButton(
                    onPressed: _confirmClearLogs,
                    child: const Text('Xóa nhật ký'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_logs.isNotEmpty) ...[
              TextField(
                controller: _historyFilterController,
                decoration: const InputDecoration(
                  labelText: 'Tìm mã đơn hoặc mã vé',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => _historyQuery = value),
              ),
              const SizedBox(height: 12),
            ],
            if (filteredLogs.isEmpty)
              Panel(
                child: Text(
                  _logs.isEmpty
                      ? 'Chưa có lượt check-in nào được xác nhận trong ca trên thiết bị này.'
                      : 'Không tìm thấy lượt check-in phù hợp từ khóa.',
                  style: AppTextStyles.bodyMedium,
                ),
              )
            else
              ...filteredLogs.map((entry) => _buildHistoryEntryCard(entry)),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryEntryCard(StaffCheckInLogEntry entry) {
    final timeStr =
        '${entry.checkedInAt.hour.toString().padLeft(2, '0')}:'
        '${entry.checkedInAt.minute.toString().padLeft(2, '0')}:'
        '${entry.checkedInAt.second.toString().padLeft(2, '0')} · '
        '${entry.checkedInAt.day.toString().padLeft(2, '0')}/'
        '${entry.checkedInAt.month.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: Colors.green.shade300),
                    ),
                    child: Text(
                      '+${entry.checkedInQuantity} người vào',
                      style: TextStyle(
                        color: Colors.green.shade800,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  Text(timeStr, style: AppTextStyles.caption),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Còn lại: ${entry.remainingAfter} / ${entry.totalQuantity} lượt · Ngày vé: ${_formatVisitDate(entry.visitDate)}',
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Đơn: ${entry.shortOrderId} · Mã: ${entry.shortCode}',
              style: AppTextStyles.caption.copyWith(fontFamily: 'monospace'),
            ),
          ],
        ),
      ),
    );
  }
}

class _TicketCheckInSheet extends StatefulWidget {
  const _TicketCheckInSheet({
    required this.museum,
    required this.ticket,
    required this.inspectError,
    required this.checkInTicket,
    required this.onConfirmed,
  });

  final StaffMuseum museum;
  final AdmissionTicketInfo? ticket;
  final String? inspectError;
  final StaffTicketChecker checkInTicket;
  final Future<void> Function(AdmissionCheckInReceipt receipt) onConfirmed;

  @override
  State<_TicketCheckInSheet> createState() => _TicketCheckInSheetState();
}

class _TicketCheckInSheetState extends State<_TicketCheckInSheet> {
  late int _quantity =
      widget.ticket != null && widget.ticket!.remaining > 0
      ? widget.ticket!.remaining
      : 1;
  String _operationId = StaffAdmissionService.newOperationId();
  bool _submitting = false;
  String? _submitError;
  AdmissionCheckInReceipt? _receipt;

  void _setQuantity(int value) {
    final ticket = widget.ticket;
    if (ticket == null || ticket.remaining < 1) return;
    final clamped = value.clamp(1, ticket.remaining);
    if (clamped == _quantity) return;
    setState(() {
      _quantity = clamped;
      // Backend enforces matching Quantity per OperationId; changing quantity
      // requires a fresh OperationId while retrying the same quantity keeps it.
      _operationId = StaffAdmissionService.newOperationId();
      _submitError = null;
    });
  }

  Future<void> _confirmCheckIn() async {
    final ticket = widget.ticket;
    if (ticket == null || _submitting) return;
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final receipt = await widget.checkInTicket(
        museumId: widget.museum.id,
        code: ticket.code,
        quantity: _quantity,
        operationId: _operationId,
      );
      await widget.onConfirmed(receipt);
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _receipt = receipt;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = BackendApi.formatErrorMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.9;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
          child: SingleChildScrollView(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Kết quả kiểm tra vé',
                          style: AppTextStyles.sectionTitle,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed:
                            _submitting ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (widget.inspectError != null)
                    _buildInspectErrorBody(widget.inspectError!)
                  else if (_receipt != null)
                    _buildReceiptBody(_receipt!)
                  else if (widget.ticket != null)
                    _buildTicketBody(widget.ticket!),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }

  Widget _buildInspectErrorBody(String error) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StatusBanner(
          color: Colors.red.shade700,
          backgroundColor: Colors.red.shade50,
          icon: Icons.cancel_rounded,
          title: 'VÉ KHÔNG HỢP LỆ',
          subtitle: error,
        ),
        const SizedBox(height: 18),
        PrimaryButton(
          label: 'Quét vé khác',
          icon: Icons.qr_code_scanner,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }

  Widget _buildReceiptBody(AdmissionCheckInReceipt receipt) {
    final checkedTime =
        '${receipt.checkedInAt.hour.toString().padLeft(2, '0')}:'
        '${receipt.checkedInAt.minute.toString().padLeft(2, '0')}:'
        '${receipt.checkedInAt.second.toString().padLeft(2, '0')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _StatusBanner(
          color: Colors.green.shade800,
          backgroundColor: Colors.green.shade50,
          icon: Icons.check_circle_rounded,
          title: 'ĐÃ XÁC NHẬN ${receipt.quantity} NGƯỜI VÀO CỔNG',
          subtitle:
              'Ghi nhận lúc $checkedTime tại ${widget.museum.name}',
        ),
        const SizedBox(height: 14),
        _buildTicketMetricsCard(receipt.ticket),
        const SizedBox(height: 18),
        PrimaryButton(
          label: 'Quét vé tiếp theo',
          icon: Icons.qr_code_scanner,
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }

  Widget _buildTicketBody(AdmissionTicketInfo ticket) {
    final canEnter = ticket.canCheckIn && ticket.remaining > 0;
    final exhausted = ticket.remaining <= 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (canEnter)
          _StatusBanner(
            color: Colors.green.shade800,
            backgroundColor: Colors.green.shade50,
            icon: Icons.verified_rounded,
            title: 'HỢP LỆ VÀO CỔNG',
            subtitle: 'Vé đã thanh toán và đúng ngày tham quan hôm nay.',
          )
        else if (exhausted)
          _StatusBanner(
            color: Colors.amber.shade900,
            backgroundColor: Colors.amber.shade50,
            icon: Icons.block_rounded,
            title: 'VÉ ĐÃ HẾT LƯỢT VÀO CỔNG',
            subtitle:
                'Toàn bộ ${ticket.quantity} lượt của vé này đã check-in trước đó.',
          )
        else
          _StatusBanner(
            color: Colors.red.shade700,
            backgroundColor: Colors.red.shade50,
            icon: Icons.event_busy_rounded,
            title: 'CHƯA THỂ CHECK-IN',
            subtitle:
                'Vé chỉ dùng đúng ngày tham quan (${_formatVisitDate(ticket.visitDate)}), đã thanh toán và chưa hủy.',
          ),
        const SizedBox(height: 14),
        _buildTicketMetricsCard(ticket),
        if (canEnter) ...[
          const SizedBox(height: 16),
          Text(
            'Số người thực tế vào cổng',
            style: AppTextStyles.cardTitle,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton.outlined(
                tooltip: 'Giảm 1 người',
                onPressed: _submitting || _quantity <= 1
                    ? null
                    : () => _setQuantity(_quantity - 1),
                icon: const Icon(Icons.remove),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '$_quantity người',
                      style: AppTextStyles.sectionTitle.copyWith(
                        color: AppColors.deepBurgundy,
                      ),
                    ),
                    Text(
                      'Tối đa ${ticket.remaining} lượt còn lại',
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              IconButton.outlined(
                tooltip: 'Tăng 1 người',
                onPressed: _submitting || _quantity >= ticket.remaining
                    ? null
                    : () => _setQuantity(_quantity + 1),
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          if (ticket.remaining > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('1 người'),
                  selected: _quantity == 1,
                  onSelected: _submitting ? null : (_) => _setQuantity(1),
                ),
                ChoiceChip(
                  label: Text('Đủ nhóm (${ticket.remaining})'),
                  selected: _quantity == ticket.remaining,
                  onSelected: _submitting
                      ? null
                      : (_) => _setQuantity(ticket.remaining),
                ),
              ],
            ),
          ],
          if (_submitError != null) ...[
            const SizedBox(height: 12),
            Notice(_submitError!),
          ],
          const SizedBox(height: 16),
          PrimaryButton(
            label: _submitting
                ? 'Đang xác nhận check-in…'
                : 'Xác nhận $_quantity người vào cổng',
            icon: Icons.how_to_reg,
            onPressed: _submitting ? null : _confirmCheckIn,
          ),
          const SizedBox(height: 10),
          SecondaryButton(
            label: 'Đóng, chưa trừ lượt',
            onPressed: _submitting ? null : () => Navigator.pop(context),
          ),
        ] else ...[
          const SizedBox(height: 18),
          PrimaryButton(
            label: 'Quét vé khác',
            icon: Icons.qr_code_scanner,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ],
    );
  }

  Widget _buildTicketMetricsCard(AdmissionTicketInfo ticket) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.antiqueIvory,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _MetricBox(
                  label: 'ĐÃ VÀO',
                  value: '${ticket.used} / ${ticket.quantity}',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricBox(
                  label: 'CÒN LẠI',
                  value: '${ticket.remaining} lượt',
                  highlight: ticket.remaining > 0,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Text(
            'Ngày tham quan: ${_formatVisitDate(ticket.visitDate)}',
            style: AppTextStyles.bodyMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Mã đơn: ${ticket.shortOrderId}',
            style: AppTextStyles.caption.copyWith(fontFamily: 'monospace'),
          ),
          const SizedBox(height: 2),
          Text(
            'Mã vé: ${ticket.shortCode}',
            style: AppTextStyles.caption.copyWith(fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.color,
    required this.backgroundColor,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final Color color;
  final Color backgroundColor;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: AppTextStyles.bodyMedium.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricBox extends StatelessWidget {
  const _MetricBox({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlight
              ? AppColors.deepBurgundy.withValues(alpha: 0.35)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: AppTextStyles.cardTitle.copyWith(
              color: highlight ? AppColors.deepBurgundy : AppColors.darkBrown,
            ),
          ),
        ],
      ),
    );
  }
}
