import '../../widgets/print_actions.dart';
import '../../widgets/print_report.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/layout.dart';
import '../../widgets/barcode.dart';
import '../../widgets/blood_type_stock_strip.dart';
import '../../widgets/common.dart';
import '../../widgets/filter_bar.dart';
import '../../widgets/illustrations.dart';
import '../../widgets/request_document_list.dart';
import '../../widgets/request_list_card.dart';
import '../../widgets/request_review_dialogs.dart';
import '../../widgets/user_record_dialog.dart';
import '../../widgets/tabang_checklist.dart';
import '../../widgets/tabang_dropdown.dart';

/// Booked-slot states staff can filter by. Fulfilled slots are kept in the
/// list so the donation history is visible and can be reversed.
///
/// This is a checklist option, not a single choice: staff can tick "Awaiting
/// verification" and "Slot confirmed" together. Leaving every box unticked
/// means all slots, which the field summarises as "All slots".
enum _SlotFilter {
  awaiting('Awaiting verification'),
  confirmed('Slot confirmed'),
  fulfilled('Fulfilled');

  const _SlotFilter(this.label);
  final String label;
}

/// Inventory and request management for chapter staff.
///
/// Staff can change a unit's status, see expiry pressure, and work the request
/// queue. The previous build's inventory page was read-only and held a second,
/// divergent copy of the blood unit list.
class InventoryManagementPage extends StatefulWidget {
  const InventoryManagementPage({
    super.key,
    required this.currentUser,
    this.embedded = false,
    this.openRequestsToken = 0,
    this.focusRequestId,
  });

  final AppUser currentUser;

  /// Embedded inside [OperationsWorkspacePage]: keeps the same tabs and
  /// actions but drops the large duplicate page header.
  final bool embedded;

  /// Bumped by the Operations workspace when something (the map request card)
  /// asks to land on the Requests tab. A counter rather than a bool so repeated
  /// requests still switch the tab even when it is already the target.
  final int openRequestsToken;

  /// The request to scroll to and highlight after [openRequestsToken] changes.
  final String? focusRequestId;

  @override
  State<InventoryManagementPage> createState() =>
      _InventoryManagementPageState();
}

class _InventoryManagementPageState extends State<InventoryManagementPage> {
  final TabangRepository _repo = TabangRepository.instance;

  /// Per-tab filters. Every filter is a checklist: ticking nothing means "all"
  /// and several boxes can be ticked at once, the same contract as the
  /// Urgency and State checklists on the community Requests board.
  final Set<BloodType> _typeFilter = {};
  final Set<UnitStatus> _statusFilter = {};
  int _tab = 0;

  final Set<BloodType> _requestTypeFilter = {};
  final Set<RequestStatus> _requestStatusFilter = {};
  final Set<RequestUrgency> _requestUrgencyFilter = {};
  final Set<BloodType> _slotTypeFilter = {};
  final Set<_SlotFilter> _slotFilter = {};
  final Set<bool> _removedRestoredFilter = {};

  /// Per-tab search text. One controller per tab so a query typed on Requests
  /// never leaks into Blood units when the tab changes, and back again.
  final TextEditingController _unitSearch = TextEditingController();
  final TextEditingController _requestSearch = TextEditingController();
  final TextEditingController _slotSearch = TextEditingController();
  final TextEditingController _removedSearch = TextEditingController();
  String _unitQuery = '';
  String _requestQuery = '';
  String _slotQuery = '';
  String _removedQuery = '';

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    // A newly built Inventory page (for example right after the Overview
    // request list jumped here) must still open on the Requests tab.
    if (widget.openRequestsToken > 0) _applyOpenRequests();
  }

  @override
  void dispose() {
    _focusClearTimer?.cancel();
    _repo.removeListener(_refresh);
    _unitSearch.dispose();
    _requestSearch.dispose();
    _slotSearch.dispose();
    _removedSearch.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(InventoryManagementPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openRequestsToken != oldWidget.openRequestsToken) {
      _applyOpenRequests();
    }
  }

  /// Lands on the Requests tab for the token that just changed: clears the
  /// Requests search and checklists that could hide the target, then scrolls
  /// to and briefly highlights [InventoryManagementPage.focusRequestId].
  void _applyOpenRequests() {
    _tab = 1;
    _requestTypeFilter.clear();
    _requestStatusFilter.clear();
    _requestUrgencyFilter.clear();
    _requestSearch.clear();
    _requestQuery = '';
    _focusRequestId = widget.focusRequestId;
    if (_focusRequestId == null) {
      _focusClearTimer?.cancel();
    } else {
      // Scroll the freshly-focused request into view after this frame lays
      // the list out.
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFocus());
      _focusClearTimer?.cancel();
      _focusClearTimer = Timer(const Duration(milliseconds: 2800), () {
        if (!mounted || _focusRequestId == null) return;
        setState(() => _focusRequestId = null);
      });
    }
  }

  /// The request currently highlighted as the jump target.
  String? _focusRequestId;

  /// Removes the transient crimson outline so it does not stay on the first
  /// request the map opened.
  Timer? _focusClearTimer;

  /// Key on the focused request's card, so [Scrollable.ensureVisible] can find
  /// it.
  final GlobalKey _focusKey = GlobalKey();

  void _scrollToFocus() {
    final ctx = _focusKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- search
  //
  // One matcher per tab, shared by the visible list and by the faceted counts
  // so a count pill always answers "how many will I see if I tick this?" under
  // the current search. Every whitespace-separated word must match somewhere in
  // the record, so "platelets a+" or "escabarte req-007" both narrow the list.

  static List<String> _terms(String query) => query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((term) => term.isNotEmpty)
      .toList(growable: false);

  static bool _matchesAll(String haystack, List<String> terms) {
    if (terms.isEmpty) return true;
    final text = haystack.toLowerCase();
    for (final term in terms) {
      if (!text.contains(term)) return false;
    }
    return true;
  }

  /// Spoken and written forms of each component so a search for "platelets",
  /// "plt", "red cells", "rbc", "plasma", "ffp" or "whole blood" all find the
  /// right product, not just the exact label printed on the card.
  static String _componentWords(BloodComponent component) =>
      switch (component) {
        BloodComponent.wholeBlood => 'whole blood wb',
        BloodComponent.packedRbc =>
          'packed red blood cells packed rbc red cells prbc',
        BloodComponent.platelets => 'platelets apheresis plt',
        BloodComponent.plasma => 'fresh frozen plasma ffp',
      };

  /// Where a bag sits, in words staff type: "Fridge A" finds bay "A-01" or
  /// "A-R1", "freezer" finds the plasma bay prefix "FZ".
  static String _bayWords(String storageBay) {
    final bay = storageBay.toLowerCase();
    final first = bay.split(RegExp(r'[-_ ]')).first;
    final words = <String>[storageBay];
    if (first.startsWith('fz') || bay.contains('freez')) {
      words.add('freezer fz');
    } else if (first.startsWith('f') || bay.contains('fridge')) {
      words.add('fridge f');
    }
    return words.join(' ');
  }

  static const Map<String, List<String>> _slotStateWords = {
    'awaiting': ['awaiting verification', 'awaiting', 'pending', 'unverified'],
    'confirmed': ['slot confirmed', 'confirmed'],
    'fulfilled': ['fulfilled', 'completed', 'done'],
  };

  static const Map<String, List<String>> _requestStatusWords = {
    'pendingReview': ['awaiting verification', 'pending', 'pending review'],
    'open': ['open'],
    'matched': ['matched'],
    'fulfilled': ['fulfilled', 'completed', 'done'],
    'rejected': ['rejected', 'declined'],
    'cancelled': ['cancelled', 'canceled'],
  };

  static const Map<String, List<String>> _unitStatusWords = {
    'available': ['available', 'ready', 'usable'],
    'reserved': ['reserved', 'held', 'on hold'],
    'quarantined': ['quarantined', 'quarantine', 'hold'],
    'dispatched': ['dispatched', 'released', 'issued'],
    'expired': ['expired', 'expiring'],
  };

  /// The countable blood-type forms of [type]: "a+" searches the way people
  /// type it, "o-" likewise. The field also checks the compact form, so "ab+"
  /// still matches "AB+".
  static String _typeWords(BloodType type) =>
      '${type.label} ${type.label.replaceAll(' ', '')}';

  /// Everything an Inventory search may match on one bag: product and its
  /// everyday synonyms, unit code, blood type, storage bay, collector, and the
  /// person or request holding the bag.
  String _unitHaystack(BloodUnit unit, UnitStatus effective) {
    final holder = unit.reservedBy == null
        ? null
        : _repo.userById(unit.reservedBy!);
    final request = unit.reservedBy == null
        ? null
        : _latestRequestFor(unit.reservedBy!);
    return [
      unit.barcode,
      unit.product,
      _componentWords(unit.component),
      _typeWords(unit.bloodType),
      _bayWords(unit.storageBay),
      effective.label,
      ...?_unitStatusWords[effective.name],
      formatDate(unit.collectedOn),
      formatDate(unit.expiresOn),
      if (holder != null)
        '${holder.fullName} ${holder.alias} ${holder.role.label}',
      if (request != null) _requestHaystack(request),
    ].join(' ');
  }

  /// The newest request a community account posted, used only so a bag's
  /// holder line can also be found by the patient name or request id.
  BloodRequest? _latestRequestFor(String requesterId) {
    BloodRequest? newest;
    for (final r in _repo.requests) {
      if (r.requesterId != requesterId) continue;
      if (newest == null || r.createdAt.isAfter(newest.createdAt)) newest = r;
    }
    return newest;
  }

  /// Everything a Requests search may match on: patient name and reference,
  /// request id, facility, barangay, clinical note, component and its synonyms,
  /// blood type, urgency, state and the requesting account.
  String _requestHaystack(BloodRequest r) {
    final requester = _repo.userById(r.requesterId);
    return [
      r.id,
      r.patientAlias,
      r.patientName ?? '',
      _typeWords(r.bloodType),
      r.component.label,
      _componentWords(r.component),
      '${r.unitsNeeded} unit${r.unitsNeeded == 1 ? '' : 's'}',
      r.hospital,
      r.barangay,
      r.urgency.label,
      r.urgency.detail,
      r.status.label,
      ...?_requestStatusWords[r.status.name],
      r.source.label,
      r.note ?? '',
      r.reviewNote ?? '',
      formatDate(r.createdAt),
      if (requester != null) '${requester.fullName} ${requester.alias}',
    ].join(' ');
  }

  /// Everything a Booked-slots search may match on: the request facts plus the
  /// slot's own state words and date.
  String _slotHaystack(BloodRequest r) {
    final state = _slotStateOf(r);
    return [
      _requestHaystack(r),
      state.label,
      ...?_slotStateWords[state.name],
      r.scheduledFor == null ? 'no slot' : formatDateTime(r.scheduledFor!),
      r.scheduledFor == null ? '' : r.scheduledFor!.year.toString(),
    ].join(' ');
  }

  /// Everything a Removed-units search may match on: the bag's code, product,
  /// type and shelf, who removed it, when, and the ledger state.
  String _removedHaystack(RemovedUnitRecord record) {
    final by = _repo.userById(record.removedById);
    final unit = record.unit;
    return [
      unit.barcode,
      unit.product,
      _componentWords(unit.component),
      _typeWords(unit.bloodType),
      _bayWords(unit.storageBay),
      formatDate(unit.expiresOn),
      record.restored ? 'restored back on shelf' : 'removed gone',
      formatDateTime(record.removedAt),
      if (by != null) '${by.fullName} ${by.alias}',
    ].join(' ');
  }

  // ---------------------------------------------------------- blood units

  bool _unitMatches(
    BloodUnit unit,
    UnitStatus effective,
    Set<BloodType> types,
    Set<UnitStatus> statuses,
    List<String> terms,
  ) {
    if (types.isNotEmpty && !types.contains(unit.bloodType)) return false;
    if (statuses.isNotEmpty && !statuses.contains(effective)) return false;
    return _matchesAll(_unitHaystack(unit, effective), terms);
  }

  List<BloodUnit> get _units {
    final now = DateTime.now();
    final terms = _terms(_unitQuery);
    final units = _repo.units
        .where(
          (u) => _unitMatches(
            u,
            u.effectiveStatus(now),
            _typeFilter,
            _statusFilter,
            terms,
          ),
        )
        .toList();
    // Most recent first: the ledger is a working queue, so the unit collected
    // or registered last belongs at the top instead of at the end of the seed
    // list. `collectedOn` is the only timestamp a unit carries.
    units.sort((a, b) => b.collectedOn.compareTo(a.collectedOn));
    return units;
  }

  /// Faceted count for the Blood units checklists: [types] and [statuses]
  /// replace the matching facet while the other checklist and the search
  /// still apply.
  int _unitCount({Set<BloodType>? types, Set<UnitStatus>? statuses}) {
    final now = DateTime.now();
    final terms = _terms(_unitQuery);
    return _repo.units
        .where(
          (u) => _unitMatches(
            u,
            u.effectiveStatus(now),
            types ?? _typeFilter,
            statuses ?? _statusFilter,
            terms,
          ),
        )
        .length;
  }

  /// The per-type tile count in the stock strip: usable bags of this type
  /// among the records the current search leaves. A search for "platelets"
  /// should read as an empty O- tile (0), not the shelf's 4, because no O-
  /// platelets exist to show below. With no search and no status ticks the
  /// figure equals the shelf count every other screen quotes.
  int _stripCount(BloodType type) {
    final terms = _terms(_unitQuery);
    if (terms.isEmpty && _statusFilter.isEmpty) return _repo.unitsOfType(type);
    final now = DateTime.now();
    var count = 0;
    for (final u in _repo.units) {
      if (u.effectiveStatus(now) != UnitStatus.available) continue;
      if (!_unitMatches(
        u,
        UnitStatus.available,
        {type},
        _statusFilter,
        terms,
      )) {
        continue;
      }
      count++;
    }
    return count;
  }

  // -------------------------------------------------------------- requests

  bool _requestMatches(
    BloodRequest r,
    Set<BloodType> types,
    Set<RequestStatus> statuses,
    Set<RequestUrgency> urgencies,
    List<String> terms,
  ) {
    if (types.isNotEmpty && !types.contains(r.bloodType)) return false;
    if (statuses.isNotEmpty && !statuses.contains(r.status)) return false;
    if (urgencies.isNotEmpty && !urgencies.contains(r.urgency)) return false;
    return _matchesAll(_requestHaystack(r), terms);
  }

  List<BloodRequest> get _requests {
    final terms = _terms(_requestQuery);
    return _repo.staffRequestQueue
        .where(
          (r) => _requestMatches(
            r,
            _requestTypeFilter,
            _requestStatusFilter,
            _requestUrgencyFilter,
            terms,
          ),
        )
        .toList(growable: false);
  }

  /// Faceted count for the Requests checklists.
  int _requestCount({
    Set<BloodType>? types,
    Set<RequestStatus>? statuses,
    Set<RequestUrgency>? urgencies,
  }) {
    final terms = _terms(_requestQuery);
    return _repo.staffRequestQueue
        .where(
          (r) => _requestMatches(
            r,
            types ?? _requestTypeFilter,
            statuses ?? _requestStatusFilter,
            urgencies ?? _requestUrgencyFilter,
            terms,
          ),
        )
        .length;
  }

  // ---------------------------------------------------------- booked slots

  /// The single slot-state bucket a request falls in. The checklist matches a
  /// request when any ticked bucket contains it.
  _SlotFilter _slotStateOf(BloodRequest request) {
    if (request.isAwaitingReview) return _SlotFilter.awaiting;
    if (request.status == RequestStatus.fulfilled) return _SlotFilter.fulfilled;
    return _SlotFilter.confirmed;
  }

  bool _matchesSlotFilter(BloodRequest request, Set<_SlotFilter> states) {
    if (states.isEmpty) return true;
    return states.contains(_slotStateOf(request));
  }

  bool _slotMatches(
    BloodRequest r,
    Set<BloodType> types,
    Set<_SlotFilter> states,
    List<String> terms,
  ) {
    if (types.isNotEmpty && !types.contains(r.bloodType)) return false;
    if (!_matchesSlotFilter(r, states)) return false;
    return _matchesAll(_slotHaystack(r), terms);
  }

  List<BloodRequest> get _slots {
    final terms = _terms(_slotQuery);
    return _repo.scheduledRequests
        .where((r) => _slotMatches(r, _slotTypeFilter, _slotFilter, terms))
        .toList(growable: false);
  }

  /// Faceted count for the Booked slots checklists.
  int _slotCount({Set<BloodType>? types, Set<_SlotFilter>? states}) {
    final terms = _terms(_slotQuery);
    return _repo.scheduledRequests
        .where(
          (r) => _slotMatches(
            r,
            types ?? _slotTypeFilter,
            states ?? _slotFilter,
            terms,
          ),
        )
        .length;
  }

  // ---------------------------------------------------------- removed units

  bool _removedMatches(
    RemovedUnitRecord record,
    Set<bool> restored,
    List<String> terms,
  ) {
    if (restored.isNotEmpty && !restored.contains(record.restored)) {
      return false;
    }
    return _matchesAll(_removedHaystack(record), terms);
  }

  List<RemovedUnitRecord> get _removedRecords {
    final terms = _terms(_removedQuery);
    return _repo.removedUnits
        .where(
          (record) => _removedMatches(record, _removedRestoredFilter, terms),
        )
        .toList(growable: false);
  }

  int _removedCount({Set<bool>? restored}) {
    final terms = _terms(_removedQuery);
    return _repo.removedUnits
        .where(
          (record) => _removedMatches(
            record,
            restored ?? _removedRestoredFilter,
            terms,
          ),
        )
        .length;
  }

  // ------------------------------------------------------- search helpers

  void _setSearch(TextEditingController controller, String value) {
    setState(() {
      if (identical(controller, _unitSearch)) {
        _unitQuery = value;
      } else if (identical(controller, _requestSearch)) {
        _requestQuery = value;
      } else if (identical(controller, _slotSearch)) {
        _slotQuery = value;
      } else {
        _removedQuery = value;
      }
    });
  }

  /// The shared search field each tab leads with: same look as the Blood Bank
  /// and User management search, a clear button only while there is text.
  Widget _searchField({
    required String keyName,
    required String hint,
    required TextEditingController controller,
    required String query,
  }) {
    return TextField(
      key: ValueKey(keyName),
      controller: controller,
      onChanged: (v) => _setSearch(controller, v),
      style: const TextStyle(fontSize: 13.5),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        prefixIcon: const Icon(Icons.search, size: 17),
        suffixIcon: query.isEmpty
            ? null
            : IconButton(
                key: ValueKey('$keyName-clear'),
                tooltip: 'Clear search',
                icon: const Icon(Icons.close, size: 16),
                onPressed: () {
                  controller.clear();
                  _setSearch(controller, '');
                },
              ),
      ),
    );
  }

  /// "Search" + active checklist count, for the empty states so a reader knows
  /// whether a blank list means "nothing recorded" or "narrowed too far".
  String _activeSummary(String query, List<int> selectedCounts) {
    final parts = <String>[
      if (query.trim().isNotEmpty) 'your search',
      if (selectedCounts.any((c) => c > 0)) 'the selected filters',
    ];
    return parts.join(' and ');
  }

  @override
  Widget build(BuildContext context) {
    final pad = context.pagePadding;
    return SingleChildScrollView(
      padding: widget.embedded
          ? EdgeInsets.fromLTRB(pad.left, 0, pad.right, pad.bottom)
          : pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!widget.embedded)
            const PageHeader(
              title: 'Inventory & requests',
              subtitle: 'Manage blood units, monitor expiry, and work the request queue.',
            ),
          if (!widget.embedded) const SizedBox(height: TabangSpace.xl),

          _toolbar(context),
          const SizedBox(height: TabangSpace.md),

          switch (_tab) {
            0 => _buildUnitsTab(context),
            1 => _buildRequestsTab(context),
            2 => _buildBookedSlotsTab(context),
            _ => _buildRemovedUnitsTab(context),
          },
        ],
      ),
    );
  }

  /// Help for the tab in view, worded for that tab alone.
  ///
  /// One "?" sits at the end of the tab row whichever destination is open, so
  /// help is never missing from three tabs out of four. Each dialog answers the
  /// question the tab raises instead of restating the header.
  Widget _tabHelp() {
    return switch (_tab) {
      0 => const HelpTip(
        title: 'Blood units',
        message:
            'Every bag the chapter holds, newest collection first. The counts '
            'above the list show usable units by blood type.\n\n'
            'Unit statuses\n\n'
            'Available - ready for allocation.\n\n'
            'Reserved - held for a patient or a verified request. Staff still '
            'confirm the release.\n\n'
            'Quarantined - kept out of allocation for screening or a safety '
            'hold.\n\n'
            'Expired - past shelf life and never usable, even if the stored '
            'status was not changed.',
      ),
      1 => const HelpTip(
        title: 'Requests',
        message:
            'Open and matched requests come first, then closed records. '
            'Search matches the patient name, patient number, request ID or '
            'hospital.\n\n'
            'Request states\n\n'
            'Awaiting verification - the files still need checking. Opening the '
            'request verifies the documents and its slot together.\n\n'
            'Open - verified, and visible to compatible donors.\n\n'
            'Matched - a donor responded and the release is being arranged.\n\n'
            'Fulfilled - the blood reached the patient.\n\n'
            'Rejected - staff sent it back with a reason.\n\n'
            'Cancelled - the requester withdrew it.',
      ),
      2 => const HelpTip(
        title: 'Booked slots',
        message:
            'A booked slot is the date and place promised to a patient. It is '
            'confirmed when staff verify the request it belongs to, so this '
            'list reads the same requests as the queue.\n\n'
            'Slot states\n\n'
            'Awaiting verification - the request is still being checked.\n\n'
            'Slot confirmed - the request is open and the slot is held.\n\n'
            'Fulfilled - the donation happened and the record is closed.',
      ),
      _ => const HelpTip(
        title: 'Removed units',
        message:
            'Every bag taken off the shelf stays on this ledger. Restoring one '
            'puts it back in stock with its original expiry date, and both '
            'actions stay in the activity log.\n\n'
            'Ledger state\n\n'
            'Removed - off the shelf, still recorded.\n\n'
            'Restored - back in stock after a restore.',
      ),
    };
  }

  /// Keep all four destinations visible, including their counts, with the
  /// tab's own help and the page actions at the right of the same line. On
  /// phones the actions drop to their own row under the tabs instead of
  /// covering a scrolling strip.
  Widget _toolbar(BuildContext context) {
    final actions = <Widget>[
      _tabHelp(),
      const SizedBox(width: TabangSpace.xs),
      IconButton(
        tooltip: 'Print report',
        onPressed: () => showPrintReport(context),
        icon: const Icon(Icons.print_outlined),
      ),
      if (widget.currentUser.role.canManageInventory) ...[
        const SizedBox(width: TabangSpace.xs),
        FilledButton.icon(
          onPressed: () => _showAddUnitDialog(context),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: TabangSpace.md),
          ),
          icon: const Icon(Icons.add, size: 16),
          label: const Text('Add unit'),
        ),
      ],
    ];
    final tabs = [
      _tabButton(context, 0, 'Blood units', _repo.units.length),
      _tabButton(context, 1, 'Requests', _repo.requests.length),
      _tabButton(
        context,
        2,
        'Booked slots',
        _repo.pendingScheduledRequests.length,
      ),
      _tabButton(
        context,
        3,
        'Removed units',
        _repo.removedUnits.where((r) => !r.restored).length,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final inline = constraints.maxWidth >= 900;
        final columns = constraints.maxWidth >= 620 ? 4 : 2;
        Widget row(int start) => Row(
          children: [
            for (int i = start; i < start + columns; i++) ...[
              if (i > start) const SizedBox(width: TabangSpace.sm),
              Expanded(child: tabs[i]),
            ],
          ],
        );
        if (inline) {
          // The four tabs share the whole row and the actions sit at the far
          // right, so no dead strip is left after "Add unit".
          return Row(
            children: [
              Expanded(child: row(0)),
              const SizedBox(width: TabangSpace.md),
              ...actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(0),
            if (columns == 2) ...[
              const SizedBox(height: TabangSpace.sm),
              row(2),
            ],
            const SizedBox(height: TabangSpace.sm),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
          ],
        );
      },
    );
  }

  Widget _tabButton(BuildContext context, int index, String label, int count) {
    final selected = _tab == index;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('inventoryTab-$index'),
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        onTap: () => setState(() => _tab = index),
        child: Container(
          constraints: const BoxConstraints(minHeight: 42),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(
            horizontal: TabangSpace.sm,
            vertical: TabangSpace.sm,
          ),
          decoration: BoxDecoration(
            color: selected ? TabangColors.crimson : context.surface,
            borderRadius: BorderRadius.circular(TabangRadius.sm),
            border: Border.all(
              color: selected ? TabangColors.crimson : context.border,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : context.textColor,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.25)
                        : context.surfaceAlt,
                    borderRadius: BorderRadius.circular(TabangRadius.pill),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : context.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The toolbar every Inventory tab leads with: one search line, then the
  /// checklists on an evenly divided grid — the same layout as the Blood Bank,
  /// User management and community Requests screens.
  ///
  /// A lone third checklist (Requests, at 540 px and up) gets its own row at
  /// the full cell width instead of hanging as a third column beside an empty
  /// fourth, and below 540 px each checklist takes a full row so the summary
  /// ("Critical +1") and count pill never have to truncate.
  Widget _filterGrid({
    required Widget search,
    required List<Widget> filters,
    Widget? trailing,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 540) {
          final odd = filters.length == 3;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TabangFilterBar(search: search, trailing: trailing),
              const SizedBox(height: TabangSpace.md),
              if (odd) ...[
                Row(
                  children: [
                    Expanded(child: filters[0]),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(child: filters[1]),
                  ],
                ),
                const SizedBox(height: TabangSpace.md),
                filters[2],
              ] else
                TabangFilterBar(filters: filters),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TabangFilterBar(search: search, trailing: trailing),
            const SizedBox(height: TabangSpace.md),
            for (var i = 0; i < filters.length; i++) ...[
              if (i > 0) const SizedBox(height: TabangSpace.md),
              filters[i],
            ],
          ],
        );
      },
    );
  }

  /// "Clear filters" beside the search while anything on this tab is active:
  /// the search text or at least one ticked checklist box. Clears both.
  Widget _clearFilters({required bool active, required VoidCallback onClear}) {
    if (!active) return const SizedBox.shrink();
    return TextButton.icon(
      key: const ValueKey('inventoryClearFilters'),
      onPressed: onClear,
      icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
      label: const Text('Clear filters'),
    );
  }

  Widget _statusLegend(UnitStatus status, String description) {
    return Tooltip(
      message: description,
      child: StatusPill(status.label, tone: toneForUnit(status), dense: true),
    );
  }

  Widget _buildUnitsTab(BuildContext context) {
    final units = _units;
    final now = DateTime.now();
    final usable = _repo.availableUnits.length;
    final records = _repo.units.length;
    final active = _activeSummary(_unitQuery, [
      _typeFilter.length,
      _statusFilter.length,
    ]);
    final selectedType = _typeFilter.length == 1 ? _typeFilter.first : null;
    final fieldStyle = TextStyle(fontSize: 13.5, color: context.textColor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Same stock wording and the same per-blood-type cards as the Donor
        // Blood Bank strip. Tapping a card ticks that type in the Blood type
        // checklist (tapping the selected card clears the ticks), and the
        // counts stay usable bags, the same figure as the Donor register,
        // Blood Bank and Overview.
        BloodTypeStockStrip(
          key: const ValueKey('inventoryUnitsSummary'),
          title: 'Usable units by blood type',
          subtitle:
              '$usable usable of $records unit records · same count as Blood '
              'Bank and the Donor register.',
          counts: {
            for (final type in BloodType.values) type: _stripCount(type),
          },
          selected: selectedType,
          onSelect: (type) => setState(() {
            _typeFilter.clear();
            if (type != null) _typeFilter.add(type);
          }),
          cardKeyPrefix: 'inventoryUnitCard',
        ),
        const SizedBox(height: TabangSpace.md),
        _filterGrid(
          search: _searchField(
            keyName: 'inventoryUnitsSearch',
            hint: 'Product, unit code, blood type or storage bay',
            controller: _unitSearch,
            query: _unitQuery,
          ),
          trailing: _clearFilters(
            active:
                _unitQuery.isNotEmpty ||
                _typeFilter.isNotEmpty ||
                _statusFilter.isNotEmpty,
            onClear: () => setState(() {
              _unitSearch.clear();
              _unitQuery = '';
              _typeFilter.clear();
              _statusFilter.clear();
            }),
          ),
          filters: [
            TabangChecklist<BloodType>(
              label: 'Blood type',
              title: 'Show by blood type',
              allLabel: 'All types',
              style: fieldStyle,
              options: [
                for (final t in BloodType.values)
                  TabangChecklistOption(value: t, label: t.label),
              ],
              selected: _typeFilter,
              onChanged: (v) => setState(
                () => _typeFilter
                  ..clear()
                  ..addAll(v),
              ),
              // Facets ignore this checklist's own ticks but follow the other
              // checklist and the search, so each row shows its slice of what
              // is currently findable.
              countFor: (value) => _unitCount(types: {value}),
              resultCount: _unitCount(types: _typeFilter),
            ),
            TabangChecklist<UnitStatus>(
              label: 'Status',
              title: 'Show by unit status',
              allLabel: 'All statuses',
              style: fieldStyle,
              options: [
                for (final s in UnitStatus.values)
                  TabangChecklistOption(value: s, label: s.label),
              ],
              selected: _statusFilter,
              onChanged: (v) => setState(
                () => _statusFilter
                  ..clear()
                  ..addAll(v),
              ),
              countFor: (value) => _unitCount(statuses: {value}),
              resultCount: _unitCount(statuses: _statusFilter),
            ),
          ],
        ),
        const SizedBox(height: TabangSpace.sm),
        // Shown once something is ticked: ticking nothing shows all bags, so
        // without a note the list would look unchanged after the first tick
        // that happens to cover everything.
        if (units.isNotEmpty) ...[
          Text(
            active.isEmpty
                ? '${units.length} unit record'
                      '${units.length == 1 ? '' : 's'} — newest collection '
                      'first.'
                : '${units.length} of $records unit records match $active.',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
          const SizedBox(height: TabangSpace.sm),
        ],
        // A compact legend with the same pills used on the cards. The full
        // status meaning lives behind the tab's "?" in the toolbar, so it is
        // not explained twice on one screen.
        Wrap(
          spacing: TabangSpace.sm,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _statusLegend(UnitStatus.available, 'Ready for allocation'),
            _statusLegend(
              UnitStatus.reserved,
              'Held for a patient or verified request',
            ),
            _statusLegend(UnitStatus.quarantined, 'Screening or safety hold'),
            _statusLegend(
              UnitStatus.expired,
              'Past shelf life and never usable',
            ),
          ],
        ),
        const SizedBox(height: TabangSpace.md),
        if (units.isEmpty)
          EmptyState(
            art: TabangArt.inventory,
            title: active.isEmpty
                ? 'No units recorded yet'
                : 'No units match $active',
            message:
                'Search by product (for example "platelets" or "plasma"), '
                'unit code, blood type or storage bay. Clear a filter to see more units.',
          )
        else
          for (final unit in units)
            Padding(
              padding: const EdgeInsets.only(bottom: TabangSpace.md),
              child: _buildUnitCard(context, unit, now),
            ),
      ],
    );
  }

  /// One inventory card: blood type chip, product and barcode up top, status
  /// and remaining shelf life, then the storage/collection facts and a slim
  /// shelf-life bar — the same card anatomy as the request and booked-slot
  /// queues, so the whole Inventory page reads as one surface.
  Widget _buildUnitCard(BuildContext context, BloodUnit unit, DateTime now) {
    final days = unit.daysUntilExpiry(now);
    final effective = unit.effectiveStatus(now);
    final expiring = days >= 0 && days <= 5 && unit.isUsableAt(now);
    final holder = unit.reservedBy == null
        ? null
        : _repo.userById(unit.reservedBy!);
    final total = unit.expiresOn.difference(unit.collectedOn);
    final remaining = unit.expiresOn.difference(now);
    final remainingFraction = total.inMinutes <= 0
        ? 0.0
        : (remaining.inMinutes / total.inMinutes).clamp(0.0, 1.0).toDouble();

    final menu = PopupMenuButton<UnitStatus>(
      tooltip: 'Change status',
      icon: Icon(Icons.more_horiz, size: 18, color: context.textMuted),
      onSelected: (status) => _repo.setUnitStatus(
        unit.barcode,
        status,
        actorId: widget.currentUser.id,
      ),
      itemBuilder: (context) => UnitStatus.values
          .where(
            (s) =>
                s != effective &&
                !(s == UnitStatus.available && unit.isExpiredAt(now)),
          )
          .map(
            (s) => PopupMenuItem(
              value: s,
              child: Text(
                'Mark ${s.label.toLowerCase()}',
                style: const TextStyle(fontSize: 14),
              ),
            ),
          )
          .toList(),
    );

    return SurfaceCard(
      onTap: () => _showUnitDetails(context, unit, now),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BloodTypeChip(unit.bloodType, size: 34),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unit.product,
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
                      'ID ${unit.barcode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontFamily: 'monospace',
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              StatusPill(
                effective.label,
                tone: toneForUnit(effective),
                dense: true,
              ),
              menu,
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          Wrap(
            spacing: TabangSpace.md,
            runSpacing: 4,
            children: [
              _unitFact(context, Icons.warehouse_outlined, unit.storageBay),
              _unitFact(
                context,
                Icons.event_outlined,
                'Collected ${formatDate(unit.collectedOn)}',
              ),
              _unitFact(
                context,
                Icons.schedule,
                unit.timeLeft(now),
                color: expiring ? TabangColors.danger : null,
              ),
            ],
          ),
          if (holder != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(
                  Icons.lock_clock_outlined,
                  size: 15,
                  color: TabangColors.info,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'Reserved for ${holder.alias} (${holder.role.label})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: context.textMuted),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: TabangSpace.sm),
          ProportionBar(
            value: remainingFraction,
            max: 1,
            color: expiring ? TabangColors.danger : TabangColors.success,
          ),
        ],
      ),
    );
  }

  Widget _unitFact(
    BuildContext context,
    IconData icon,
    String text, {
    Color? color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color ?? context.textMuted),
        const SizedBox(width: 4),
        // Facts sit in a Wrap on the unit card; Flexible keeps a long value
        // inside the card width instead of overflowing the row.
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 14, color: color ?? context.textMuted),
          ),
        ),
      ],
    );
  }

  void _showUnitDetails(BuildContext context, BloodUnit unit, DateTime now) {
    final effective = unit.effectiveStatus(now);
    final holder = unit.reservedBy == null
        ? null
        : _repo.userById(unit.reservedBy!);

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            BloodTypeChip(unit.bloodType, size: 32),
            const SizedBox(width: TabangSpace.md),
            const Expanded(child: Text('Unit details')),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(TabangSpace.md),
                  decoration: BoxDecoration(
                    color: dialogContext.surfaceAlt,
                    borderRadius: BorderRadius.circular(TabangRadius.sm),
                  ),
                  child: UnitBarcode(unit.barcode),
                ),
                const SizedBox(height: TabangSpace.lg),
                _detail(dialogContext, 'Component', unit.product),
                _detail(dialogContext, 'Status', effective.label),
                _detail(dialogContext, 'Storage', unit.storageBay),
                _detail(
                  dialogContext,
                  'Collected',
                  formatDateWithAge(unit.collectedOn, now: now),
                ),
                _detail(dialogContext, 'Expires', formatDate(unit.expiresOn)),
                _detail(dialogContext, 'Remaining', unit.timeLeft(now)),
                _detail(
                  dialogContext,
                  'Reserved by',
                  holder == null
                      ? 'No one — available for allocation'
                      : '${holder.alias} (${holder.role.label})',
                ),
                if (unit.reservedAt != null)
                  _detail(
                    dialogContext,
                    'Hold placed',
                    formatDateTime(unit.reservedAt!),
                  ),
                if (unit.reservationNote != null &&
                    unit.reservationNote!.isNotEmpty)
                  _detail(dialogContext, 'Hold note', unit.reservationNote!),
              ],
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => openBloodUnitPdf(context, unit),
            icon: Icon(
              bloodUnitPdfReady(unit)
                  ? Icons.print_outlined
                  : Icons.visibility_outlined,
              size: 16,
            ),
            label: Text(bloodUnitPrintLabel(unit)),
          ),
          if (widget.currentUser.role.canManageInventory &&
              unit.reservedBy != null)
            TextButton(
              onPressed: () {
                final ok = _repo.releaseUnit(
                  unit.barcode,
                  actorId: widget.currentUser.id,
                );
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  TabangSnackBar(
                    content: Text(
                      ok
                          ? '${unit.barcode} released back to available stock.'
                          : 'Could not release ${unit.barcode}.',
                    ),
                  ),
                );
              },
              child: const Text('Release to stock'),
            ),
          if (widget.currentUser.role.canManageInventory)
            TextButton(
              onPressed: () {
                final ok = _repo.removeBloodUnit(
                  unit.barcode,
                  actorId: widget.currentUser.id,
                );
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  TabangSnackBar(
                    content: Text(
                      ok
                          ? '${unit.barcode} removed from the ledger.'
                          : 'Could not remove ${unit.barcode}.',
                    ),
                    action: ok
                        ? SnackBarAction(
                            label: 'Undo',
                            onPressed: () {
                              final restored = _repo.restoreRemovedUnit(
                                unit.barcode,
                                actorId: widget.currentUser.id,
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                TabangSnackBar(
                                  content: Text(
                                    restored
                                        ? '${unit.barcode} restored to stock.'
                                        : 'Could not restore ${unit.barcode}.',
                                  ),
                                ),
                              );
                            },
                          )
                        : null,
                  ),
                );
              },
              style: TextButton.styleFrom(foregroundColor: TabangColors.danger),
              child: const Text('Remove unit'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _detail(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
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

  Widget _buildRequestsTab(BuildContext context) {
    // Same queue and order as the Operations map panel, so the two lists can
    // never disagree about which requests are open.
    final all = _repo.staffRequestQueue;
    final requests = _requests;
    final active = _activeSummary(_requestQuery, [
      _requestTypeFilter.length,
      _requestStatusFilter.length,
      _requestUrgencyFilter.length,
    ]);
    final fieldStyle = TextStyle(fontSize: 13.5, color: context.textColor);

    final canAct = widget.currentUser.role.canFulfillRequests;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _filterGrid(
          search: _searchField(
            keyName: 'inventoryRequestsSearch',
            hint: 'Patient name, patient number, request ID or hospital',
            controller: _requestSearch,
            query: _requestQuery,
          ),
          trailing: _clearFilters(
            active:
                _requestQuery.isNotEmpty ||
                _requestTypeFilter.isNotEmpty ||
                _requestStatusFilter.isNotEmpty ||
                _requestUrgencyFilter.isNotEmpty,
            onClear: () => setState(() {
              _requestSearch.clear();
              _requestQuery = '';
              _requestTypeFilter.clear();
              _requestStatusFilter.clear();
              _requestUrgencyFilter.clear();
            }),
          ),
          filters: [
            TabangChecklist<BloodType>(
              label: 'Blood type',
              title: 'Show by blood type',
              allLabel: 'All types',
              style: fieldStyle,
              options: [
                for (final t in BloodType.values)
                  TabangChecklistOption(value: t, label: t.label),
              ],
              selected: _requestTypeFilter,
              onChanged: (v) => setState(
                () => _requestTypeFilter
                  ..clear()
                  ..addAll(v),
              ),
              // Each checklist counts its rows with the search and the OTHER
              // checklists applied, so every row answers "how many would I see
              // if I ticked only this?".
              countFor: (value) => _requestCount(types: {value}),
              resultCount: _requestCount(types: _requestTypeFilter),
            ),
            TabangChecklist<RequestUrgency>(
              label: 'Urgency',
              title: 'Show by urgency',
              allLabel: 'All urgencies',
              style: fieldStyle,
              options: [
                for (final u in RequestUrgency.values)
                  TabangChecklistOption(value: u, label: u.label),
              ],
              selected: _requestUrgencyFilter,
              onChanged: (v) => setState(
                () => _requestUrgencyFilter
                  ..clear()
                  ..addAll(v),
              ),
              countFor: (value) => _requestCount(urgencies: {value}),
              resultCount: _requestCount(urgencies: _requestUrgencyFilter),
            ),
            TabangChecklist<RequestStatus>(
              label: 'Status',
              title: 'Show by status',
              allLabel: 'All statuses',
              style: fieldStyle,
              options: [
                for (final s in RequestStatus.values)
                  TabangChecklistOption(value: s, label: s.label),
              ],
              selected: _requestStatusFilter,
              onChanged: (v) => setState(
                () => _requestStatusFilter
                  ..clear()
                  ..addAll(v),
              ),
              countFor: (value) => _requestCount(statuses: {value}),
              resultCount: _requestCount(statuses: _requestStatusFilter),
            ),
          ],
        ),
        const SizedBox(height: TabangSpace.md),
        Text(
          active.isEmpty
              ? 'Cards show the patient name and number. Tap one for '
                    'documents and donor responses.'
              : '${requests.length} of ${all.length} requests match $active. '
                    'Cards show the patient name and number. Tap one for '
                    'documents and donor responses.',
          style: TextStyle(fontSize: 13, height: 1.5, color: context.textMuted),
        ),
        const SizedBox(height: TabangSpace.md),
        if (requests.isEmpty)
          EmptyState(
            art: TabangArt.requests,
            title: active.isEmpty
                ? 'No requests recorded yet'
                : 'No requests match $active',
            message:
                'Search by patient name, patient number (for example '
                '"Patient 209"), request ID or hospital. Clear a filter to see more requests.',
          )
        else
          for (final request in requests)
            Padding(
              key: request.id == _focusRequestId ? _focusKey : null,
              padding: const EdgeInsets.only(bottom: TabangSpace.md),
              child: _buildRequestCard(
                context,
                request,
                canAct: canAct,
                highlighted: request.id == _focusRequestId,
              ),
            ),
      ],
    );
  }

  /// One request card, shared with the community board, the staff map and the
  /// Overview so the queue reads like the rest of the app. The slot, request id
  /// and requester stay in the click-through record; the card keeps only the
  /// facts needed to scan.
  Widget _buildRequestCard(
    BuildContext context,
    BloodRequest request, {
    required bool canAct,
    bool highlighted = false,
  }) {
    final requester = _repo.userById(request.requesterId);
    return RequestListCard(
      request: request,
      requester: requester,
      showPatientName: true,
      showFacts: true,
      highlighted: highlighted,
      onTap: () => _showRequestDetails(context, request),
      onTapHint: 'Open request details',
      actions: requestReviewActions(
        context,
        request,
        canAct: canAct,
        onReject: () => showRejectRequestDialog(
          context,
          request,
          actor: widget.currentUser,
        ),
        onVerify: () => showVerifyRequestDialog(
          context,
          request,
          actor: widget.currentUser,
        ),
        onFulfil: () => _fulfilRequest(context, request),
      ),
    );
  }

  /// The full record behind a request or booked-slot row.
  ///
  /// Rows stay a one-glance queue entry; opening one brings up everything the
  /// chapter knows about the request, including every attached file through the
  /// shared [RequestDocumentList] viewer and every donor response with its
  /// status. Staff verification runs from here through
  /// [showVerifyRequestDialog] and [showRejectRequestDialog], and staff can
  /// close the request out with the map's `Mark fulfilled` action — the same
  /// dialogs and action the Operations map uses, so the app keeps one flow.
  /// Both the Requests tab and the Booked-slots tab open this one dialog.
  void _showRequestDetails(
    BuildContext context,
    BloodRequest request, {
    bool bookedSlot = false,
  }) {
    final responses = _repo.responsesFor(request.id);
    final requester = _repo.userById(request.requesterId);
    final canAct = widget.currentUser.role.canFulfillRequests;

    // Compact footer buttons: full-size dialog buttons wrapped into a tall
    // right-aligned column on phones, which pushed the content out of view.
    final footerFilled = FilledButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            BloodTypeChip(request.bloodType, size: 32),
            const SizedBox(width: TabangSpace.md),
            Expanded(child: Text('Request ${request.id}')),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    StatusPill(
                      request.urgency.label,
                      tone: toneForUrgency(request.urgency),
                      dense: true,
                    ),
                    StatusPill(
                      request.status.label,
                      tone: toneForRequest(request.status),
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: TabangSpace.md),
                // Staff read the patient's name first; the tokenized
                // reference stays beside it as the extra look-up key the
                // public board uses.
                _detail(
                  dialogContext,
                  'Patient',
                  request.hasPatientName
                      ? '${request.staffPatientLabel} · ref. ${request.patientAlias}'
                      : request.patientAlias,
                ),
                _detail(
                  dialogContext,
                  'Need',
                  '${request.bloodType.label} · ${request.component.label} · '
                      '${request.unitsNeeded} unit'
                      '${request.unitsNeeded == 1 ? '' : 's'}',
                ),
                _detail(
                  dialogContext,
                  'Urgency',
                  '${request.urgency.label} · ${request.urgency.detail}',
                ),
                _detail(dialogContext, 'Hospital', request.hospital),
                _detail(dialogContext, 'Barangay', request.barangay),
                _detail(dialogContext, 'Source', request.source.label),
                _detail(
                  dialogContext,
                  'Requested',
                  formatDateTime(request.createdAt),
                ),
                _detail(
                  dialogContext,
                  'Requested by',
                  requester?.alias ?? 'Unknown requester',
                ),
                if (request.scheduledFor != null)
                  _detail(
                    dialogContext,
                    'Booked slot',
                    formatDateTime(request.scheduledFor!),
                  ),
                if (request.assignedUnitIds.isNotEmpty)
                  _detail(
                    dialogContext,
                    'Held units',
                    request.assignedUnitIds.join(', '),
                  ),
                const SizedBox(height: TabangSpace.xs),
                // Always render the shared document list, even when nothing was
                // uploaded: the widget's "No documents attached." line tells
                // staff the verification packet is empty, and seeded or
                // uploaded files open full size from here.
                _sectionTitle(
                  dialogContext,
                  'Attached documents',
                  count: request.documents.length,
                ),
                const SizedBox(height: 4),
                RequestDocumentList(
                  documents: request.documents,
                  dense: true,
                  allowPrint: true,
                ),
                const SizedBox(height: TabangSpace.md),
                _sectionTitle(
                  dialogContext,
                  'Donor responses',
                  count: responses.isEmpty ? null : responses.length,
                ),
                const SizedBox(height: 4),
                if (responses.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: TabangSpace.sm,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: dialogContext.surfaceAlt,
                      borderRadius: BorderRadius.circular(TabangRadius.xs),
                    ),
                    child: Text(
                      request.source == RequestSource.bloodBank
                          ? 'Blood-bank requests are processed by staff and do '
                                'not collect donor offers.'
                          : 'No donor has responded yet.',
                      style: TextStyle(
                        fontSize: 15,
                        color: dialogContext.textMuted,
                      ),
                    ),
                  )
                else
                  for (final response in responses)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: TabangSpace.sm,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: dialogContext.surfaceAlt,
                        borderRadius: BorderRadius.circular(TabangRadius.xs),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: UserMention(
                                  userId: response.donorId,
                                  fallback: response.donorAlias,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: dialogContext.textColor,
                                  ),
                                ),
                              ),
                              StatusPill(
                                response.status.label,
                                tone: response.status == ResponseStatus.selected
                                    ? Tone.success
                                    : response.status == ResponseStatus.declined
                                    ? Tone.neutral
                                    : Tone.warning,
                                dense: true,
                              ),
                            ],
                          ),
                          if (response.message != null &&
                              response.message!.trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                response.message!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: dialogContext.textMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                if (request.staffFulfilmentNote != null) ...[
                  const SizedBox(height: TabangSpace.md),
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
                  _detail(dialogContext, 'Review note', request.reviewNote!),
                if (request.note != null && request.note!.trim().isNotEmpty)
                  _detail(dialogContext, 'Note', request.note!),
              ],
            ),
          ),
        ),
        actions: [
          RequestDialogActions(
            width: 460,
            printAction: TextButton.icon(
              onPressed: () => openBloodRequestPdf(
                context,
                request,
                requester: requester,
                bookedSlot: bookedSlot,
              ),
              style: RequestDialogActions.textStyle,
              icon: Icon(
                bloodRequestPdfReady(
                      request,
                      requester: requester,
                      bookedSlot: bookedSlot,
                    )
                    ? Icons.print_outlined
                    : Icons.visibility_outlined,
                size: 16,
              ),
              label: Text(
                bloodRequestPrintLabel(
                  request,
                  requester: requester,
                  bookedSlot: bookedSlot,
                ),
              ),
            ),
            onRequester: requester == null
                ? null
                : () => showUserRecordDialog(dialogContext, requester),
            onReject: canAct && request.canBeRejected
                ? () {
                    Navigator.pop(dialogContext);
                    showRejectRequestDialog(
                      context,
                      request,
                      actor: widget.currentUser,
                    );
                  }
                : null,
            primary:
                canAct && (request.isAwaitingReview || request.canBeFulfilled)
                ? FilledButton(
                    style: footerFilled,
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      if (request.isAwaitingReview) {
                        showVerifyRequestDialog(
                          context,
                          request,
                          actor: widget.currentUser,
                        );
                      } else {
                        _fulfilRequest(context, request);
                      }
                    },
                    child: Text(
                      request.isAwaitingReview
                          ? 'Verify and open'
                          : 'Mark fulfilled',
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  /// Small bold heading with an optional count badge, used inside dialogs so
  /// sections read the same on every detail sheet.
  Widget _sectionTitle(BuildContext context, String label, {int? count}) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    return Row(
      children: [
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
              color: context.isDark
                  ? accent.withValues(alpha: 0.18)
                  : TabangColors.crimsonSoft.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Closes out a request once the donation is recorded — the same action the
  /// Operations map offers from its request card.
  void _fulfilRequest(BuildContext context, BloodRequest request) {
    final ok = _repo.markRequestFulfilled(
      request.id,
      actorId: widget.currentUser.id,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          ok
              ? 'Request ${request.id} marked fulfilled.'
              : request.staffFulfilmentNote ??
                    'Request ${request.id} cannot be fulfilled in its current '
                        'state.',
        ),
        duration: const Duration(seconds: 6),
        action: ok
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () => _repo.reopenFulfilledRequest(
                  request.id,
                  actorId: widget.currentUser.id,
                ),
              )
            : null,
      ),
    );
  }

  /// The removed-units ledger: every deletion stays visible and reversible.
  Widget _buildRemovedUnitsTab(BuildContext context) {
    final all = _repo.removedUnits;
    final records = _removedRecords;
    final active = _activeSummary(_removedQuery, [
      _removedRestoredFilter.length,
    ]);
    final fieldStyle = TextStyle(fontSize: 13.5, color: context.textColor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _filterGrid(
          search: _searchField(
            keyName: 'inventoryRemovedSearch',
            hint: 'Unit code, product, blood type, storage bay or removed by',
            controller: _removedSearch,
            query: _removedQuery,
          ),
          trailing: _clearFilters(
            active:
                _removedQuery.isNotEmpty || _removedRestoredFilter.isNotEmpty,
            onClear: () => setState(() {
              _removedSearch.clear();
              _removedQuery = '';
              _removedRestoredFilter.clear();
            }),
          ),
          filters: [
            TabangChecklist<bool>(
              label: 'Ledger state',
              title: 'Show by ledger state',
              allLabel: 'All records',
              style: fieldStyle,
              options: const [
                TabangChecklistOption(value: false, label: 'Removed'),
                TabangChecklistOption(value: true, label: 'Restored'),
              ],
              selected: _removedRestoredFilter,
              onChanged: (v) => setState(
                () => _removedRestoredFilter
                  ..clear()
                  ..addAll(v),
              ),
              countFor: (value) => _removedCount(restored: {value}),
              resultCount: _removedCount(restored: _removedRestoredFilter),
            ),
          ],
        ),
        if (records.isNotEmpty) ...[
          const SizedBox(height: TabangSpace.sm),
          Text(
            active.isEmpty
                ? '${records.length} record${records.length == 1 ? '' : 's'} '
                      'on the removal ledger.'
                : '${records.length} of ${all.length} records match $active.',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
        ],
        const SizedBox(height: TabangSpace.md),
        Text(
          'Every removal is recorded and can be undone. Restoring a bag puts '
          'it back on the shelf with its original expiry date. Both actions stay in '
          'the activity log.',
          style: TextStyle(fontSize: 13, height: 1.5, color: context.textMuted),
        ),
        const SizedBox(height: TabangSpace.md),
        if (all.isEmpty)
          const EmptyState(
            art: TabangArt.inventory,
            title: 'No removed units',
            message: 'Bags removed from the ledger appear here, with a restore action.',
          )
        else if (records.isEmpty)
          EmptyState(
            art: TabangArt.inventory,
            title: 'No records match $active',
            message:
                'Search by unit code, product (for example "platelets"), '
                'blood type or who removed it. Clear the state filter to see more entries.',
          )
        else
          for (final record in records)
            Padding(
              padding: const EdgeInsets.only(bottom: TabangSpace.md),
              child: SurfaceCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        BloodTypeChip(record.unit.bloodType, size: 34),
                        const SizedBox(width: TabangSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              UnitBarcode(record.unit.barcode),
                              const SizedBox(height: 4),
                              Text(
                                '${record.unit.component.label} · '
                                '${record.unit.storageBay} · expires '
                                '${formatDate(record.unit.expiresOn)}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: context.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: TabangSpace.sm),
                        StatusPill(
                          record.restored ? 'Restored' : 'Removed',
                          tone: record.restored ? Tone.success : Tone.warning,
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: TabangSpace.sm),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      children: [
                        Icon(Icons.history, size: 16, color: context.textMuted),
                        Text(
                          'Removed ${formatDateTime(record.removedAt)} by',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.textMuted,
                          ),
                        ),
                        UserMention(
                          userId: record.removedById,
                          fallback: 'chapter staff',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (!record.restored &&
                        widget.currentUser.role.canManageInventory) ...[
                      const SizedBox(height: TabangSpace.sm),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: () {
                            final ok = _repo.restoreRemovedUnit(
                              record.unit.barcode,
                              actorId: widget.currentUser.id,
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              TabangSnackBar(
                                content: Text(
                                  ok
                                      ? '${record.unit.barcode} restored to stock.'
                                      : 'Could not restore ${record.unit.barcode}. '
                                            'Its barcode may already be in use.',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.undo, size: 16),
                          label: const Text('Restore to stock'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
      ],
    );
  }

  /// Booked blood-bank slots now belong to requests.
  ///
  /// The old separate appointment queue duplicated the request record: both
  /// described one scheduled blood need. This view reads the same requests and
  /// confirms a slot when staff verify its request.
  Widget _buildBookedSlotsTab(BuildContext context) {
    final all = _repo.scheduledRequests;
    final requests = _slots;
    final active = _activeSummary(_slotQuery, [
      _slotTypeFilter.length,
      _slotFilter.length,
    ]);
    final fieldStyle = TextStyle(fontSize: 13.5, color: context.textColor);
    final pending = all.where((r) => r.isAwaitingReview).length;
    final fulfilled = all
        .where((r) => r.status == RequestStatus.fulfilled)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _filterGrid(
          search: _searchField(
            keyName: 'inventorySlotsSearch',
            hint: 'Patient name, patient number, request ID or date',
            controller: _slotSearch,
            query: _slotQuery,
          ),
          trailing: _clearFilters(
            active:
                _slotQuery.isNotEmpty ||
                _slotTypeFilter.isNotEmpty ||
                _slotFilter.isNotEmpty,
            onClear: () => setState(() {
              _slotSearch.clear();
              _slotQuery = '';
              _slotTypeFilter.clear();
              _slotFilter.clear();
            }),
          ),
          filters: [
            TabangChecklist<BloodType>(
              label: 'Blood type',
              title: 'Show by blood type',
              allLabel: 'All types',
              style: fieldStyle,
              options: [
                for (final t in BloodType.values)
                  TabangChecklistOption(value: t, label: t.label),
              ],
              selected: _slotTypeFilter,
              onChanged: (v) => setState(
                () => _slotTypeFilter
                  ..clear()
                  ..addAll(v),
              ),
              countFor: (value) => _slotCount(types: {value}),
              resultCount: _slotCount(types: _slotTypeFilter),
            ),
            TabangChecklist<_SlotFilter>(
              label: 'Slot state',
              title: 'Show by slot state',
              allLabel: 'All slots',
              style: fieldStyle,
              options: [
                for (final f in _SlotFilter.values)
                  TabangChecklistOption(value: f, label: f.label),
              ],
              selected: _slotFilter,
              onChanged: (v) => setState(
                () => _slotFilter
                  ..clear()
                  ..addAll(v),
              ),
              countFor: (value) => _slotCount(states: {value}),
              resultCount: _slotCount(states: _slotFilter),
            ),
          ],
        ),
        if (requests.isNotEmpty && active.isNotEmpty) ...[
          const SizedBox(height: TabangSpace.sm),
          Text(
            '${requests.length} of ${all.length} booked slots match $active.',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
        ],
        const SizedBox(height: TabangSpace.md),
        Text(
          pending == 0
              ? 'All booked slots are confirmed. Staff verify a request and '
                    'its slot together.'
              : '$pending booked slot${pending == 1 ? '' : 's'} still need '
                    'verification. Opening a request confirms both its files '
                    'and its slot.',
          style: TextStyle(fontSize: 13, height: 1.5, color: context.textMuted),
        ),
        if (fulfilled > 0) ...[
          const SizedBox(height: 2),
          Text(
            '$fulfilled fulfilled slot${fulfilled == 1 ? '' : 's'} on record — '
            'select Fulfilled under Slot state to review or reopen them.',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: context.textMuted,
            ),
          ),
        ],
        const SizedBox(height: TabangSpace.md),
        if (all.isEmpty)
          const EmptyState(
            art: TabangArt.requests,
            title: 'No booked slots',
            message:
                'Requester slots appear here once someone submits a request.',
          )
        else if (requests.isEmpty)
          EmptyState(
            art: TabangArt.requests,
            title: 'No slots match $active',
            message:
                'Search by patient name, patient number or request ID, or '
                'clear a filter to see more slots.',
          )
        else
          for (final request in requests)
            Padding(
              padding: const EdgeInsets.only(bottom: TabangSpace.md),
              child: _buildBookedSlotCard(context, request),
            ),
      ],
    );
  }

  Widget _buildBookedSlotCard(BuildContext context, BloodRequest request) {
    final requester = _repo.userById(request.requesterId);
    final pending = request.isAwaitingReview;
    final fulfilled = request.status == RequestStatus.fulfilled;
    final canAct = widget.currentUser.role.canFulfillRequests;
    final (label, tone) = fulfilled
        ? ('Fulfilled', Tone.success)
        : pending
        ? ('Awaiting verification', Tone.warning)
        : ('Slot confirmed', Tone.success);
    return SurfaceCard(
      onTap: () => _showRequestDetails(context, request, bookedSlot: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final identity = Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BloodTypeChip(request.bloodType, size: 34),
                  const SizedBox(width: TabangSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Staff work from the patient's name; the patient
                        // number stays beside it as the shared reference.
                        Text(
                          request.staffPatientLabel,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: context.textColor,
                          ),
                        ),
                        Text(
                          '${request.hasPatientName ? '${request.patientAlias} · ' : ''}'
                          '${request.component.label} · '
                          '${request.unitsNeeded} unit'
                          '${request.unitsNeeded == 1 ? '' : 's'} · '
                          '${request.hospital}',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: context.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
              final status = StatusPill(label, tone: tone, dense: true);
              // On narrow cards the pill sits under the identity so its full
              // label always has the card width; sharing the top row squeezed
              // "Awaiting verification" into an ellipsis.
              if (constraints.maxWidth < 380) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    identity,
                    const SizedBox(height: TabangSpace.sm),
                    status,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: identity),
                  const SizedBox(width: TabangSpace.sm),
                  status,
                ],
              );
            },
          ),
          const SizedBox(height: TabangSpace.sm),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.event_available_outlined,
                    size: 18,
                    color: TabangColors.crimson,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      request.scheduledFor == null
                          ? 'No slot booked'
                          : formatDateTime(request.scheduledFor!),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                request.id,
                style: TextStyle(fontSize: 13, color: context.textMuted),
              ),
              UserMention(
                userId: request.requesterId,
                fallback: requester?.alias,
                style: TextStyle(fontSize: 13, color: context.textMuted),
              ),
            ],
          ),
          if (canAct) ...[
            const SizedBox(height: TabangSpace.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: fulfilled
                  ? OutlinedButton.icon(
                      onPressed: () => _reopenRequest(context, request),
                      icon: const Icon(Icons.undo, size: 16),
                      label: const Text('Reopen (undo fulfilled)'),
                    )
                  : pending
                  ? FilledButton(
                      onPressed: () => _showRequestDetails(
                        context,
                        request,
                        bookedSlot: true,
                      ),
                      child: const Text('Review slot'),
                    )
                  : request.canBeFulfilled
                  ? OutlinedButton(
                      onPressed: () => _fulfilRequest(context, request),
                      child: const Text('Mark fulfilled'),
                    )
                  // Slot confirmed but the requester has not chosen a donor yet:
                  // a donor-network request can only be fulfilled once Matched.
                  // Without this the card looked broken — a status with no
                  // action at all.
                  : TextButton.icon(
                      onPressed: () => _showRequestDetails(
                        context,
                        request,
                        bookedSlot: true,
                      ),
                      icon: const Icon(Icons.hourglass_empty, size: 16),
                      label: const Text('Awaiting donor'),
                    ),
            ),
          ],
        ],
      ),
    );
  }

  /// Reverses a mistaken fulfilment from the Booked-slots list, mirroring the
  /// Undo on the fulfil snackbar.
  void _reopenRequest(BuildContext context, BloodRequest request) {
    final ok = _repo.reopenFulfilledRequest(
      request.id,
      actorId: widget.currentUser.id,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          ok
              ? 'Request ${request.id} reopened — no longer fulfilled.'
              : 'Request ${request.id} could not be reopened.',
        ),
        duration: const Duration(seconds: 6),
        action: ok
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () => _repo.markRequestFulfilled(
                  request.id,
                  actorId: widget.currentUser.id,
                ),
              )
            : null,
      ),
    );
  }

  /// Receive a new bag. Expiry is derived from the component shelf life, so
  /// staff cannot enter an impossible date.
  void _showAddUnitDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => _AddUnitDialog(
        actorId: widget.currentUser.id,
        onAdded: (unit) {
          if (unit == null || !context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            TabangSnackBar(
              content: Text(
                '${unit.barcode} added — expires '
                '${formatDate(unit.expiresOn)}.',
              ),
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  final removed = _repo.removeBloodUnit(
                    unit.barcode,
                    actorId: widget.currentUser.id,
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    TabangSnackBar(
                      content: Text(
                        removed
                            ? '${unit.barcode} removed again.'
                            : 'Could not undo the addition.',
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Dialog that collects a new bag and calls [TabangRepository.addBloodUnit].
class _AddUnitDialog extends StatefulWidget {
  const _AddUnitDialog({required this.actorId, required this.onAdded});

  final String actorId;
  final ValueChanged<BloodUnit?> onAdded;

  @override
  State<_AddUnitDialog> createState() => _AddUnitDialogState();
}

class _AddUnitDialogState extends State<_AddUnitDialog> {
  final TabangRepository _repo = TabangRepository.instance;
  final TextEditingController _bay = TextEditingController();
  final TextEditingController _barcode = TextEditingController();

  BloodType _type = BloodType.oPos;
  BloodComponent _component = BloodComponent.packedRbc;
  DateTime _collected = DateTime.now();

  DateTime get _expires => _collected.add(
    Duration(days: TabangRepository.shelfLifeDays[_component] ?? 42),
  );

  @override
  void dispose() {
    _bay.dispose();
    _barcode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add blood unit'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TabangDropdown<BloodType>(
                initialValue: _type,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Blood type',
                  isDense: true,
                ),
                items: BloodType.values
                    .map(
                      (t) => DropdownMenuItem(value: t, child: Text(t.label)),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _type = v ?? _type),
              ),
              const SizedBox(height: TabangSpace.md),
              TabangDropdown<BloodComponent>(
                initialValue: _component,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Component',
                  isDense: true,
                ),
                items: BloodComponent.values
                    .map(
                      (c) => DropdownMenuItem(value: c, child: Text(c.label)),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _component = v ?? _component),
              ),
              const SizedBox(height: TabangSpace.md),
              TextField(
                controller: _bay,
                decoration: const InputDecoration(
                  labelText: 'Storage bay',
                  hintText: 'e.g. Fridge A · Shelf 2',
                  isDense: true,
                ),
              ),
              const SizedBox(height: TabangSpace.md),
              TextField(
                controller: _barcode,
                decoration: const InputDecoration(
                  labelText: 'Barcode (optional — generated when blank)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: TabangSpace.md),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Collected on'),
                subtitle: Text(formatDate(_collected)),
                trailing: TextButton(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _collected,
                      firstDate: DateTime.now().subtract(
                        const Duration(days: 2),
                      ),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) setState(() => _collected = picked);
                  },
                  child: const Text('Change'),
                ),
              ),
              Text(
                'Expires ${formatDate(_expires)} '
                '(${TabangRepository.shelfLifeDays[_component]} days shelf life)',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final unit = _repo.addBloodUnit(
              actorId: widget.actorId,
              bloodType: _type,
              component: _component,
              storageBay: _bay.text,
              collectedOn: _collected,
              barcode: _barcode.text,
            );
            if (unit == null) {
              ScaffoldMessenger.of(context).showSnackBar(
                const TabangSnackBar(
                  content: Text(
                    'Could not add the unit — check the barcode and that your '
                    'role can manage inventory.',
                  ),
                ),
              );
              return;
            }
            widget.onAdded(unit);
            Navigator.pop(context);
          },
          child: const Text('Add to stock'),
        ),
      ],
    );
  }
}
