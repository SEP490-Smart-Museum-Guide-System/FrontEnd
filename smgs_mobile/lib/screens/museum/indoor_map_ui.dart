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

class MapBarAction extends StatelessWidget {
  const MapBarAction({
    super.key,
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active,
    this.dropdown = false,
    this.iconsOnly = false,
  });

  final String label, tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final bool? active;
  final bool dropdown, iconsOnly;

  @override
  Widget build(BuildContext context) {
    final selected = active == true;
    final color = selected ? Colors.white : mapInk;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        toggled: active,
        button: onTap != null,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 46),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: ShapeDecoration(
                color: selected ? mapInk : Colors.white,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: selected ? mapInk : const Color(0xffdfc6aa),
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 18, color: color),
                  if (!iconsOnly) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: selected ? Colors.white : AppColors.darkBrown,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  if (dropdown) Icon(Icons.expand_more, size: 18, color: color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MapFloorStrip extends StatefulWidget {
  const MapFloorStrip({
    super.key,
    required this.floors,
    required this.currentId,
    required this.en,
    required this.onSelect,
  });
  final List<Map> floors;
  final dynamic currentId;
  final bool en;
  final ValueChanged<dynamic> onSelect;
  @override
  State<MapFloorStrip> createState() => _MapFloorStripState();
}

class _MapFloorStripState extends State<MapFloorStrip> {
  final _current = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selected = _current.currentContext;
      if (selected != null) Scrollable.ensureVisible(selected, alignment: .5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.floors.firstWhere(
      (row) => row['id'] == widget.currentId,
    );
    final label = widget.en ? 'Floor' : 'Tầng';
    final name = active['floorName'] as String?;
    return Row(
      children: [
        const SizedBox(width: 4),
        const Icon(Icons.layers_outlined, color: AppColors.darkBrown, size: 18),
        const SizedBox(width: 5),
        Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelLarge?.copyWith(color: AppColors.darkBrown),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: const Color(0xfff1ebe2),
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(
                  children: [
                    for (final row in widget.floors) _floorButton(row),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (name != null && name.isNotEmpty && active['levelNo'] != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: Padding(
              padding: const EdgeInsets.only(left: 8, right: 4),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
      ],
    );
  }

  Widget _floorButton(Map row) {
    final selected = row['id'] == widget.currentId;
    final caption = (row['levelNo'] ?? row['floorName'] ?? row['name'])
        .toString();
    return Semantics(
      key: selected ? _current : null,
      selected: selected,
      child: Tooltip(
        message: row['floorName'] ?? row['name'] ?? caption,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(38, 38),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            backgroundColor: selected ? mapInk : Colors.transparent,
            foregroundColor: selected ? Colors.white : const Color(0xff6c625d),
            shape: const StadiumBorder(),
          ),
          onPressed: () => widget.onSelect(row['id']),
          child: Text(caption),
        ),
      ),
    );
  }
}
