import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/eligibility.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/map_places.dart';
import '../../widgets/digos_map_pane.dart';
import '../../widgets/digos_vector_map.dart';
import '../../widgets/donor_list_card.dart';
import '../../widgets/illustrations.dart';
import '../../widgets/map_directory.dart';
import '../../widgets/map_split_handle.dart';
import '../../widgets/request_document_list.dart';
import '../../widgets/request_list_card.dart';
import '../../widgets/request_review_dialogs.dart';
import '../../widgets/user_record_dialog.dart';

/// Venue coordinates are in the OSM frame. Barangay centroids are already
/// in map coordinates, so only an actual venue should be rebased.
LatLng? staffDrivePoint(BloodDrive drive) {
  if (drive.lat != null && drive.lng != null) {
    return DigosVectorMap.toMapFrame(LatLng(drive.lat!, drive.lng!));
  }
  return DigosVectorMap.centroidOf(
    DigosBarangays.canonical(drive.barangay) ?? drive.barangay,
  );
}

/// Keep the pin and the Drives card in sync, including the review state.
Future<void> showStaffDriveDetails(
  BuildContext context,
  BloodDrive drive, {
  required VoidCallback onMapView,
}) async {
  final repo = TabangRepository.instance;
  final proposer = repo.userById(drive.proposedById ?? '');
  final reviewer = repo.userById(drive.reviewedById ?? '');
  final hasLocation = staffDrivePoint(drive) != null;
  final showMap = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => TabangDialog(
      title: drive.title,
      subtitle: drive.isLive ? drive.status : drive.approval.label,
      icon: Icons.event_outlined,
      actions: TabangDialogActions(
        leading: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
        trailing: [
          if (hasLocation)
            FilledButton.icon(
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.map_outlined, size: 17),
              label: const Text('Map view'),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StaffDriveFacts(drive),
          const SizedBox(height: TabangSpace.md),
          Divider(height: 1, color: context.border),
          const SizedBox(height: TabangSpace.md),
          Text(
            drive.isLive &&
                    drive.status != 'Completed' &&
                    drive.isOpenForRegistration
                ? 'Registration open'
                : 'Registration closed',
          ),
          if (proposer != null) Text('Proposed by ${proposer.alias}'),
          if (reviewer != null) Text('Reviewed by ${reviewer.alias}'),
          if (drive.reviewNote != null) Text('Note: ${drive.reviewNote}'),
          if (!hasLocation)
            const Text('No map location available.')
          else if (drive.lat == null || drive.lng == null)
            const Text(
              'Map view shows the barangay centre, not the exact venue.',
            ),
        ],
      ),
    ),
  );
  if (showMap == true && context.mounted) onMapView();
}

/// Compact, scannable facts shared by the schedule and drive details.
class StaffDriveFacts extends StatelessWidget {
  const StaffDriveFacts(this.drive, {super.key});

  final BloodDrive drive;

  @override
  Widget build(BuildContext context) {
    final location =
        drive.venue.toLowerCase().contains(drive.barangay.toLowerCase())
        ? drive.venue
        : '${drive.venue} · ${drive.barangay}';
    final end = DateUtils.isSameDay(drive.startsAt, drive.endsAt)
        ? MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(drive.endsAt),
            alwaysUse24HourFormat: true,
          )
        : formatDateTime(drive.endsAt);
    Widget fact(IconData icon, String value) => Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: context.textMuted),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: context.textMuted),
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        fact(Icons.place_outlined, location),
        fact(
          Icons.schedule_outlined,
          '${formatDateTime(drive.startsAt)} – $end',
        ),
        fact(Icons.people_outline, '${drive.expectedDonors} expected donors'),
      ],
    );
  }
}

/// How the map and the request panel share a screen.
///
/// The draggable divider between them snaps between three states: [mapOnly]
/// (the list steps aside and its restore bubble appears), [half] (the default
/// 50/50 split) and [hidden] (the map steps aside and the list fills the page).
enum _OperationsMapMode { mapOnly, half, hidden }

/// Staff/admin operational map.
///
/// This is the community Find Donor map with staff data: the same map surface,
/// the same overlay chrome, the same Expand/Collapse switch and the same
/// side-panel anatomy. The list holds the open request queue and the donor
/// directory; everything else is shared.
class OperationsMapPage extends StatefulWidget {
  const OperationsMapPage({
    super.key,
    required this.user,
    this.onOpenInventory,
    this.onManageFacilities,
    this.onManageDrives,
    this.focusFacility,
    this.focusFacilityToken = 0,
    this.focusDriveId,
    this.focusDriveToken = 0,
    this.onOpenRequests,
    this.onOpenUsers,
    this.onOpenMessages,
    this.embedded = false,
  });

  final AppUser user;
  final String? focusDriveId;
  final int focusDriveToken;
  final VoidCallback? onOpenInventory, onManageFacilities, onManageDrives;

  /// Refreshes the workspace so its only tab row matches a directory picked
  /// on the map, instead of showing the previous section's label.

  final DigosFacilityPin? focusFacility;
  final int focusFacilityToken;

  /// Jumps to the Inventory page's Requests tab and scrolls to this request.
  final ValueChanged<String>? onOpenRequests;
  final VoidCallback? onOpenUsers;

  /// Opens the shell's Messages tab on a conversation with the given user id.
  /// When null the donor card simply omits its Message action.
  final ValueChanged<String>? onOpenMessages;

  /// Embedded inside [OperationsWorkspacePage]. Kept for API compatibility;
  /// the map always fills its slot the way Find Donor does.
  final bool embedded;

  @override
  State<OperationsMapPage> createState() => _OperationsMapPageState();
}

class _OperationsMapPageState extends State<OperationsMapPage> {
  final TabangRepository _repo = TabangRepository.instance;
  final MapController _mapController = MapController();

  String? _selected;
  String? _selectedDriveId;
  String? _selectedFacility;
  LatLng? _pendingPoint;
  final _driveKey = GlobalKey();
  final _facilityKey = GlobalKey();
  BloodType? _bloodType;
  String _query = '';
  _OperationsMapMode _mapMode = _OperationsMapMode.half;

  /// Fraction of the phone's body height given to the map (0–1). The draggable
  /// divider updates it live; on release it snaps to 0, 0.52 or 1.
  double _mapFraction = 0.52;

  /// Width of the desktop request panel. Dragging the vertical divider left
  /// shrinks it to zero (map only), which shows the same restore bubble.
  double _panelWidth = _widePanelWidth;
  bool _draggingSplit = false;

  /// Staff can switch the heat ramp between the amber request-workload view
  /// (default) and the community donor-density view. The legend switch and the
  /// panel tab both drive it through [_selectPaneTab]; this flag and `_paneTab`
  /// are set together there so they cannot disagree.
  bool _showDonorDensity = false;

  // Use the same indices as Community. Staff start with their request queue.
  int _paneTab = 3;

  /// Follows the app's effective theme (system-aware) unless the style button
  /// on the map has set a per-visit override.
  bool _mapDark = false;
  bool? _mapDarkOverride;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    if (widget.focusFacility != null) {
      _focusFacility(widget.focusFacility!);
    } else {
      _focusDrive(widget.focusDriveId);
    }
  }

  @override
  void didUpdateWidget(OperationsMapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusDriveToken != widget.focusDriveToken ||
        oldWidget.focusDriveId != widget.focusDriveId) {
      _focusDrive(widget.focusDriveId);
    } else if (widget.focusFacilityToken != oldWidget.focusFacilityToken &&
        widget.focusFacility != null) {
      _focusFacility(widget.focusFacility!);
    }
  }

  void _focusDrive(String? id) {
    if (id == null) return;
    final drive = _repo.allDrives.where((d) => d.id == id).firstOrNull;
    if (drive == null) return;
    _selectedDriveId = drive.id;
    _selectedFacility = null;
    _paneTab = 2;
    _selected = DigosBarangays.canonical(drive.barangay) ?? drive.barangay;
    _pendingPoint = staffDrivePoint(drive);
    _revealPlace(_driveKey);
  }

  void _focusFacility(DigosFacilityPin pin) {
    _selectedDriveId = null;
    _selectedFacility = pin.name;
    _selected = null;
    _paneTab = 1;
    _pendingPoint = DigosVectorMap.toMapFrame(pin.point);
    _revealPlace(_facilityKey);
  }

  void _revealPlace(GlobalKey key) {
    _query = '';
    _mapMode = _OperationsMapMode.half;
    _mapFraction = _halfFraction;
    _panelWidth = _widePanelWidth;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final card = key.currentContext;
      if (card != null) Scrollable.ensureVisible(card, alignment: 0.08);
    });
  }

  void _openFacility(DigosFacilityPin pin) {
    setState(() => _focusFacility(pin));
    showMapFacility(
      context,
      pin,
      onChapter: widget.onOpenInventory,
      chapterAction: 'Open inventory',
    );
  }

  void _openDrive(BloodDrive drive) {
    setState(() => _focusDrive(drive.id));
    showStaffDriveDetails(
      context,
      drive,
      onMapView: () => setState(() => _focusDrive(drive.id)),
    );
  }

  void _selectBarangay(String? name) {
    setState(() {
      // Clicking the selected zone again returns to the whole city.
      final deselecting = name != null && name == _selected;
      _selected = deselecting ? null : name;
      _selectedDriveId = null;
      _selectedFacility = null;
      _pendingPoint = null;
    });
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
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- map data

  List<DigosDriveMarker> get _driveMarkers {
    final markers = <DigosDriveMarker>[];
    for (final drive in _repo.allDrives) {
      final selected = drive.id == _selectedDriveId;
      // An archived or proposed venue is visible only when explicitly
      // previewed here. Public and ordinary staff pins stay live-only.
      if (!selected && (!drive.isLive || drive.status == 'Completed')) continue;
      final point = staffDrivePoint(drive);
      if (point == null) continue;
      markers.add(
        DigosDriveMarker(
          title: drive.title,
          barangay: DigosBarangays.canonical(drive.barangay) ?? drive.barangay,
          point: point,
          highlighted: selected,
          onTap: () => _openDrive(drive),
        ),
      );
    }
    return markers;
  }

  // ------------------------------------------------------------------- build

  /// Mirrors Find Donor's transition timing so both maps feel identical.
  static const Duration _paneAnimation = Duration(milliseconds: 280);

  /// Minimum height a panel is laid out at while it animates away; below this
  /// it is clipped rather than reflowed into its own header.
  static const double _minPaneLayoutHeight = 200;

  /// Width of the request panel on a wide window.
  static const double _widePanelWidth = 330;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Same breakpoint as Find Donor: only phones stack the map above the
        // panel.
        final directory = MapDirectory(
          repo: _repo,
          viewer: widget.user,
          type: _bloodType,
          donorLayer: _showDonorDensity,
          query: _query,
          area: _selected,
          staff: true,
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

  /// Phone arrangement: a draggable bar between the stacked map and request
  /// panel. Pull the bar down to grow the map (the restore bubble appears at
  /// map-only); pull it up to grow the list. Releasing near the middle restores
  /// the normal half-and-half split.
  Widget _buildNarrowLayout(
    BuildContext context,
    MapDirectory directory, {
    required double width,
    required double height,
  }) {
    final available = math.max(0.0, height - MapSplitHandle.extent);
    final mapTarget = switch (_mapMode) {
      _OperationsMapMode.hidden => 0.0,
      _OperationsMapMode.mapOnly => available,
      _OperationsMapMode.half => math.min(
        available,
        math.max(220.0, available * _mapFraction),
      ),
    };
    return TweenAnimationBuilder<double>(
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
                child: _buildMapPane(context, directory, compact: true),
              ),
            MapSplitHandle(
              key: const ValueKey('mapSplitHandle'),
              vertical: false,
              tooltip: _mapMode == _OperationsMapMode.mapOnly
                  ? 'Drag up to show the request list'
                  : _mapMode == _OperationsMapMode.hidden
                  ? 'Drag down to show the map'
                  : 'Drag to resize the map and request list',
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
                        child: _buildPanel(context, directory, compact: true),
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
        _mapMode = _OperationsMapMode.mapOnly;
      } else if (next <= 0.015) {
        _mapMode = _OperationsMapMode.hidden;
      } else {
        _mapMode = _OperationsMapMode.half;
      }
    });
  }

  void _endNarrowSplitDrag() {
    if (!_draggingSplit) return;
    setState(() {
      _draggingSplit = false;
      if (_mapFraction >= 0.82) {
        _mapMode = _OperationsMapMode.mapOnly;
        _mapFraction = 1;
      } else if (_mapFraction <= 0.25) {
        _mapMode = _OperationsMapMode.hidden;
        _mapFraction = 0;
      } else {
        _mapMode = _OperationsMapMode.half;
        _mapFraction = _halfFraction;
      }
    });
  }

  /// Wide arrangement: the divider is a vertical bar between the map and the
  /// request panel. Drag it left to shrink the panel to zero (map only), or
  /// right to widen it.
  Widget _buildWideLayout(
    BuildContext context,
    MapDirectory directory, {
    required double width,
  }) {
    final maxPanel = math.max(260.0, math.min(520.0, width * 0.55));
    final panelTarget = _mapMode == _OperationsMapMode.mapOnly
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
            // Same element slot at every width, so collapsing the last few
            // pixels does not rebuild the map and reset its camera.
            Expanded(child: _buildMapPane(context, directory, compact: false)),
            MapSplitHandle(
              key: const ValueKey('mapSplitHandle'),
              vertical: true,
              tooltip: panelWidth < 1
                  ? 'Drag right to show the request list'
                  : 'Drag to resize the map and request list',
              onDelta: (delta) => _dragWideSplit(delta, maxPanel),
              onDragEnd: _endWideSplitDrag,
            ),
            SizedBox(
              width: panelWidth,
              child: panelWidth < 0.5
                  ? const SizedBox.shrink()
                  : ClipRect(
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
                            child: _buildPanel(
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
      _mapMode = next < 0.5
          ? _OperationsMapMode.mapOnly
          : _OperationsMapMode.half;
    });
  }

  void _endWideSplitDrag() {
    if (!_draggingSplit) return;
    setState(() {
      _draggingSplit = false;
      if (_panelWidth < 80) {
        _mapMode = _OperationsMapMode.mapOnly;
        _panelWidth = 0;
      } else if (_panelWidth < 280) {
        _mapMode = _OperationsMapMode.half;
        _panelWidth = _widePanelWidth;
      } else {
        _mapMode = _OperationsMapMode.half;
      }
    });
  }

  Widget _buildMapPane(
    BuildContext context,
    MapDirectory directory, {
    required bool compact,
  }) {
    // A collapsed phone map has no controller until the split starts
    // reopening. Wait for the frame that actually builds the map pane.
    final markers = _driveMarkers;
    final pins = publishedFacilityPins();
    final point = _pendingPoint;
    if (point != null) {
      _pendingPoint = null;
      final facility = _selectedFacility;
      final driveId = _selectedDriveId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            facility != _selectedFacility ||
            driveId != _selectedDriveId) {
          return;
        }
        _mapController.move(
          facility == null
              ? DigosVectorMap.selectedDrivePoint(markers, pins) ?? point
              : point,
          facility == null ? 14.5 : 15,
        );
      });
    }
    final drive = _selectedDriveId == null
        ? null
        : _repo.allDrives.where((d) => d.id == _selectedDriveId).firstOrNull;
    final selected = _selected;
    return DigosMapPane(
      controller: _mapController,
      donorCounts: directory.donorCounts,
      requestCounts: _showDonorDensity ? null : directory.requestCounts,
      heatFilterLabel: _bloodType?.label,
      drives: markers,
      facilities: pins,
      selectedFacilityName: _selectedFacility,
      onClearFacilitySelection: () => _selectBarangay(null),
      selectedBarangay: selected,
      title: drive?.title ?? 'Digos City Barangay Map',
      selectedSummary: drive == null
          ? directory.summary
          : drive.lat == null || drive.lng == null
          ? 'Approximate area'
          : 'Drive venue',
      mapDark: _mapDark,
      onSelectBarangay: _selectBarangay,
      onDriveTap: _selectBarangay,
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
      listCollapsed: _mapMode == _OperationsMapMode.mapOnly,
      // The restore bubble always returns to the normal half split, whichever
      // way the divider was dragged before.
      onToggleList: () => setState(() {
        _mapMode = _mapMode == _OperationsMapMode.mapOnly
            ? _OperationsMapMode.half
            : _OperationsMapMode.mapOnly;
        if (_mapMode == _OperationsMapMode.half) {
          _mapFraction = _halfFraction;
          _panelWidth = _widePanelWidth;
        }
      }),
      listLabel: const [
        'donor list',
        'facilities list',
        'drive list',
        'request list',
      ][_paneTab],
      listIcon: const [
        Icons.person_add_alt_1_outlined,
        Icons.local_hospital_outlined,
        Icons.event_outlined,
        Icons.assignment_outlined,
      ][_paneTab],
    );
  }

  /// Selecting a panel tab also picks the heat layer, mirroring Find Donor's
  /// `_selectPaneTab`: the Requests tab paints the amber request ramp and the
  /// Donors tab donor density, so the legend switch and the tab cannot
  /// disagree. Both controls route through here.
  void _selectPaneTab(int tab) {
    setState(() {
      if (tab != _paneTab) _query = '';
      _paneTab = tab;
      if (tab != 2) _selectedDriveId = null;
      if (tab != 1) _selectedFacility = null;
      if (tab == 0 || tab == 3) _showDonorDensity = tab == 0;
    });
  }

  Widget _buildLegend(
    BuildContext context,
    MapDirectory directory, {
    required bool compact,
  }) {
    return directory.legend(
      compact: compact,
      mapDark: _mapDark,
      keyPrefix: 'operations',
      onLayerChanged: (donor) => _selectPaneTab(donor ? 0 : 3),
      footer: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.bloodtype, size: 13, color: TabangColors.crimson),
          const SizedBox(width: 4),
          Text(
            'Chapter',
            style: TextStyle(fontSize: 12, color: context.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildPanel(
    BuildContext context,
    MapDirectory directory, {
    required bool compact,
  }) {
    final requests = directory.requests;
    final donors = directory.donors;
    final pins = publishedFacilityPins();
    final drives = _repo.allDrives
        .where(
          (d) =>
              d.id == _selectedDriveId ||
              (d.isLive &&
                  d.status != 'Completed' &&
                  matchesDriveArea(d, _selected)),
        )
        .toList();
    final heading = switch (_paneTab) {
      0 => _selected == null ? 'Donors' : 'Donors in $_selected',
      1 => 'Facilities',
      2 => _selected == null ? 'Blood drives' : 'Drives in $_selected',
      _ => _selected == null ? 'Open requests' : 'Requests in $_selected',
    };
    final count = [
      donors.length,
      pins.length,
      drives.length,
      requests.length,
    ][_paneTab];
    return Column(
      children: [
        MapDirectoryHeader(
          heading: heading,
          count: count,
          tab: _paneTab,
          staff: true,
          onTab: _selectPaneTab,
          onSearch: (value) => setState(() => _query = value),
          onClear: _selected == null ? null : () => _selectBarangay(null),
          onManage: switch (_paneTab) {
            1 => widget.onManageFacilities,
            2 => widget.onManageDrives,
            _ => null,
          },
          manageTooltip: _paneTab == 2 ? 'Manage drives' : 'Manage facilities',
          manageKey: _paneTab == 2 ? 'manageMapDrives' : 'manageMapFacilities',
        ),
        Divider(height: 1, color: context.border),
        Expanded(
          child: switch (_paneTab) {
            1 => MapFacilities(
              pins: pins,
              highlight: _selectedFacility,
              focusKey: _facilityKey,
              onTap: _openFacility,
            ),
            2 => MapDrives(
              drives: drives,
              highlight: _selectedDriveId,
              focusKey: _driveKey,
              onShow: (d) => setState(() => _focusDrive(d.id)),
              onDetails: _openDrive,
            ),
            3 =>
              requests.isEmpty
                  ? EmptyState(
                      art: TabangArt.requests,
                      title: 'Nothing open',
                      message: _selected == null
                          ? 'No request needs staff action right now.'
                          : 'No request needs staff action in $_selected.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(TabangSpace.md),
                      itemCount: requests.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: TabangSpace.sm),
                      itemBuilder: (context, i) =>
                          _requestCard(context, requests[i]),
                    ),
            _ =>
              donors.isEmpty
                  ? EmptyState(
                      art: TabangArt.donors,
                      title: 'No donors here',
                      message: _selected == null
                          ? 'No donor is currently listed for this chapter.'
                          : 'No donor is listed in $_selected right now.',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(TabangSpace.md),
                      itemCount: donors.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: TabangSpace.sm),
                      itemBuilder: (context, i) =>
                          _donorCard(context, donors[i]),
                    ),
          },
        ),
      ],
    );
  }

  // -------------------------------------------------------------- card bodies

  /// Staff see the same donor card the community map shows, with a tap that
  /// opens the account record and a Message action that reuses the shell's
  /// Messages tab.
  Widget _donorCard(BuildContext context, AppUser donor) {
    return DonorListCard(
      donor: donor,
      eligibility: EligibilityEngine.evaluate(donor),
      commitmentId: _repo.activeCommitmentFor(donor.id)?.id,
      onTap: () => showUserRecordDialog(context, donor),
      onTapHint: 'Open ${donor.mapHandle}\'s record',
      actions: [
        TextButton.icon(
          onPressed: () => showUserRecordDialog(context, donor),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 30),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.badge_outlined, size: 17),
          label: const Text('Record', style: TextStyle(fontSize: 13)),
        ),
        if (widget.onOpenMessages != null)
          TextButton.icon(
            onPressed: () => widget.onOpenMessages!(donor.id),
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.forum_outlined, size: 17),
            label: const Text('Message', style: TextStyle(fontSize: 13)),
          ),
      ],
    );
  }

  Widget _requestCard(BuildContext context, BloodRequest request) {
    final requester = _repo.userById(request.requesterId);
    return RequestListCard(
      request: request,
      requester: requester,
      showPatientName: true,
      onTap: () => _showRequestDetails(context, request),
      onTapHint: 'View request details',
      trailing: widget.onOpenRequests == null
          ? null
          : IconButton.filled(
              key: ValueKey('operationsOpenRequest-${request.id}'),
              tooltip: 'Open in Requests',
              onPressed: () => widget.onOpenRequests!(request.id),
              style: IconButton.styleFrom(
                backgroundColor: context.isDark
                    ? TabangColors.brandOnDark
                    : TabangColors.crimson,
                foregroundColor: context.isDark
                    ? TabangColors.crimsonDark
                    : Colors.white,
                minimumSize: const Size.square(36),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 22),
            ),
      actions: requestReviewActions(
        context,
        request,
        canAct: widget.user.role.canFulfillRequests,
        onReject: () => _reject(context, request),
        onVerify: () => _verify(context, request),
        onFulfil: () => _fulfil(context, request),
      ),
    );
  }

  /// Verification shows the actual attachments and confirms the booked slot.
  void _verify(BuildContext context, BloodRequest request) {
    showVerifyRequestDialog(context, request, actor: widget.user);
  }

  void _reject(BuildContext context, BloodRequest request) {
    showRejectRequestDialog(context, request, actor: widget.user);
  }

  void _showRequestDetails(BuildContext context, BloodRequest request) {
    final responders = _repo.responsesFor(request.id);
    final selectedCount = responders
        .where((r) => r.status == ResponseStatus.selected)
        .length;
    final requester = _repo.userById(request.requesterId);
    final canReview =
        widget.user.role.canFulfillRequests && request.canBeRejected;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text('Request ${request.id}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Patient: ${request.staffPatientLabel}'
                '${request.hasPatientName ? ' (ref. ${request.patientAlias})' : ''}',
              ),
              Text(
                'Need: ${request.bloodType.label} · '
                '${request.component.label} · ${request.unitsNeeded} unit(s)',
              ),
              Text(
                'Urgency: ${request.urgency.label} · ${request.urgency.detail}',
              ),
              Text('Status: ${request.status.label}'),
              Text(
                'Responses: $selectedCount selected · '
                '${responders.length} response(s)',
              ),
              Text('Hospital: ${request.hospital}'),
              Text('Barangay: ${request.barangay}'),
              Text('Source: ${request.source.label}'),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 2,
                  children: [
                    const Text('Requested by'),
                    UserMention(userId: request.requesterId),
                    if (responders.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      const Text('· Responders:'),
                      for (final response in responders)
                        UserMention(
                          userId: response.donorId,
                          fallback: response.donorAlias,
                        ),
                    ],
                  ],
                ),
              ),
              if (request.scheduledFor != null)
                Text('Booked slot: ${formatDateTime(request.scheduledFor!)}'),
              if (request.documents.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.sm),
                Text(
                  'Documents',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: dialogContext.textColor,
                  ),
                ),
                const SizedBox(height: 4),
                RequestDocumentList(
                  documents: request.documents,
                  dense: true,
                  allowPrint: true,
                ),
              ],
              if (request.assignedUnitIds.isNotEmpty)
                Text('Held units: ${request.assignedUnitIds.join(', ')}'),
              if (request.staffFulfilmentNote != null) ...[
                const SizedBox(height: TabangSpace.sm),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(TabangSpace.sm),
                  decoration: BoxDecoration(
                    color: dialogContext.infoBg,
                    borderRadius: BorderRadius.circular(TabangRadius.xs),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: dialogContext.isDark
                            ? TabangColors.infoOnDark
                            : TabangColors.info,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          request.staffFulfilmentNote!,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.45,
                            color: dialogContext.textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (request.reviewNote != null &&
                  request.reviewNote!.trim().isNotEmpty)
                Text('Review note: ${request.reviewNote}'),
              if (request.note != null && request.note!.trim().isNotEmpty)
                Text('Note: ${request.note}'),
            ],
          ),
        ),
        actions: [
          RequestDialogActions(
            width: 420,
            onRequester: requester == null
                ? null
                : () => showUserRecordDialog(dialogContext, requester),
            onReject: !canReview
                ? null
                : () {
                    Navigator.pop(dialogContext);
                    _reject(context, request);
                  },
            primary:
                canReview &&
                    (request.isAwaitingReview || request.canBeFulfilled)
                ? FilledButton(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      if (request.isAwaitingReview) {
                        _verify(context, request);
                      } else {
                        _fulfil(context, request);
                      }
                    },
                    child: Text(
                      request.isAwaitingReview ? 'Verify' : 'Mark fulfilled',
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  void _fulfil(BuildContext context, BloodRequest request) {
    final ok = _repo.markRequestFulfilled(request.id, actorId: widget.user.id);
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          ok
              ? '${request.id} marked fulfilled.'
              : request.staffFulfilmentNote ??
                    '${request.id} cannot be fulfilled in its current state.',
        ),
        duration: const Duration(seconds: 6),
        action: ok
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () => _repo.reopenFulfilledRequest(
                  request.id,
                  actorId: widget.user.id,
                ),
              )
            : null,
      ),
    );
  }
}
