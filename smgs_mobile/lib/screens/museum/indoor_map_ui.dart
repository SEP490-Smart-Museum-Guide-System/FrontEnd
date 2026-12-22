import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

const mapInk = AppColors.deepBurgundy;
const mapPaper = Color(0xfffaf6f0);
const mapRule = Color(0xffe9dfd4);
const mapGreen = Color(0xff17634f);
const mapAmber = Color(0xff874509);

class MapSheetTitle extends StatelessWidget {
  const MapSheetTitle(this.title, {super.key, this.note});
  final String title;
  final String? note;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontSize: 20,
            height: 1.25,
            fontWeight: FontWeight.w600,
            color: AppColors.darkBrown,
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
              note!,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: const Color(0xff655950)),
            ),
          ),
      ],
    ),
  );
}

class MapNumber extends StatelessWidget {
  const MapNumber(
    this.number, {
    super.key,
    this.active = false,
    this.done = false,
    this.closed = false,
  });
  final int? number;
  final bool active, done, closed;
  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: closed
          ? const Color(0xffffedcf)
          : done
          ? mapGreen
          : active
          ? mapInk
          : mapPaper,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.all(4),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        number?.toString() ?? '–',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: closed
              ? mapAmber
              : active || done
              ? Colors.white
              : mapInk,
        ),
      ),
    ),
  );
}

Future<T?> mapSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheet).height * .76,
            ),
            child: builder(sheet),
          ),
        ),
      ),
    );

class MapTools extends StatelessWidget {
  const MapTools({
    super.key,
    required this.en,
    required this.secondary,
    required this.zoom,
    required this.fit,
    required this.locate,
    required this.scan,
  });
  final bool en, secondary;
  final ValueChanged<double> zoom;
  final VoidCallback fit, locate, scan;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: en ? 'Zoom out' : 'Thu nhỏ',
        onPressed: () => zoom(1 / 1.35),
        icon: const Icon(Icons.remove),
      ),
      IconButton(
        tooltip: en ? 'Zoom in' : 'Phóng to',
        onPressed: () => zoom(1.35),
        icon: const Icon(Icons.add),
      ),
      IconButton(
        tooltip: en ? 'Fit map' : 'Căn giữa vừa khung hình',
        onPressed: fit,
        icon: const Icon(Icons.fit_screen_outlined),
      ),
      IconButton(
        tooltip: en ? 'My location' : 'Về vị trí của bạn',
        onPressed: locate,
        icon: const Icon(Icons.my_location),
      ),
      Expanded(
        child: Tooltip(
          message: en
              ? 'Scan QR to locate yourself'
              : 'Quét QR xác định vị trí đang đứng',
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: secondary ? mapPaper : mapInk,
              foregroundColor: secondary ? mapInk : Colors.white,
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.qr_code_scanner, size: 20),
            label: Text(
              en ? 'Scan QR' : 'Quét QR',
              textAlign: TextAlign.center,
            ),
            onPressed: scan,
          ),
        ),
      ),
    ],
  );
}
