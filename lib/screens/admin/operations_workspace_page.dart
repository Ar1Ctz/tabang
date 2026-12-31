import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../widgets/layout.dart';
import '../../widgets/digos_vector_map.dart';
import 'facility_management_page.dart';
import 'donor_register_page.dart';
import 'drive_management_page.dart';
import 'inventory_management.dart';
import 'operations_map_page.dart';

/// Shared by the staff rail and the phone Operations menu.
enum OperationSection {
  map('City map', Icons.map_outlined, Icons.map),
  inventory('Inventory', Icons.inventory_2_outlined, Icons.inventory_2),
  drives('Blood drives', Icons.event_outlined, Icons.event),
  register('Donor register', Icons.fact_check_outlined, Icons.fact_check),
  facilities(
    'Facilities',
    Icons.add_location_alt_outlined,
    Icons.add_location_alt,
  );

  const OperationSection(this.label, this.icon, this.activeIcon);
  final String label;
  final IconData icon, activeIcon;
}

/// Keeps map and list state when navigating between staff pages.
class OperationsWorkspacePage extends StatefulWidget {
  const OperationsWorkspacePage({
    super.key,
    required this.user,
    this.initialSection = OperationSection.map,
    this.onSectionChanged,
    this.onOpenUsers,
    this.onOpenMessages,
    this.requestFocusToken = 0,
    this.requestFocusId,
  });

  final AppUser user;

  final OperationSection initialSection;
  final ValueChanged<OperationSection>? onSectionChanged;
  final VoidCallback? onOpenUsers;

  /// Opens Messages on a conversation with the given user id (staff donor list).
  final ValueChanged<String>? onOpenMessages;

  /// Bumped by [AdminShell] when a page outside Operations (the Overview
  /// request list) asks to land on the Inventory Requests tab.
  final int requestFocusToken;

  /// The request to scroll to and highlight after [requestFocusToken] changes.
  /// Null opens the queue without singling out a card.
  final String? requestFocusId;

  @override
  State<OperationsWorkspacePage> createState() =>
      _OperationsWorkspacePageState();
}

class _OperationsWorkspacePageState extends State<OperationsWorkspacePage> {
  late OperationSection _section = widget.initialSection;
  bool _fromMap = false;

  /// Bumped when the map asks to land on the Inventory Requests tab.
  int _requestsTabToken = 0;

  /// The request the Requests tab should scroll to, set by the map card.
  String? _focusRequestId;

  // A repeat tap on the very same drive should recenter the camera too.
  int _driveFocusToken = 0;
  String? _focusDriveId;

  int _facilityFocusToken = 0;
  DigosFacilityPin? _facility;

  @override
  void initState() {
    super.initState();
    // A freshly built workspace (Overview jumped here) starts already on the
    // request that was asked for.
    if (widget.requestFocusToken > 0) {
      _focusRequestId = widget.requestFocusId;
      _requestsTabToken = widget.requestFocusToken;
    }
  }

  @override
  void didUpdateWidget(OperationsWorkspacePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestFocusToken != oldWidget.requestFocusToken) {
      // No onSectionChanged here: didUpdateWidget runs during build, and the
      // shell has already recorded Inventory as the current section. Bumping
      // our own counter guarantees Inventory notices even if the numbers
      // happen to match an earlier map jump.
      _focusRequestId = widget.requestFocusId;
      _requestsTabToken++;
      _section = OperationSection.inventory;
      _fromMap = false;
      return;
    }
    if (widget.initialSection != _section) {
      _section = widget.initialSection;
      _fromMap = false;
    }
  }

  void _select(OperationSection section, {bool fromMap = false}) {
    setState(() {
      _section = section;
      _fromMap = fromMap;
    });
    widget.onSectionChanged?.call(section);
  }

  void _openFacilityMap(DigosFacilityPin pin) {
    _facility = pin;
    _facilityFocusToken++;
    _select(OperationSection.map);
  }

  void _openDriveMap(BloodDrive drive) {
    _focusDriveId = drive.id;
    _driveFocusToken++;
    _select(OperationSection.map);
  }

  void _openRequests(String requestId) {
    _focusRequestId = requestId;
    _requestsTabToken++;
    _select(OperationSection.inventory);
  }

  @override
  Widget build(BuildContext context) {
    final drives = _section == OperationSection.drives;
    return Column(
      children: [
        if (_fromMap)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.only(left: context.pagePadding.left),
              child: TextButton.icon(
                key: ValueKey(
                  drives ? 'backToMapFromDrives' : 'backToMapFromFacilities',
                ),
                onPressed: () => _select(OperationSection.map),
                icon: const Icon(Icons.arrow_back_rounded, size: 17),
                label: const Text('Back to map'),
              ),
            ),
          ),
        Expanded(
          child: IndexedStack(
            index: _section.index,
            children: [
              OperationsMapPage(
                user: widget.user,
                embedded: true,
                onOpenRequests: _openRequests,
                onOpenInventory: () => _select(OperationSection.inventory),
                onManageDrives: () =>
                    _select(OperationSection.drives, fromMap: true),
                onManageFacilities: () =>
                    _select(OperationSection.facilities, fromMap: true),
                focusFacility: _facility,
                focusFacilityToken: _facilityFocusToken,
                focusDriveId: _focusDriveId,
                focusDriveToken: _driveFocusToken,
                onOpenUsers: widget.onOpenUsers,
                onOpenMessages: widget.onOpenMessages,
              ),
              InventoryManagementPage(
                currentUser: widget.user,
                openRequestsToken: _requestsTabToken,
                focusRequestId: _focusRequestId,
              ),
              DriveManagementPage(
                currentUser: widget.user,
                onOpenMap: _openDriveMap,
              ),
              DonorRegisterPage(user: widget.user),
              FacilityManagementPage(
                user: widget.user,
                onOpenMap: _openFacilityMap,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
