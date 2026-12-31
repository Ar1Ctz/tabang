import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/map_places.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/eligibility.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/card_actions.dart';
import '../../widgets/common.dart';
import '../../widgets/digos_map_pane.dart';
import '../../widgets/digos_vector_map.dart';
import '../../widgets/donor_list_card.dart';
import '../../widgets/illustrations.dart';
import '../../widgets/layout.dart';
import '../../widgets/map_directory.dart';
import '../../widgets/map_split_handle.dart';
import '../../widgets/request_list_card.dart';

/// How the map and donor directory share a screen.
///
/// The draggable divider between them snaps between three states: [mapOnly]
/// (the list steps aside and its restore bubble appears), [half] (the default
/// 50/50 split) and [hidden] (the map steps aside and the directory fills the
/// page).
enum _DonorMapMode { mapOnly, half, hidden }

enum _DonorAction { map, message }

/// Find Donor: Digos City vector map plus the donor directory.
///
/// The map itself is the standalone `digos_barangay_map` implementation
/// ([DigosVectorMap]): OpenStreetMap tiles behind an inverse city mask, with
/// the barangay topology from `lib/core/digos_geodata.dart`. TABANG layers —
/// donor-density fills, selection, drive pins and labels — are drawn locally,
/// so the map still reads offline. The palette was re-coloured from the
/// project's green/teal scheme to the app's crimson, maroon and gold set.
///
/// Tapping a barangay filters the donor list; tapping a drive pin opens that
/// barangay's drives.
class FindDonorPage extends StatefulWidget {
  const FindDonorPage({
    super.key,
    required this.user,
    this.onOpenRequests,
    this.onOpenChat,
    this.onOpenDiscover,
    this.onOpenBloodBank,
    this.focusDriveId,
    this.focusDriveToken = 0,
    this.focusFacilityName,
    this.focusFacilityToken = 0,
  });

  /// Jumps to Discover, where the drive cards and the visit planner live.
  final VoidCallback? onOpenDiscover;

  /// Jumps to the Blood Bank tab; used by the PRC chapter pin.
  final VoidCallback? onOpenBloodBank;

  final AppUser user;

  /// Shell-level navigation hooks. The map never pushes another shell page
  /// directly, so the bottom bar and rail keep their active destination in
  /// sync. The request id is optional: the request card passes one so the
  /// Requests tab can scroll to it; the donor and drive cards pass null.
  final ValueChanged<String?>? onOpenRequests;
  final VoidCallback? onOpenChat;

  /// When set, the map opens on its Drives tab with this drive selected: its
  /// card is highlighted and scrolled into view and its pin is drawn larger,
  /// ringed and on top. Used by "Map view" in a drive's details on Home.
  final String? focusDriveId;

  /// Bumped by the shell on every hand-off, so picking the same drive again
  /// re-applies the focus.
  final int focusDriveToken;

  /// When set, the map opens on its Facilities tab with this pin selected: its
  /// card is highlighted and scrolled into view and its pin is drawn larger,
  /// ringed and on top. Used by "Map view" on the Blood Bank chapter card.
  final String? focusFacilityName;

  /// Bumped by the shell on every hand-off, so opening the chapter again
  /// re-applies the selection after it was cleared.
  final int focusFacilityToken;

  @override
  State<FindDonorPage> createState() => _FindDonorPageState();
}

class _FindDonorPageState extends State<FindDonorPage> {
  final TabangRepository _repo = TabangRepository.instance;

  /// Drives the map camera; the page owns it so its buttons can zoom and
  /// re-frame the city.
  final MapController _mapController = MapController();

  BloodType? _bloodType;
  String? _selectedBarangay;
  String _query = '';
  _DonorMapMode _mapMode = _DonorMapMode.half;

  /// Fraction of the phone's body height given to the map (0–1). The draggable
  /// divider updates it live; on release it snaps to 0, 0.52 or 1.
  double _mapFraction = 0.52;

  /// Width of the desktop donor panel. Dragging the vertical divider left
  /// shrinks it to zero (map only), showing the same restore bubble.
  double _panelWidth = _widePanelWidth;
  bool _draggingSplit = false;

  /// The map style follows the app's effective theme, so it darkens with the
  /// system as soon as the theme does. The style button sets a per-visit
  /// override; without one, [didChangeDependencies] re-syncs on every theme
  /// change.
  bool _mapDark = false;
  bool? _mapDarkOverride;

  /// Community users can switch the heat ramp between the donor-density view
  /// (the default, and Find Donor's original behaviour) and the amber
  /// request-workload view the staff Operations map opens on. The legend switch
  /// drives both this flag and the map fill.
  bool _showDonorDensity = true;

  /// Panel tab: 0 donors, 1 facilities, 2 drives, 3 open requests.
  int _paneTab = 0;

  /// The facilities tab's index in the panel switch.
  static const int _facilitiesTab = 1;

  /// The drives tab's index in the panel switch.
  static const int _drivesTab = 2;

  /// The read-only open-request list, the community counterpart of the staff
  /// queue.
  static const int _requestsTab = 3;

  /// Drive currently selected on the map (ringed pin, highlighted card), set
  /// by Home's "Map view" or by a card's "Show on map". Null when nothing is
  /// selected.
  String? _highlightedDriveId;

  /// Anchor for scrolling the selected drive's card into view once the pane
  /// has laid out.
  final GlobalKey _focusDriveKey = GlobalKey();

  /// Facility selected on the map (ringed pin, highlighted card), set by the
  /// Blood Bank's "Map view" or by tapping a facility card. Null when nothing
  /// is selected.
  String? _highlightedFacilityName;

  /// Anchor for scrolling the selected facility's card into view.
  final GlobalKey _focusFacilityKey = GlobalKey();

  /// The list the side panel is showing, named for the map's restore bubble so
  /// it says "Show donor list", "Show facilities list", and so on.
  String get _paneListLabel => switch (_paneTab) {
    0 => 'donor list',
    1 => 'facilities list',
    2 => 'drive list',
    _ => 'request list',
  };

  /// The icon drawn at the head of the restore bubble, matching the list.
  IconData get _paneListIcon => switch (_paneTab) {
    0 => Icons.people_outline,
    1 => Icons.local_hospital_outlined,
    2 => Icons.event_outlined,
    _ => Icons.assignment_outlined,
  };

  /// Selecting a panel tab also picks the heat layer, mirroring the staff
  /// Operations map's layer switch: the Donors list paints donor density and
  /// the Requests list the request ramp, so the legend and the tab never
  /// disagree. Facilities and Drives name no ramp, so they leave it as it is.
  void _selectPaneTab(int tab) {
    setState(() {
      if (_paneTab != tab) _query = '';
      _paneTab = tab;
      // Leaving the Drives tab drops the selected drive, so the ring on the
      // map never points at a card the reader can no longer see.
      if (tab != _drivesTab) _highlightedDriveId = null;
      if (tab != _facilitiesTab) _highlightedFacilityName = null;
      if (tab == 0) {
        _showDonorDensity = true;
      } else if (tab == _requestsTab) {
        _showDonorDensity = false;
      }
    });
  }

  /// Selects [pin] on the map: the Facilities tab, its highlighted card, its
  /// ringed map pin and the camera centred on it. Used by a facility card and
  /// by the Blood Bank's "Map view" hand-off.
  void _selectFacility(DigosFacilityPin pin) {
    setState(() {
      _highlightedFacilityName = pin.name;
      _highlightedDriveId = null;
      // A facility is a fixed point, not a barangay filter; clearing the
      // barangay keeps the pane heading and the selected card consistent.
      _selectedBarangay = null;
      _query = '';
      _paneTab = _facilitiesTab;
      _mapMode = _DonorMapMode.half;
      _mapFraction = _halfFraction;
      _panelWidth = _widePanelWidth;
    });
    // The pin is drawn in the map frame, so the camera must target the same
    // rebased point or "show on map" would centre half a kilometre away.
    _moveMap(DigosVectorMap.toMapFrame(pin.point), 15);
    _scheduleFacilityScroll();
  }

  /// Applies the shell's facility hand-off before the first build or after the
  /// token changes, mirroring [_applyDriveFocus].
  void _applyFacilityFocus(String? facilityName) {
    _highlightedFacilityName = facilityName;
    _highlightedDriveId = null;
    if (facilityName == null) return;
    DigosFacilityPin? pin;
    for (final p in publishedFacilityPins()) {
      if (p.name == facilityName) {
        pin = p;
        break;
      }
    }
    _query = '';
    _paneTab = _facilitiesTab;
    _selectedBarangay = null;
    _mapMode = _DonorMapMode.half;
    _mapFraction = _halfFraction;
    _panelWidth = _widePanelWidth;
    if (pin == null) return;
    final point = DigosVectorMap.toMapFrame(pin.point);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _moveMap(point, 15);
      _scrollToFocusedFacility();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToFocusedFacility();
      });
    });
  }

  void _scheduleFacilityScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToFocusedFacility();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToFocusedFacility();
      });
    });
  }

  void _scrollToFocusedFacility() {
    final ctx = _focusFacilityKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  /// Clears the map's barangay filter from the pane header or the map card.
  void _clearBarangayFilter() {
    setState(() {
      _selectedBarangay = null;
      _highlightedDriveId = null;
      _highlightedFacilityName = null;
    });
  }

  void _focusBarangay(String canonical) {
    final point = DigosVectorMap.centroidOf(canonical);
    if (point == null) return;
    _moveMap(point, 13.5);
  }

  /// Moves the camera, ignoring a hand-off that arrives before the map has
  /// been laid out (the controller has no camera until the first frame).
  void _moveMap(LatLng point, double zoom) {
    try {
      _mapController.move(point, zoom);
    } catch (_) {
      // Nothing to centre yet; the first frame will show the default view.
    }
  }

  /// Only the explicit map action selects a donor's shared barangay.
  void _focusDonor(AppUser donor) {
    if (!donor.shareBarangay) return;
    setState(() {
      _selectedBarangay = donor.barangay;
      _highlightedDriveId = null;
      _highlightedFacilityName = null;
      _mapMode = _DonorMapMode.half;
      _mapFraction = _halfFraction;
      _panelWidth = _widePanelWidth;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _selectedBarangay == donor.barangay) {
        _focusBarangay(donor.barangay);
      }
    });
  }

  /// Selects [drive] on the map: the Drives tab, its barangay, its pin and its
  /// card. Used by a card's "Show on map" and by Home's "Map view" hand-off.
  void _selectDrive(BloodDrive drive) {
    setState(() {
      _highlightedDriveId = drive.id;
      _highlightedFacilityName = null;
      _selectedBarangay = drive.barangay;
      _query = '';
      _paneTab = _drivesTab;
      _mapMode = _DonorMapMode.half;
      _mapFraction = _halfFraction;
      _panelWidth = _widePanelWidth;
    });
    final point = DigosVectorMap.selectedDrivePoint(
      _driveMarkers,
      publishedFacilityPins(),
    );
    if (point != null) _moveMap(point, 14.5);
    _scheduleDriveScroll();
  }

  /// Applies the shell's drive hand-off before the first build or after the
  /// token changes. Unlike [_selectDrive] it sets the fields directly: it runs
  /// from [initState]/[didUpdateWidget], where a rebuild is already due.
  void _applyDriveFocus(String? driveId) {
    _highlightedDriveId = driveId;
    _highlightedFacilityName = null;
    if (driveId == null) return;
    BloodDrive? drive;
    for (final d in _repo.drives) {
      if (d.id == driveId) {
        drive = d;
        break;
      }
    }
    _query = '';
    _paneTab = _drivesTab;
    _selectedBarangay = drive?.barangay;
    _mapMode = _DonorMapMode.half;
    _mapFraction = _halfFraction;
    _panelWidth = _widePanelWidth;
    if (drive == null) return;
    final point = DigosVectorMap.selectedDrivePoint(
      _driveMarkers,
      publishedFacilityPins(),
    );
    // The map exists from the first frame on, but its camera is only ready
    // after layout, so the move waits for the frame to finish.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (point != null) _moveMap(point, 14.5);
      _scrollToFocusedDrive();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToFocusedDrive();
      });
    });
  }

  /// Scrolls the selected drive's card into view. The list is lazy, so the
  /// card may not exist on the first frame; `scrollCacheExtent` builds it when a
  /// drive is selected and a second pass covers the frame that applies it.
  void _scheduleDriveScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToFocusedDrive();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToFocusedDrive();
      });
    });
  }

  void _scrollToFocusedDrive() {
    final ctx = _focusDriveKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    // A page created with a drive or facility already picked (Home's or the
    // Blood Bank's "Map view" hand-off) must land on that tab with it selected.
    if (widget.focusDriveId != null || widget.focusFacilityName == null) {
      _applyDriveFocus(widget.focusDriveId);
    } else {
      _applyFacilityFocus(widget.focusFacilityName);
    }
  }

  @override
  void didUpdateWidget(FindDonorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusDriveToken != oldWidget.focusDriveToken) {
      _applyDriveFocus(widget.focusDriveId);
    } else if (widget.focusFacilityToken != oldWidget.focusFacilityToken) {
      _applyFacilityFocus(widget.focusFacilityName);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mapDark =
        _mapDarkOverride ?? (Theme.of(context).brightness == Brightness.dark);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _mapController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
  }

  List<BloodDrive> _drivesIn(String barangay) => _repo.drives
      .where((d) => d.barangay == barangay && d.status != 'Completed')
      .toList(growable: false);

  /// Hospitals and the PRC chapter: what the pin is and where it sits.
  void _openFacility(DigosFacilityPin pin) {
    _selectFacility(pin);
    showMapFacility(context, pin, onChapter: widget.onOpenBloodBank);
  }

  /// Drives at a barangay pin: the map's route into the drive details.
  void _showDriveSheet(String barangay) {
    final drives = _drivesIn(barangay);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(TabangRadius.lg),
        ),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: context.pagePadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Blood drives · $barangay',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Walk in or book a slot with the chapter. Bring a valid ID.',
                style: TextStyle(fontSize: 13.5, color: context.textMuted),
              ),
              const SizedBox(height: TabangSpace.md),
              if (drives.isEmpty)
                Text(
                  'No active drive is scheduled here right now.',
                  style: TextStyle(fontSize: 14, color: context.textMuted),
                )
              else
                for (final drive in drives)
                  Padding(
                    padding: const EdgeInsets.only(bottom: TabangSpace.sm),
                    child: SurfaceCard(
                      padding: const EdgeInsets.all(TabangSpace.md),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        _showDriveDetails(drive);
                      },
                      child: Row(
                        children: [
                          const Icon(
                            Icons.place,
                            size: 18,
                            color: TabangColors.crimson,
                          ),
                          const SizedBox(width: TabangSpace.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  drive.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: context.textColor,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${drive.venue} · '
                                  '${formatDateTime(drive.startsAt)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: context.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: context.textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
              if (widget.onOpenDiscover != null) ...[
                const SizedBox(height: TabangSpace.xs),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      widget.onOpenDiscover!.call();
                    },
                    icon: const Icon(Icons.explore_outlined, size: 17),
                    label: const Text('See all drives in Discover'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Drive details mirrored from the Discover card, reachable from the pin.
  void _showDriveDetails(BloodDrive drive) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(drive.title),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _driveDetail(dialogContext, 'Venue', drive.venue),
              _driveDetail(dialogContext, 'Barangay', drive.barangay),
              _driveDetail(
                dialogContext,
                'Starts',
                formatDateTime(drive.startsAt),
              ),
              _driveDetail(dialogContext, 'Ends', formatDateTime(drive.endsAt)),
              _driveDetail(
                dialogContext,
                'Expected donors',
                '${drive.expectedDonors}',
              ),
              _driveDetail(dialogContext, 'Status', drive.status),
              const SizedBox(height: 6),
              Text(
                'Walk-ins are welcome while slots last. Chapter staff screen '
                'every donor on site. Bringing a valid ID speeds up the '
                'interview.',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: dialogContext.textMuted,
                ),
              ),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actionsOverflowButtonSpacing: TabangSpace.sm,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          if (widget.onOpenDiscover != null)
            TextButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                widget.onOpenDiscover!.call();
              },
              icon: const Icon(Icons.explore_outlined, size: 17),
              label: const Text('Discover'),
            ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogContext);
              _selectDrive(drive);
            },
            icon: const Icon(Icons.map_outlined, size: 17),
            label: const Text('Map view'),
          ),
        ],
      ),
    );
  }

  Widget _driveDetail(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 116,
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: context.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, int> get _driveCounts {
    final counts = <String, int>{};
    for (final drive in _repo.drives) {
      if (drive.status == 'Completed') continue;
      counts.update(drive.barangay, (value) => value + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  /// Active drives pinned at their venue coordinates. Seeds without
  /// coordinates fall back to the barangay centre.
  List<DigosDriveMarker> get _driveMarkers {
    final markers = <DigosDriveMarker>[];
    for (final drive in _repo.drives) {
      if (drive.status == 'Completed') continue;
      final barangay =
          DigosBarangays.canonical(drive.barangay) ?? drive.barangay;
      // Venue seeds are true OSM coordinates; centroids are already in the
      // hand-traced map frame. Rebase only the former so the marker sits on
      // its venue under the nudged raster.
      final point = (drive.lat != null && drive.lng != null)
          ? DigosVectorMap.toMapFrame(LatLng(drive.lat!, drive.lng!))
          : DigosVectorMap.centroidOf(barangay);
      if (point == null) continue;
      markers.add(
        DigosDriveMarker(
          title: drive.title,
          barangay: barangay,
          point: point,
          // The selected drive is ringed and drawn larger, on top of the rest.
          highlighted: drive.id == _highlightedDriveId,
          // A pin opens that exact drive's details, even when a barangay has
          // several drives on the map.
          onTap: () {
            _selectDrive(drive);
            _showDriveDetails(drive);
          },
        ),
      );
    }
    return markers;
  }

  /// One duration for every map/list transition, so the map switch, the list
  /// chevron and the bottom restore bar all move at the same pace.
  static const Duration _paneAnimation = Duration(milliseconds: 280);

  /// A panel that is animating away is laid out at least this tall and then
  /// clipped; reflowing it below its own header would overflow on every frame.
  static const double _minPaneLayoutHeight = 200;

  /// Width of the donor directory on a wide window.
  static const double _widePanelWidth = 330;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Only phones stack the map above the donor list. A 760 px window has
        // enough room for a 430 px map plus the 330 px donor pane, and keeping
        // them side by side is what makes desktop labels readable.
        final directory = MapDirectory(
          repo: _repo,
          viewer: widget.user,
          type: _bloodType,
          donorLayer: _showDonorDensity,
          query: _query,
          area: _selectedBarangay,
        );
        final narrow = constraints.maxWidth < 760;
        return narrow
            ? _buildNarrowLayout(
                context,
                directory,
                width: constraints.maxWidth,
                height: constraints.maxHeight,
              )
            : _buildWideLayout(context, directory, width: constraints.maxWidth);
      },
    );
  }

  /// The map fraction that the narrow split snaps back to.
  static const double _halfFraction = 0.52;

  /// Phone arrangement: a draggable bar between the stacked map and directory.
  /// Pull it down to grow the map (the restore bubble appears at map-only);
  /// pull it up to grow the list. Releasing near the middle restores the
  /// normal half-and-half split.
  Widget _buildNarrowLayout(
    BuildContext context,
    MapDirectory directory, {
    required double width,
    required double height,
  }) {
    final available = math.max(0.0, height - MapSplitHandle.extent);
    final mapTarget = switch (_mapMode) {
      _DonorMapMode.hidden => 0.0,
      _DonorMapMode.mapOnly => available,
      _DonorMapMode.half => math.min(
        available,
        math.max(220.0, available * _mapFraction),
      ),
    };
    return TweenAnimationBuilder<double>(
      // begin == end on the first build, so the page opens at the half split
      // without animating from zero. Later target changes animate from the
      // current height.
      tween: Tween<double>(begin: mapTarget, end: mapTarget),
      duration: _draggingSplit ? Duration.zero : _paneAnimation,
      curve: Curves.easeOutCubic,
      builder: (context, animatedHeight, _) {
        final mapHeight = animatedHeight.clamp(0.0, available);
        final listHeight = math.max(0.0, available - mapHeight);
        final layoutHeight = math.max(listHeight, _minPaneLayoutHeight);
        return Column(
          children: [
            if (mapHeight >= 1)
              SizedBox(
                width: width,
                height: mapHeight,
                // A map laid out at a sub-pixel height has no camera to fit;
                // the last sliver is invisible anyway.
                child: _buildMapPane(context, directory, compact: true),
              ),
            MapSplitHandle(
              key: const ValueKey('mapSplitHandle'),
              vertical: false,
              tooltip: _mapMode == _DonorMapMode.mapOnly
                  ? 'Drag up to show the donor list'
                  : _mapMode == _DonorMapMode.hidden
                  ? 'Drag down to show the map'
                  : 'Drag to resize the map and donor list',
              onDelta: (delta) => _dragNarrowSplit(delta, available),
              onDragEnd: _endNarrowSplitDrag,
            ),
            Expanded(
              child: listHeight < 1
                  ? const SizedBox.shrink()
                  : ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        minHeight: layoutHeight,
                        maxHeight: layoutHeight,
                        child: _buildDonorPane(
                          context,
                          directory,
                          compact: true,
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  void _dragNarrowSplit(double delta, double available) {
    if (available <= 0) return;
    final next = (_mapFraction + delta / available).clamp(0.0, 1.0);
    setState(() {
      _draggingSplit = true;
      _mapFraction = next;
      if (next >= 0.985) {
        _mapMode = _DonorMapMode.mapOnly;
      } else if (next <= 0.015) {
        _mapMode = _DonorMapMode.hidden;
      } else {
        _mapMode = _DonorMapMode.half;
      }
    });
  }

  void _endNarrowSplitDrag() {
    if (!_draggingSplit) return;
    setState(() {
      _draggingSplit = false;
      if (_mapFraction >= 0.82) {
        _mapMode = _DonorMapMode.mapOnly;
        _mapFraction = 1;
      } else if (_mapFraction <= 0.25) {
        _mapMode = _DonorMapMode.hidden;
        _mapFraction = 0;
      } else {
        _mapMode = _DonorMapMode.half;
        _mapFraction = _halfFraction;
      }
    });
  }

  /// Wide arrangement. The divider is a vertical bar between the map and the
  /// directory; drag it left to shrink the panel to zero (map only), or right
  /// to widen it.
  Widget _buildWideLayout(
    BuildContext context,
    MapDirectory directory, {
    required double width,
  }) {
    final maxPanel = math.max(260.0, math.min(520.0, width * 0.55));
    final panelTarget = _mapMode == _DonorMapMode.mapOnly
        ? 0.0
        : _panelWidth.clamp(0.0, maxPanel);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: panelTarget, end: panelTarget),
      duration: _draggingSplit ? Duration.zero : _paneAnimation,
      curve: Curves.easeOutCubic,
      builder: (context, animatedWidth, _) {
        final panelWidth = animatedWidth.clamp(0.0, maxPanel);
        final contentWidth = math.max(panelWidth, _widePanelWidth);
        return Row(
          children: [
            // Kept in the same slot even at zero width: swapping between a
            // bare map and a Row would rebuild the map state and reset the
            // camera at the end of the animation.
            Expanded(child: _buildMapPane(context, directory, compact: false)),
            MapSplitHandle(
              key: const ValueKey('mapSplitHandle'),
              vertical: true,
              tooltip: panelWidth < 1
                  ? 'Drag right to show the donor list'
                  : 'Drag to resize the map and donor list',
              onDelta: (delta) => _dragWideSplit(delta, maxPanel),
              onDragEnd: _endWideSplitDrag,
            ),
            SizedBox(
              width: panelWidth,
              child: panelWidth < 0.5
                  ? const SizedBox.shrink()
                  : ClipRect(
                      // The panel keeps its full width while the frame
                      // narrows, so its content slides out to the right rather
                      // than reflowing through every intermediate width.
                      child: OverflowBox(
                        alignment: Alignment.centerLeft,
                        minWidth: _widePanelWidth,
                        maxWidth: contentWidth,
                        child: SizedBox(
                          width: contentWidth,
                          child: Container(
                            decoration: BoxDecoration(
                              color: context.surface,
                              border: Border(
                                left: BorderSide(color: context.border),
                              ),
                            ),
                            child: _buildDonorPane(
                              context,
                              directory,
                              compact: false,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  void _dragWideSplit(double delta, double maxPanel) {
    // Dragging left (negative dx) grows the panel.
    final next = (_panelWidth - delta).clamp(0.0, maxPanel);
    setState(() {
      _draggingSplit = true;
      _panelWidth = next;
      _mapMode = next < 0.5 ? _DonorMapMode.mapOnly : _DonorMapMode.half;
    });
  }

  void _endWideSplitDrag() {
    if (!_draggingSplit) return;
    setState(() {
      _draggingSplit = false;
      if (_panelWidth < 80) {
        _mapMode = _DonorMapMode.mapOnly;
        _panelWidth = 0;
      } else if (_panelWidth < 280) {
        _mapMode = _DonorMapMode.half;
        _panelWidth = _widePanelWidth;
      } else {
        _mapMode = _DonorMapMode.half;
      }
    });
  }

  Widget _buildMapPane(
    BuildContext context,
    MapDirectory directory, {
    required bool compact,
  }) {
    final selected = _selectedBarangay;
    final drivesHere = selected == null ? 0 : _drivesIn(selected).length;
    final summary = selected == null || !_showDonorDensity
        ? directory.summary
        : '${directory.summary} · $drivesHere drive${drivesHere == 1 ? '' : 's'}';

    return DigosMapPane(
      controller: _mapController,
      donorCounts: directory.donorCounts,
      requestCounts: _showDonorDensity ? null : directory.requestCounts,
      heatFilterLabel: _bloodType?.label,
      drives: _driveMarkers,
      facilities: publishedFacilityPins(),
      selectedBarangay: selected,
      selectedFacilityName: _highlightedFacilityName,
      onClearFacilitySelection: () =>
          setState(() => _highlightedFacilityName = null),
      selectedSummary: summary,
      mapDark: _mapDark,
      onSelectBarangay: (name) => setState(() {
        // Tapping the zone that is already selected clears it, so a map tap
        // can always undo the previous one. Works for every map tab,
        // including Requests.
        final deselecting = name != null && name == _selectedBarangay;
        _selectedBarangay = deselecting ? null : name;
        // Picking a barangay by hand replaces whatever drive or facility was
        // selected.
        _highlightedDriveId = null;
        _highlightedFacilityName = null;
      }),
      onDriveTap: _showDriveSheet,
      onFacilityTap: _openFacility,
      onToggleMapDark: () => setState(() {
        _mapDarkOverride = !_mapDark;
        _mapDark = _mapDarkOverride!;
      }),
      compact: compact,
      chips: directory.chips(
        context,
        (type) => setState(() => _bloodType = type),
      ),
      legend: _buildLegend(context, directory, compact: compact),
      listCollapsed: _mapMode == _DonorMapMode.mapOnly,
      // The restore bubble always returns to the normal half split, whichever
      // way the divider was dragged before.
      onToggleList: () => setState(() {
        _mapMode = _mapMode == _DonorMapMode.mapOnly
            ? _DonorMapMode.half
            : _DonorMapMode.mapOnly;
        if (_mapMode == _DonorMapMode.half) {
          _mapFraction = _halfFraction;
          _panelWidth = _widePanelWidth;
        }
      }),
      listLabel: _paneListLabel,
      listIcon: _paneListIcon,
    );
  }

  Widget _buildLegend(
    BuildContext context,
    MapDirectory directory, {
    required bool compact,
  }) {
    // Sum, not barangay count: three drives in Zone 1 is three active drives.
    final driveCount = _driveCounts.values.fold<int>(
      0,
      (total, count) => total + count,
    );
    final driveLabel = '$driveCount drive${driveCount == 1 ? '' : 's'}';
    return directory.legend(
      compact: compact,
      mapDark: _mapDark,
      keyPrefix: 'findDonor',
      onLayerChanged: (donor) => _selectPaneTab(donor ? 0 : _requestsTab),
      footer: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.place, size: 15, color: TabangColors.crimson),
          const SizedBox(width: 2),
          Text(
            compact ? driveLabel : '$driveLabel active',
            style: TextStyle(fontSize: 12, color: context.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildDonorPane(
    BuildContext context,
    MapDirectory directory, {
    required bool compact,
  }) {
    final donors = directory.donors;
    final requests = directory.requests;
    final drives = _repo.drives
        .where(
          (d) =>
              d.status != 'Completed' && matchesDriveArea(d, _selectedBarangay),
        )
        .toList(growable: false);
    final pins = publishedFacilityPins();
    final heading = switch (_paneTab) {
      0 =>
        _selectedBarangay == null
            ? 'Available donors'
            : 'Available donors in $_selectedBarangay',
      1 => 'Facilities',
      2 =>
        _selectedBarangay == null
            ? 'Blood drives'
            : 'Drives in $_selectedBarangay',
      _ =>
        _selectedBarangay == null
            ? 'Requests'
            : 'Requests in $_selectedBarangay',
    };
    final count = switch (_paneTab) {
      0 => donors.length,
      1 => pins.length,
      2 => drives.length,
      _ => requests.length,
    };

    return Column(
      children: [
        MapDirectoryHeader(
          heading: heading,
          count: count,
          tab: _paneTab,
          onTab: _selectPaneTab,
          onSearch: (v) => setState(() => _query = v),
          onClear: _selectedBarangay == null ? null : _clearBarangayFilter,
        ),
        Divider(height: 1, color: context.border),
        Expanded(
          child: switch (_paneTab) {
            0 =>
              donors.isEmpty
                  ? const EmptyState(
                      art: TabangArt.donors,
                      title: 'No eligible donors',
                      message:
                          'No donor matches this filter right now. Donors in '
                          'cooldown are hidden automatically.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(TabangSpace.md),
                      itemCount: donors.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: TabangSpace.sm),
                      itemBuilder: (context, i) =>
                          _buildDonorCard(context, donors[i]),
                    ),
            1 => MapFacilities(
              pins: pins,
              highlight: _highlightedFacilityName,
              focusKey: _focusFacilityKey,
              onTap: _openFacility,
            ),
            2 => _buildDrivesTab(drives),
            _ =>
              requests.isEmpty
                  ? EmptyState(
                      art: TabangArt.requests,
                      title: _bloodType == null
                          ? 'No requests yet'
                          : 'No ${_bloodType!.label} requests',
                      message: _selectedBarangay == null
                          ? 'Community requests appear here as soon as they are '
                                'posted to donors.'
                          : 'No community request in '
                                '$_selectedBarangay right now.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(TabangSpace.md),
                      itemCount: requests.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: TabangSpace.sm),
                      itemBuilder: (context, i) =>
                          _buildRequestCard(context, requests[i]),
                    ),
          },
        ),
      ],
    );
  }

  /// One open request, read-only. Community users see the need and where it is;
  /// verification and fulfilment stay with chapter staff. Uses the shared
  /// [RequestListCard] so it matches the donor cards beside it: tapping the
  /// card (or its compact action) opens the request in Requests.
  Widget _buildRequestCard(BuildContext context, BloodRequest request) {
    final requester = _repo.userById(request.requesterId);
    final open = widget.onOpenRequests == null
        ? null
        : () => widget.onOpenRequests!(request.id);
    return RequestListCard(
      request: request,
      requester: requester,
      onTap: open,
      onTapHint: open == null ? null : 'Open this request in Requests',
      actions: [
        if (open != null)
          TextButton.icon(
            onPressed: open,
            style: _donorCardActionStyle,
            icon: const Icon(Icons.assignment_outlined, size: 17),
            label: const Text(
              'Open in Requests',
              style: TextStyle(fontSize: 13),
            ),
          ),
      ],
    );
  }

  Widget _buildDrivesTab(List<BloodDrive> drives) {
    final isDonor = widget.user.role == UserRole.donor;
    return MapDrives(
      drives: drives,
      highlight: _highlightedDriveId,
      focusKey: _focusDriveKey,
      onShow: _selectDrive,
      onDetails: _showDriveDetails,
      secondary: isDonor && widget.onOpenRequests != null
          ? CardActionButton(
              onPressed: () => widget.onOpenRequests!(null),
              icon: Icons.volunteer_activism_outlined,
              tone: CardActionTone.tonal,
              label: 'Open Requests',
            )
          : widget.onOpenBloodBank == null
          ? null
          : CardActionButton(
              onPressed: widget.onOpenBloodBank,
              icon: Icons.inventory_2_outlined,
              tone: CardActionTone.tonal,
              label: 'Blood bank',
            ),
    );
  }

  Future<void> _showDonorDetails(AppUser donor) async {
    final eligibility = EligibilityEngine.evaluate(donor);
    final coordinating = _repo.activeCommitmentFor(donor.id) != null;
    final action = await showDialog<_DonorAction>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const ValueKey('communityDonorDetails'),
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: Row(
          children: [
            Expanded(child: Text(donor.mapHandle)),
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ],
        ),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: TabangSpace.sm,
                runSpacing: TabangSpace.sm,
                children: [
                  StatusPill(
                    'Blood type: ${donor.bloodType?.label ?? 'Not listed'}',
                    icon: Icons.water_drop_outlined,
                    tone: Tone.danger,
                  ),
                  StatusPill(
                    eligibility.isEligible ? 'Eligible' : 'Cooldown',
                    tone: toneForEligibility(eligibility),
                  ),
                ],
              ),
              const SizedBox(height: TabangSpace.md),
              for (final (icon, text) in [
                (
                  Icons.place_outlined,
                  donor.shareBarangay
                      ? 'Barangay: ${donor.barangay}'
                      : 'Barangay hidden',
                ),
                (
                  Icons.volunteer_activism_outlined,
                  coordinating
                      ? 'Already coordinating a request'
                      : donor.isAvailable
                      ? 'Available for requests'
                      : 'Not currently available',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: TabangSpace.sm),
                  child: Row(
                    children: [
                      Icon(icon, size: 19, color: dialogContext.textMuted),
                      const SizedBox(width: TabangSpace.sm),
                      Expanded(child: Text(text)),
                    ],
                  ),
                ),
              _privacyNote,
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actionsOverflowButtonSpacing: TabangSpace.sm,
        actions: [
          if (donor.shareBarangay)
            TextButton.icon(
              onPressed: () => Navigator.pop(dialogContext, _DonorAction.map),
              icon: const Icon(Icons.place_outlined),
              label: const Text('Show on map'),
            ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(dialogContext, _DonorAction.message),
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Message'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    final current = _repo.userById(donor.id);
    if (current == null || current.id == widget.user.id) return;
    if (action == _DonorAction.map) {
      _focusDonor(current);
    } else {
      await _contactDonor(context, current);
    }
  }

  Widget _buildDonorCard(BuildContext context, AppUser donor) {
    return DonorListCard(
      donor: donor,
      eligibility: EligibilityEngine.evaluate(donor),
      commitmentId: _repo.activeCommitmentFor(donor.id)?.id,
      onTap: () => _showDonorDetails(donor),
      onTapHint: 'View ${donor.mapHandle}\'s donor details',
      actions: [
        if (widget.onOpenRequests != null)
          TextButton.icon(
            onPressed: () => widget.onOpenRequests!(null),
            style: _donorCardActionStyle,
            icon: const Icon(Icons.assignment_outlined, size: 17),
            label: const Text('Requests', style: TextStyle(fontSize: 13)),
          ),
        TextButton.icon(
          onPressed: donor.id == widget.user.id
              ? null
              : () => _contactDonor(context, donor),
          style: _donorCardActionStyle,
          icon: const Icon(Icons.forum_outlined, size: 17),
          label: const Text('Message', style: TextStyle(fontSize: 13)),
        ),
      ],
    );
  }

  /// Compact trailing actions for a donor card.
  static final ButtonStyle _donorCardActionStyle = TextButton.styleFrom(
    minimumSize: const Size(0, 30),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  static const _privacyNote = TabangNote(
    icon: Icons.lock_outline_rounded,
    message: 'Names stay hidden until both people agree to share them in chat.',
  );

  Future<void> _contactDonor(BuildContext context, AppUser donor) async {
    final controller = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Message ${donor.mapHandle}'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _privacyNote,
            const SizedBox(height: TabangSpace.md),
            TextField(
              controller: controller,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(
                hintText: 'Introduce yourself and ask about availability…',
              ),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.send_outlined, size: 17),
            label: const Text('Send'),
          ),
        ],
      ),
    );

    if (send != true || !context.mounted) return;
    final thread = _repo.startConversation(
      initiatorId: widget.user.id,
      otherId: donor.id,
      firstMessage: controller.text,
    );
    controller.dispose();
    if (thread == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const TabangSnackBar(
          content: Text('This conversation is unavailable right now.'),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text('Conversation with ${donor.mapHandle} is ready.'),
        action: widget.onOpenChat == null
            ? null
            : SnackBarAction(label: 'Open', onPressed: widget.onOpenChat!),
      ),
    );
  }
}
