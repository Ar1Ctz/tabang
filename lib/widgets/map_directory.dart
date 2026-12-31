import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';
import 'digos_map_pane.dart';
import 'digos_vector_map.dart';

/// One snapshot for the chips, city-wide heat and area-scoped directory.
/// Search belongs to the list only; it must not hide other zones or types.
class MapDirectory {
  MapDirectory({
    required TabangRepository repo,
    required AppUser viewer,
    required this.type,
    required this.area,
    required this.donorLayer,
    required String query,
    bool staff = false,
  }) {
    staff = staff && viewer.role.isAdminSide;
    final q = query.trim().toLowerCase();
    final activeRequests = staff
        ? repo.staffRequestQueue.where((r) => r.canBeRejected)
        : repo.communityRequests;
    for (final r in activeRequests) {
      if (!_include(r.barangay, r.bloodType, donor: false)) continue;
      if (q.isEmpty ||
          r.id.toLowerCase().contains(q) ||
          r.patientAlias.toLowerCase().contains(q) ||
          (staff && (r.patientName?.toLowerCase().contains(q) ?? false)) ||
          r.hospital.toLowerCase().contains(q) ||
          r.barangay.toLowerCase().contains(q) ||
          r.bloodType.label.toLowerCase().contains(q)) {
        requests.add(r);
      }
    }
    for (final d in repo.findDonors()) {
      if (d.id == viewer.id ||
          !_include(d.barangay, d.bloodType, donor: true)) {
        continue;
      }
      if (q.isEmpty ||
          d.mapHandle.toLowerCase().contains(q) ||
          (d.shareBarangay && d.barangay.toLowerCase().contains(q)) ||
          (d.bloodType?.label.toLowerCase().contains(q) ?? false)) {
        donors.add(d);
      }
    }
  }

  final BloodType? type;
  final String? area;
  final bool donorLayer;
  final donors = <AppUser>[];
  final requests = <BloodRequest>[];
  final donorCounts = <String, int>{};
  final requestCounts = <String, int>{};
  final _available = <BloodType?>{};

  bool _include(String zone, BloodType? blood, {required bool donor}) {
    final here = area == null || area == zone;
    // Alternatives are independent of the current choice, including ALL.
    if (here && donor == donorLayer) {
      _available
        ..add(null)
        ..add(blood);
    }
    if (type != null && type != blood) return false;
    final counts = donor ? donorCounts : requestCounts;
    counts[zone] = (counts[zone] ?? 0) + 1;
    return here;
  }

  String? get summary {
    if (area == null) return null;
    final count = (donorLayer ? donorCounts : requestCounts)[area] ?? 0;
    final noun = donorLayer ? 'donor' : 'request';
    return '$count $noun${count == 1 ? '' : 's'}';
  }

  List<Widget> chips(
    BuildContext context,
    ValueChanged<BloodType?> onChanged,
  ) => [
    for (final option in <BloodType?>[null, ...BloodType.values])
      _typeChip(context, option, onChanged),
  ];

  Widget _typeChip(
    BuildContext context,
    BloodType? type,
    ValueChanged<BloodType?> onChanged,
  ) {
    final selected = this.type == type;
    final hasMatches = _available.contains(type);
    final label = type?.label ?? 'ALL';
    final dark = context.isDark;
    final fill = donorLayer
        ? (dark ? TabangColors.donorRedOnDark : TabangColors.donorRed)
        : (dark
              ? TabangColors.requestOrangeOnDark
              : TabangColors.requestOrange);
    final onFill = donorLayer
        ? (dark ? TabangColors.donorRedInk : Colors.white)
        : (dark ? TabangColors.requestOrangeInk : Colors.white);
    final emptyFill = Color.lerp(fill, context.textMuted, dark ? 0.52 : 0.46)!;
    final chipFill = selected
        ? (hasMatches ? fill : emptyFill)
        : (hasMatches ? context.surface : context.surfaceAlt);
    final chipInk = selected
        ? (hasMatches ? onFill : onFill.withValues(alpha: 0.9))
        : (hasMatches
              ? context.textColor
              : context.textMuted.withValues(alpha: 0.72));
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: selected,
        label: hasMatches ? label : '$label, no matches in this area',
        child: InkWell(
          key: ValueKey('mapTypeChip-${type?.name ?? 'all'}'),
          borderRadius: BorderRadius.circular(TabangRadius.pill),
          onTap: () => onChanged(type),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: chipFill,
              borderRadius: BorderRadius.circular(TabangRadius.pill),
              border: Border.all(
                color: selected
                    ? chipFill
                    : (hasMatches
                          ? context.border
                          : context.border.withValues(alpha: dark ? 0.75 : 1)),
                width: selected ? 1.4 : 1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: chipFill.withValues(
                          alpha: hasMatches ? 0.32 : 0.14,
                        ),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  Icon(Icons.check_rounded, size: 13, color: chipInk),
                  const SizedBox(width: 2),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    color: chipInk,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget legend({
    required bool compact,
    required bool mapDark,
    required String keyPrefix,
    required ValueChanged<bool> onLayerChanged,
    required Widget footer,
  }) {
    final donor = donorLayer;
    final typeLabel = type?.label;
    final filtered = typeLabel != null;
    return DigosLegendPanel(
      title: compact
          ? ''
          : (donor
                ? (filtered ? '$typeLabel DONOR DENSITY' : 'DONOR DENSITY')
                : (filtered ? '$typeLabel REQUEST HEAT' : 'REQUEST HEAT')),
      compact: compact,
      header: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final isDonor in [true, false])
            HeatLayerToggle(
              key: ValueKey(
                '$keyPrefix${isDonor ? 'HeatDonors' : 'HeatRequests'}',
              ),
              donor: isDonor,
              selected: donor == isDonor,
              compact: compact,
              onTap: () => onLayerChanged(isDonor),
            ),
        ],
      ),
      entries: donor
          ? [
              DigosLegendEntry(
                color: filtered
                    ? Colors.transparent
                    : digosHeatColor(0, dark: mapDark),
                label: compact
                    ? '0'
                    : (filtered
                          ? 'No $typeLabel donors'
                          : 'No available donors'),
              ),
              DigosLegendEntry(
                color: digosHeatColor(1, dark: mapDark),
                label: compact ? '1–2' : '1–2 donors',
              ),
              DigosLegendEntry(
                color: digosHeatColor(4, dark: mapDark),
                label: compact ? '3–5' : '3–5 donors',
              ),
              DigosLegendEntry(
                color: digosHeatColor(7, dark: mapDark),
                label: compact ? '6+' : '6+ donors',
              ),
            ]
          : [
              DigosLegendEntry(
                color: filtered
                    ? Colors.transparent
                    : digosRequestColor(0, dark: mapDark),
                label: compact
                    ? '0'
                    : (filtered ? 'No $typeLabel requests' : 'None open'),
              ),
              DigosLegendEntry(
                color: digosRequestColor(1, dark: mapDark),
                label: compact ? '1' : '1 request',
              ),
              DigosLegendEntry(
                color: digosRequestColor(3, dark: mapDark),
                label: compact ? '2–3' : '2–3 requests',
              ),
              DigosLegendEntry(
                color: digosRequestColor(6, dark: mapDark),
                label: compact ? '4+' : '4+ requests',
              ),
            ],
      footer: footer,
    );
  }
}
