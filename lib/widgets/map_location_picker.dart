import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/models.dart';
import '../theme.dart';
import 'digos_vector_map.dart';
import 'map_places.dart';

/// What the location picker returns: the map-frame point and the barangay
/// detected under it (null when the tap fell outside every barangay).
class MapLocation {
  const MapLocation(this.point, this.barangay);

  final LatLng point;
  final String? barangay;
}

/// Tap-to-pin venue picker.
///
/// The proposer taps anywhere on the Digos map; the pin lands exactly there and
/// the barangay under it is detected from the same polygons the rest of the app
/// uses. The chosen point is returned in the map frame and converted back to
/// OSM coordinates by the caller, so the drive's marker round-trips.
class MapLocationPicker extends StatefulWidget {
  const MapLocationPicker({
    super.key,
    this.initial,
    this.facility = false,
    this.review,
    this.canReview = false,
  });
  final FacilityRequest? review;
  final bool canReview;
  final bool facility;

  final LatLng? initial;

  @override
  State<MapLocationPicker> createState() => _MapLocationPickerState();
}

class _MapLocationPickerState extends State<MapLocationPicker> {
  final MapController _controller = MapController();
  late LatLng? _pin = widget.initial;
  String? _barangay;

  @override
  void initState() {
    super.initState();
    // Resolve the barangay for an already-chosen pin so the footer is correct
    // on open.
    final initial = widget.initial;
    if (initial != null) _barangay = DigosVectorMap.barangayAt(initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final review = widget.review;
    final height = MediaQuery.sizeOf(context).height;
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      title: Text(
        review?.name ??
            (widget.facility ? 'Pin the facility' : 'Pin the drive venue'),
      ),
      content: SizedBox(
        width: 620,
        height: (height - 224).clamp(250.0, 460.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              review != null
                  ? '${review.kind == 'clinic' ? 'Clinic' : 'Hospital'} · ${review.note}'
                  : widget.facility
                  ? 'Tap the facility location inside Digos City.'
                  : 'Tap the exact spot. The barangay is detected from where you '
                        'pin, then filled into the form.',
              style: TextStyle(fontSize: 13.5, color: context.textMuted),
            ),
            const SizedBox(height: TabangSpace.sm),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(TabangRadius.sm),
                child: DigosVectorMap(
                  controller: _controller,
                  facilities: publishedFacilityPins(),
                  donorCounts: const {},
                  drives: const [],
                  selectedBarangay: null,
                  mapDark: context.isDark,
                  venuePin: _pin,
                  onSelectBarangay: (_) {},
                  onDriveTap: (_) {},
                  onFacilityTap: (_) {},
                  onMapTap: review != null
                      ? null
                      : (point, barangay) => setState(() {
                          _pin = point;
                          _barangay = barangay;
                        }),
                ),
              ),
            ),
            const SizedBox(height: TabangSpace.sm),
            Row(
              children: [
                Icon(
                  Icons.place_outlined,
                  size: 17,
                  color: _pin == null
                      ? context.textMuted
                      : TabangColors.crimson,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _pin == null
                        ? 'No location pinned yet.'
                        : _barangay == null
                        ? 'Pinned — that point is outside a barangay.'
                        : 'Pinned in $_barangay.',
                    style: TextStyle(fontSize: 13.5, color: context.textColor),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(review == null ? 'Cancel' : 'Close'),
        ),
        if (review != null && widget.canReview) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Reject'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Approve'),
          ),
        ],
        if (review == null)
          FilledButton(
            onPressed: _pin == null || (widget.facility && _barangay == null)
                ? null
                : () => Navigator.pop(context, MapLocation(_pin!, _barangay)),
            child: const Text('Use this location'),
          ),
      ],
    );
  }
}
