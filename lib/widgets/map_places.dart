import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:latlong2/latlong.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'card_actions.dart';
import 'common.dart';
import 'digos_vector_map.dart';
import 'illustrations.dart';
import 'layout.dart';

List<DigosFacilityPin> publishedFacilityPins() => [
  ...digosFacilityPins,
  for (final item in TabangRepository.instance.approvedFacilities)
    DigosFacilityPin(
      name: item.name,
      kind: item.kind,
      note: item.note,
      point: LatLng(item.lat, item.lng),
    ),
];

bool matchesDriveArea(BloodDrive drive, String? area) =>
    area == null ||
    (DigosBarangays.canonical(drive.barangay) ?? drive.barangay) ==
        (DigosBarangays.canonical(area) ?? area);

/// Both directories use the same order. Only the starting tab differs.
class MapDirectoryHeader extends StatelessWidget {
  const MapDirectoryHeader({
    super.key,
    required this.heading,
    required this.count,
    required this.tab,
    required this.onTab,
    required this.onSearch,
    required this.onClear,
    this.staff = false,
    this.onManage,
    this.manageTooltip = 'Manage facilities',
    this.manageKey = 'manageMapFacilities',
  });
  final String heading;
  final int count, tab;
  final String manageTooltip, manageKey;
  final ValueChanged<int> onTab;
  final ValueChanged<String> onSearch;
  final VoidCallback? onClear, onManage;
  final bool staff;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A tool appearing on the right must not move the title or the tabs.
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        heading,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.15,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    CountBadge(
                      count,
                      semanticLabel:
                          '$count result${count == 1 ? '' : 's'} for ${heading.toLowerCase()}',
                    ),
                  ],
                ),
              ),
              if (onManage != null)
                IconButton(
                  key: ValueKey(manageKey),
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(40),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  tooltip: manageTooltip,
                  onPressed: onManage,
                  icon: const Icon(Icons.edit_location_alt_outlined, size: 20),
                ),
              if (onClear != null)
                TextButton.icon(
                  key: ValueKey(
                    staff
                        ? 'clearOperationsBarangayFilter'
                        : 'clearDonorBarangayFilter',
                  ),
                  onPressed: onClear,
                  icon: const Icon(Icons.close_rounded, size: 15),
                  label: const Text('Clear'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.textMuted,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 36),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SegmentedButton<int>(
          key: const ValueKey('mapDirectoryTabs'),
          segments: [
            for (final item in const [
              'Donors',
              'Facilities',
              'Drives',
              'Requests',
            ].indexed)
              ButtonSegment(
                value: item.$1,
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(item.$2, softWrap: false),
                ),
              ),
          ],
          selected: {tab},
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 6),
            ),
            textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13)),
          ),
          onSelectionChanged: (values) => onTab(values.first),
        ),
        if (tab == 0 || tab == 3) ...[
          const SizedBox(height: TabangSpace.sm),
          TextField(
            key: ValueKey('mapSearch-$tab'),
            onChanged: onSearch,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: tab == 3
                  ? 'Search request # or barangay'
                  : staff
                  ? 'Search donor or barangay'
                  : 'Search donor # or barangay',
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 17),
            ),
          ),
        ],
      ],
    ),
  );
}

void showMapFacility(
  BuildContext context,
  DigosFacilityPin pin, {
  VoidCallback? onChapter,
  String chapterAction = 'Open Blood Bank',
}) {
  final isChapter = pin.kind == 'chapter';
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(TabangRadius.lg),
      ),
    ),
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: context.pagePadding,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isChapter ? Icons.bloodtype : Icons.local_hospital,
                  size: 22,
                  color: isChapter ? TabangColors.crimson : TabangColors.info,
                ),
                const SizedBox(width: TabangSpace.sm),
                Expanded(
                  child: Text(
                    pin.name,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: context.textColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              pin.note,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: context.textMuted,
              ),
            ),
            const SizedBox(height: TabangSpace.md),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('Close'),
                  ),
                ),
                if (isChapter && onChapter != null) ...[
                  const SizedBox(width: TabangSpace.md),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        onChapter();
                      },
                      icon: const Icon(Icons.inventory_2_outlined, size: 17),
                      label: Text(chapterAction),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class FacilityMapCard extends StatelessWidget {
  const FacilityMapCard({
    super.key,
    required this.pin,
    required this.selected,
    required this.onTap,
  });
  final DigosFacilityPin pin;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final isChapter = pin.kind == 'chapter';
    return SurfaceCard(
      highlighted: selected,
      padding: const EdgeInsets.all(TabangSpace.md),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isChapter ? Icons.bloodtype : Icons.local_hospital,
            size: 20,
            color: isChapter ? TabangColors.crimson : TabangColors.info,
          ),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pin.name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                if (selected) ...[
                  const SizedBox(height: 6),
                  const StatusPill(
                    'Selected on map',
                    tone: Tone.brand,
                    icon: Icons.push_pin_outlined,
                    dense: true,
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  pin.note,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: context.textMuted,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            selected ? Icons.my_location : Icons.near_me_outlined,
            size: 17,
            color: selected ? TabangColors.crimson : context.textMuted,
          ),
        ],
      ),
    );
  }
}

class MapFacilities extends StatelessWidget {
  const MapFacilities({
    super.key,
    required this.pins,
    required this.highlight,
    required this.focusKey,
    required this.onTap,
  });
  final List<DigosFacilityPin> pins;
  final String? highlight;
  final GlobalKey focusKey;
  final ValueChanged<DigosFacilityPin> onTap;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: const ValueKey('mapFacilityList'),
    padding: const EdgeInsets.all(TabangSpace.md),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final pin in pins) ...[
          if (pin != pins.first) const SizedBox(height: TabangSpace.sm),
          FacilityMapCard(
            key: pin.name == highlight ? focusKey : ValueKey(pin.name),
            pin: pin,
            selected: pin.name == highlight,
            onTap: () => onTap(pin),
          ),
        ],
      ],
    ),
  );
}

class MapDrives extends StatelessWidget {
  const MapDrives({
    super.key,
    required this.drives,
    required this.highlight,
    required this.focusKey,
    required this.onDetails,
    required this.onShow,
    this.secondary,
  });
  final List<BloodDrive> drives;
  final String? highlight;
  final GlobalKey focusKey;
  final ValueChanged<BloodDrive> onDetails, onShow;
  final CardActionButton? secondary;
  @override
  Widget build(BuildContext context) {
    if (drives.isEmpty) {
      return const EmptyState(
        art: TabangArt.inventory,
        title: 'No drives scheduled',
        message: 'The chapter publishes the next drive here once confirmed.',
      );
    }

    return ListView.separated(
      key: const ValueKey('mapDriveList'),
      padding: const EdgeInsets.all(TabangSpace.md),
      // Mount the target even if it is below the fold on a phone.
      scrollCacheExtent: highlight == null
          ? null
          : ScrollCacheExtent.pixels(drives.length * 400.0),
      itemCount: drives.length,
      separatorBuilder: (_, _) => const SizedBox(height: TabangSpace.sm),
      itemBuilder: (context, i) => _card(context, drives[i]),
    );
  }

  Widget _card(BuildContext context, BloodDrive drive) {
    final attending = TabangRepository.instance.driveInterestCount(drive.id);
    final selected = drive.id == highlight;
    return SurfaceCard(
      key: selected ? focusKey : ValueKey(drive.id),
      highlighted: selected,
      padding: const EdgeInsets.all(TabangSpace.md),
      // The card itself opens the drive; the old Details button duplicated
      // that target and crowded the action row.
      onTap: () => onDetails(drive),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.event_outlined,
                size: 18,
                color: TabangColors.crimson,
              ),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Text(
                  drive.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              StatusPill(
                drive.isLive ? drive.status : drive.approval.label,
                tone: drive.status == 'Ongoing' ? Tone.success : Tone.info,
                dense: true,
              ),
            ],
          ),
          if (selected) ...[
            const SizedBox(height: 6),
            const StatusPill(
              'Selected on map',
              tone: Tone.brand,
              icon: Icons.push_pin_outlined,
              dense: true,
            ),
          ],
          const SizedBox(height: 4),
          Text(
            '${drive.venue} · ${formatDateTime(drive.startsAt)}',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            '${drive.barangay} · $attending donor'
            '${attending == 1 ? '' : 's'} on the chapter list',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
          const SizedBox(height: TabangSpace.sm),
          CardActionBar(
            actions: [
              CardActionButton(
                // Also picks this drive out on the map and centres its pin.
                onPressed: () => onShow(drive),
                icon: Icons.place_outlined,
                label: 'Show on map',
              ),
              if (secondary != null) secondary!,
            ],
          ),
        ],
      ),
    );
  }
}
