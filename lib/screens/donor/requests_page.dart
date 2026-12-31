import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../core/eligibility.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/layout.dart';
import '../../widgets/blood_request_dialog.dart';
import '../../widgets/common.dart';
import '../../widgets/filter_bar.dart';
import '../../widgets/illustrations.dart';
import '../../widgets/photo.dart';
import '../../widgets/request_document_list.dart';
import '../../widgets/tabang_checklist.dart';

/// Blood request board.
///
/// This is the request half of the workflow described on p.21 of the paper.
/// Recipients post a need; the app checks whether compatible stock exists and
/// offers a blood-bank submission or a donor-network post. Donors see only
/// donor-network requests they are component-compatible with and eligible to
/// serve. A response is an offer, not a fulfilled unit: the requester selects a
/// donor, a private coordination thread is created, and only staff can mark the
/// request fulfilled after the donation is recorded.
/// Every community-side role sees the same three segments: the requests they
/// posted themselves, the wider community board, and the donation side. Only
/// registered donors can join a drive list; community and recipient accounts
/// still see the drive schedule with an invitation to register as donors.
enum _RequestsTab { serve, mine, drives }

/// Request tab strip. Selected segments use the crimson brand tint like the
/// other selected controls (not the theme's teal secondary container), and the
/// strip fills the row so its segments line up with the cards beneath it.
ButtonStyle _requestTabStyle(BuildContext context) {
  final accent = Theme.of(context).colorScheme.primary;
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(TabangRadius.sm),
  );
  return ButtonStyle(
    visualDensity: VisualDensity.compact,
    minimumSize: const WidgetStatePropertyAll(Size(0, 42)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 6)),
    shape: WidgetStatePropertyAll(shape),
    side: WidgetStateProperty.resolveWith(
      (states) => BorderSide(
        color: states.contains(WidgetState.selected) ? accent : context.border,
        width: 1.2,
      ),
    ),
    backgroundColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? accent.withValues(alpha: .10)
          : context.surface,
    ),
    foregroundColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.selected) ? accent : context.textColor,
    ),
    textStyle: WidgetStateProperty.resolveWith(
      (states) => TextStyle(
        fontSize: 13.5,
        fontWeight: states.contains(WidgetState.selected)
            ? FontWeight.w800
            : FontWeight.w600,
      ),
    ),
  );
}

/// Shrinks a segment label rather than clipping it when three tabs share a
/// narrow phone.
class _RequestTabLabel extends StatelessWidget {
  const _RequestTabLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(label, softWrap: false));
}

class RequestsPage extends StatefulWidget {
  const RequestsPage({
    super.key,
    required this.user,
    this.onOpenDonorHub,
    this.focusRequestId,
    this.focusRequestToken = 0,
  });

  final AppUser user;

  /// Opens Donor Hub, where the donor form and verification live.
  final VoidCallback? onOpenDonorHub;

  /// When set, the board scrolls to and highlights this request once it is
  /// laid out — the map's "Open in Requests" hand-off.
  final String? focusRequestId;

  /// Bumped by the shell on every hand-off. A counter rather than only the id
  /// so tapping the same request twice still scrolls back to it after the
  /// first highlight has cleared.
  final int focusRequestToken;

  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  final TabangRepository _repo = TabangRepository.instance;

  /// Urgencies ticked in the Urgency checklist. An empty set is "no filter":
  /// every urgency is shown.
  final Set<RequestUrgency> _urgencyFilter = <RequestUrgency>{};

  /// Lifecycle states ticked in the State checklist (Awaiting verification,
  /// Open, Matched and the closed records). The board lists verified community
  /// requests; a user's own unverified submissions stay in Mine, and staff
  /// review them in Operations. The checklist still lets the requester narrow
  /// their own records. Empty means every state.
  final Set<RequestStatus> _statusFilter = <RequestStatus>{};

  /// Three tabs for every community-side role: the reader's own requests
  /// (the default), the wider board they can serve or follow, and the
  /// donation side (drives, eligibility, what to bring).
  bool _compatibleOnly = false;
  _RequestsTab _tab = _RequestsTab.mine;

  /// The request currently highlighted as the jump target.
  String? _focusRequestId;

  final GlobalKey _focusKey = GlobalKey();

  /// Clears the transient crimson outline once the user has had time to see
  /// where they landed. Without this the first jump target stayed outlined
  /// forever, even after another request was opened.
  Timer? _focusClearTimer;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    // A page created with a request already focused (map hand-off) must land
    // on the tab that actually holds that request, not the default one.
    _beginFocus(widget.focusRequestId);
  }

  @override
  void dispose() {
    _focusClearTimer?.cancel();
    _repo.removeListener(_refresh);
    super.dispose();
  }

  @override
  void didUpdateWidget(RequestsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRequestToken != oldWidget.focusRequestToken) {
      _beginFocus(widget.focusRequestId);
    }
  }

  /// Makes the focused request visible before scrolling: filters may hide it,
  /// and a donor's own request lives on the Mine tab instead of the community
  /// serve list.
  void _beginFocus(String? requestId) {
    _focusClearTimer?.cancel();
    if (requestId == null) {
      _focusRequestId = null;
      return;
    }
    _focusRequestId = requestId;
    _compatibleOnly = false;
    _urgencyFilter.clear();
    _statusFilter.clear();
    final request = _requestById(requestId);
    if (request != null) {
      _tab = request.requesterId == _user.id
          ? _RequestsTab.mine
          : _RequestsTab.serve;
    }
    _scheduleFocusScroll();
  }

  BloodRequest? _requestById(String id) {
    for (final request in _repo.requests) {
      if (request.id == id) return request;
    }
    return null;
  }

  void _scheduleFocusScroll() {
    // The list is lazy, so the target card may not exist on the first frame.
    // `cacheExtent` builds it when a focus is active; a second post-frame pass
    // covers the frame where that extent has only just been applied.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToFocus();
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToFocus());
    });
    _focusClearTimer = Timer(const Duration(milliseconds: 2800), () {
      if (!mounted || _focusRequestId == null) return;
      setState(() => _focusRequestId = null);
    });
  }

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

  AppUser get _user => _repo.userById(widget.user.id) ?? widget.user;

  bool get _isDonor => _user.role == UserRole.donor;

  /// True while the donation side (drives) is the selected segment.
  bool get _onDrives => _tab == _RequestsTab.drives;

  /// True while the board is showing the reader's own requests.
  bool get _showingOwn => _tab == _RequestsTab.mine;

  List<BloodRequest> get _baseRequests {
    final own = _repo.requests
        .where((r) => r.requesterId == _user.id)
        .toList(growable: false);
    if (_tab == _RequestsTab.mine) return own;
    // Other requests is the wider board. Show compatible only narrows it for
    // donors, the only role that can answer a request. A map card's "Open in
    // Requests" hand-off sets the segment so it always lands on a card.
    return _repo.communityRequests
        .where(
          (r) =>
              r.requesterId != _user.id &&
              (!_isDonor || !_compatibleOnly || _compatible(r)),
        )
        .toList();
  }

  /// Result count for a filter combination. A `null` set uses the checklist's
  /// current selection, so leaving one out gives that checklist's facet counts
  /// (candidate option × the other checklist as it stands). An empty set is
  /// "no filter", matching what the board shows.
  int _requestCount({
    Set<RequestUrgency>? urgencies,
    Set<RequestStatus>? statuses,
  }) {
    final urgency = urgencies ?? _urgencyFilter;
    final status = statuses ?? _statusFilter;
    return _baseRequests.where((r) {
      if (urgency.isNotEmpty && !urgency.contains(r.urgency)) return false;
      if (status.isNotEmpty && !status.contains(r.status)) return false;
      return true;
    }).length;
  }

  List<BloodRequest> get _visible {
    var list = _baseRequests;

    if (_urgencyFilter.isNotEmpty) {
      list = list.where((r) => _urgencyFilter.contains(r.urgency)).toList();
    }
    if (_statusFilter.isNotEmpty) {
      list = list.where((r) => _statusFilter.contains(r.status)).toList();
    }
    // Priority order: critical, then urgent, then routine; longest-waiting
    // first inside each band.
    return _repo.prioritizedRequests(list);
  }

  /// Page title, the urgency/state guide and the New request action.
  ///
  /// On a phone the guide sits at the right end of the title row and the
  /// action gets a full-width row of its own underneath. Putting the two side
  /// by side left a stray "?" floating to the left of the button with empty
  /// space to its right, and the pair did not fit beside the title. On a wider
  /// window both stay at the right of the title row.
  Widget _buildHeader(BuildContext context) {
    final isPhone = context.isPhone;
    final canFilter = !_onDrives;
    // Donors can need blood too: the same request form is available to every
    // signed-in role.
    final newRequest = OutlinedButton.icon(
      key: const ValueKey('newRequestButton'),
      onPressed: () => _showNewRequestDialog(context),
      icon: const Icon(Icons.add, size: 16),
      label: const Text('New request'),
    );
    final String subtitle;
    if (_onDrives) {
      subtitle = _isDonor
          ? 'Attend a drive, check your eligibility and see '
                'what staff asks for before a donation.'
          : 'Blood drives across Digos City. Joining a drive list is '
                'open to registered donors.';
    } else if (_tab == _RequestsTab.mine) {
      subtitle = _isDonor
          ? 'Requests you posted, with donor responses and '
                'fulfilment progress.'
          : 'Requests you posted, with their status and any donor '
                'responses.';
    } else {
      subtitle = _isDonor
          ? 'Community requests across Digos City. Respond '
                'to the ones your blood type and component '
                'can serve.'
          : 'Community requests across Digos City. Only chapter '
                'staff can verify and fulfil a request.';
    }
    final header = PageHeader(
      title: 'Blood requests',
      subtitle: subtitle,
      // The title and the guide share one row on every width; only the
      // action moves to its own row on phones.
      inlineActions: true,
      actions: [
        if (canFilter)
          const HelpTip(
            title: 'Urgency & request states',
            message:
                'Urgency\n'
                'Critical — the patient needs units now. The '
                'request is released as soon as a compatible unit '
                'or donor is confirmed (minutes to a few hours).\n\n'
                'Urgent — needed within 24–48 hours. The chapter '
                'schedules the next available slot or drive.\n\n'
                'Routine — planned use (for example before '
                'surgery), usually three or more days out.\n\n'
                'Urgency is chosen when the request is posted and '
                'chapter staff can adjust it.\n\n'
                'Request states\n'
                'Awaiting verification — posted, but chapter staff '
                'have not checked the documents and booked slot '
                'yet. Donors cannot respond until it is verified.\n\n'
                'Open — verified and broadcast to the donor '
                'network. Compatible donors can respond.\n\n'
                'Matched — the requester has chosen one or more donors. The '
                'chapter records the donation and marks it '
                'fulfilled.\n\n'
                'Fulfilled — the donation was recorded and the '
                'request is closed as completed.\n\n'
                'Rejected — chapter staff declined the request after '
                'review.\n\n'
                'Cancelled — the requester withdrew the request before '
                'it was matched.',
          ),
        if (!isPhone) newRequest,
      ],
    );
    if (!isPhone) return header;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: TabangSpace.md),
        newRequest,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final requests = _visible;
    // Phone pages use the same 16 px gutter as every other screen; the old
    // fixed 24 px gutter left the cards cramped and the header floating in
    // extra empty space.
    final pad = context.pagePadding;
    final sectionGap = context.isPhone ? TabangSpace.md : TabangSpace.lg;

    // A sliver list builds only the cards that are actually on screen. When a
    // map hand-off asks for one specific request, a large cache extent makes
    // sure that card exists so `ensureVisible` can find it.
    return CustomScrollView(
      scrollCacheExtent: _focusRequestId == null
          ? null
          : const ScrollCacheExtent.pixels(12000),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context),
                SizedBox(height: sectionGap),

                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<_RequestsTab>(
                    segments: const [
                      ButtonSegment(
                        value: _RequestsTab.mine,
                        label: _RequestTabLabel('Your requests'),
                      ),
                      ButtonSegment(
                        value: _RequestsTab.serve,
                        label: _RequestTabLabel('Other requests'),
                      ),
                      ButtonSegment(
                        value: _RequestsTab.drives,
                        label: _RequestTabLabel('Drives'),
                      ),
                    ],
                    selected: {_tab},
                    showSelectedIcon: false,
                    style: _requestTabStyle(context),
                    onSelectionChanged: (selection) =>
                        setState(() => _tab = selection.first),
                  ),
                ),
                SizedBox(height: sectionGap),

                // Checklists, not single-choice dropdowns: a reader can tick
                // several urgencies or states at once ("Open and Matched"),
                // and ticking nothing shows everything. The guide button
                // lives up in the page header.
                if (!_onDrives)
                  TabangFilterBar(
                    filters: [
                      TabangChecklist<RequestUrgency>(
                        label: 'Urgency',
                        title: 'Show by urgency',
                        allLabel: 'All urgencies',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: context.textColor,
                        ),
                        options: [
                          for (final u in RequestUrgency.values)
                            TabangChecklistOption(value: u, label: u.label),
                        ],
                        selected: _urgencyFilter,
                        onChanged: (v) => setState(() {
                          _urgencyFilter
                            ..clear()
                            ..addAll(v);
                        }),
                        // Facet: how many requests carry this urgency while
                        // the State checklist stays as it is.
                        countFor: (value) => _requestCount(
                          urgencies: {value},
                          statuses: _statusFilter,
                        ),
                        resultCount: _requestCount(urgencies: _urgencyFilter),
                      ),
                      TabangChecklist<RequestStatus>(
                        label: 'State',
                        title: 'Show by state',
                        allLabel: 'Any state',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: context.textColor,
                        ),
                        options: [
                          for (final s in RequestStatus.values)
                            TabangChecklistOption(value: s, label: s.label),
                        ],
                        selected: _statusFilter,
                        onChanged: (v) => setState(() {
                          _statusFilter
                            ..clear()
                            ..addAll(v);
                        }),
                        // Facet: how many requests are in this state while
                        // the Urgency checklist stays as it is.
                        countFor: (value) => _requestCount(
                          urgencies: _urgencyFilter,
                          statuses: {value},
                        ),
                        resultCount: _requestCount(statuses: _statusFilter),
                      ),
                    ],
                  ),
                if (_isDonor && _tab == _RequestsTab.serve) ...[
                  const SizedBox(height: TabangSpace.xs),
                  FilterChip(
                    key: const ValueKey('showCompatibleRequests'),
                    label: const Text('Show compatible'),
                    tooltip: 'Match my blood type to the requested component. Eligibility is checked separately.',
                    selected: _compatibleOnly,
                    onSelected: (value) =>
                        setState(() => _compatibleOnly = value),
                  ),
                ],
                if (!_onDrives) SizedBox(height: sectionGap),
              ],
            ),
          ),
        ),
        if (_onDrives)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, pad.bottom),
            sliver: SliverToBoxAdapter(child: _buildDrivesTab(context)),
          )
        else if (requests.isEmpty)
          SliverPadding(
            padding: context.pagePadding,
            sliver: SliverToBoxAdapter(
              child: EmptyState(
                art: TabangArt.requests,
                title: _showingOwn ? 'No requests yet' : 'No other requests',
                message: _showingOwn
                    ? 'Create a request to check blood-bank stock and, if '
                          'needed, post to the donor network.'
                    : _isDonor && _compatibleOnly
                    ? 'No compatible requests match these filters. Turn off Show compatible to see other blood types.'
                    : 'No community requests are open right now. Check back '
                          'later.',
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, pad.bottom),
            sliver: SliverList.builder(
              itemCount: requests.length,
              itemBuilder: (context, i) {
                final isFocus = requests[i].id == _focusRequestId;
                return Padding(
                  key: isFocus ? _focusKey : null,
                  padding: const EdgeInsets.only(bottom: TabangSpace.md),
                  child: _buildRequestCard(
                    context,
                    requests[i],
                    isOwn: requests[i].requesterId == _user.id,
                    highlighted: isFocus,
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  /// The donation side of the Requests page: drives to attend, eligibility
  /// timing, and what staff asks for before a donation.
  ///
  /// Registered donors see their verification and eligibility status and can
  /// join a drive list. Community and recipient accounts see the same schedule,
  /// but the status card becomes an invitation to register as a donor at the
  /// Donor Hub, and drive cards explain that joining needs that registration
  /// instead of offering a Join button.
  Widget _buildDrivesTab(BuildContext context) {
    final user = _user;
    final isDonor = _isDonor;
    final eligibility = EligibilityEngine.evaluate(user);
    final drives = _repo.drives
        .where((d) => d.status != 'Completed')
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isDonor)
          _buildRegisterAsDonorCard(context)
        else if (!user.bloodCardVerified)
          SurfaceCard(
            highlighted: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 18,
                      color: TabangColors.crimson,
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    Expanded(
                      child: Text(
                        'Finish donor verification first',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: context.textColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'You can join a drive list now, but the chapter verifies '
                  'your blood card before you donate. Bring your ID and finish '
                  'the interview, examination and screening.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: context.textMuted,
                  ),
                ),
                const SizedBox(height: TabangSpace.md),
                if (widget.onOpenDonorHub != null)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: widget.onOpenDonorHub,
                      icon: const Icon(Icons.edit_note_outlined, size: 17),
                      label: const Text('Open Donor hub'),
                    ),
                  ),
              ],
            ),
          )
        else
          SurfaceCard(
            child: Row(
              children: [
                Icon(
                  eligibility.isEligible
                      ? Icons.check_circle_outline
                      : Icons.schedule,
                  size: 20,
                  color: eligibility.isEligible
                      ? TabangColors.success
                      : TabangColors.warning,
                ),
                const SizedBox(width: TabangSpace.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eligibility.isEligible
                            ? 'You are eligible to donate'
                            : 'Not yet eligible',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      Text(
                        eligibility.isEligible
                            ? 'Whole blood, platelets and plasma can all be '
                                  'accepted at the chapter today.'
                            : eligibility.daysRemaining > 0
                            ? 'Next window opens in '
                                  '${eligibility.daysRemaining} day'
                                  '${eligibility.daysRemaining == 1 ? '' : 's'}.'
                            : 'Chapter staff will confirm your next '
                                  'donation window.',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: context.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: TabangSpace.xl),
        SectionLabel(
          isDonor ? 'Blood drives you can join' : 'Blood drives in Digos City',
        ),
        if (drives.isEmpty)
          const EmptyState(
            art: TabangArt.inventory,
            title: 'No drives scheduled',
          )
        else
          for (final drive in drives)
            Padding(
              padding: const EdgeInsets.only(bottom: TabangSpace.md),
              child: _buildDriveCard(context, drive),
            ),
        const SizedBox(height: TabangSpace.lg),
        const SectionLabel('What to bring'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final requirement in kDonorRequirements)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 17,
                        color: TabangColors.crimson.withValues(alpha: 0.8),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          requirement,
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: context.textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Encouragement card for community and recipient accounts on the Drives
  /// tab: they can read the schedule, but joining a drive list needs a donor
  /// registration verified by the chapter.
  Widget _buildRegisterAsDonorCard(BuildContext context) {
    return SurfaceCard(
      key: const ValueKey('drivesRegisterPrompt'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.volunteer_activism_outlined,
                size: 18,
                color: TabangColors.crimson,
              ),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Text(
                  'Want to join a blood drive?',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              const StatusPill(
                'Not eligible yet',
                tone: Tone.neutral,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Drive lists are open to registered donors only. Your account can '
            'see the schedule below, but joining needs a donor registration '
            'and chapter verification first. Register at the Donor Hub to add '
            'your blood type and availability; your real name stays private.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: context.textMuted,
            ),
          ),
          if (widget.onOpenDonorHub != null) ...[
            const SizedBox(height: TabangSpace.md),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('drivesRegisterButton'),
                onPressed: widget.onOpenDonorHub,
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 17),
                label: const Text('Register as a donor'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDriveCard(BuildContext context, BloodDrive drive) {
    final interested =
        _isDonor && _repo.isInterestedInDrive(drive.id, _user.id);
    final attending = _repo.driveInterestCount(drive.id);

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.place, size: 18, color: TabangColors.crimson),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Text(
                  drive.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ),
              StatusPill(
                drive.status,
                tone: drive.status == 'Ongoing' ? Tone.success : Tone.info,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${drive.venue} · ${formatDateTime(drive.startsAt)}',
            style: TextStyle(fontSize: 13.5, color: context.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            '$attending donor${attending == 1 ? '' : 's'} on the chapter list · '
            'around ${drive.expectedDonors} expected',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
          const SizedBox(height: TabangSpace.sm),
          SizedBox(
            width: double.infinity,
            child: !_isDonor
                ? (widget.onOpenDonorHub != null
                      ? OutlinedButton.icon(
                          key: ValueKey('driveDonorPrompt-${drive.id}'),
                          onPressed: widget.onOpenDonorHub,
                          icon: const Icon(
                            Icons.volunteer_activism_outlined,
                            size: 17,
                          ),
                          label: const Text('Register as a donor to join'),
                        )
                      : Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              size: 16,
                              color: context.textMuted,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Only registered donors can join a drive list.',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: context.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ))
                : interested
                ? OutlinedButton.icon(
                    onPressed: () async {
                      // Leaving the list is easy to do by accident and the
                      // button sits under a thumb, so confirm first.
                      final leave = await confirmAction(
                        context,
                        title: 'Leave this drive?',
                        message:
                            'You will be taken off the chapter list for '
                            '${drive.title}. You can join again any time before '
                            'the drive ends.',
                        confirmLabel: 'Leave',
                        destructive: true,
                      );
                      if (!leave || !mounted) return;
                      setState(
                        () => _repo.toggleDriveInterest(drive.id, _user.id),
                      );
                    },
                    icon: const Icon(Icons.check, size: 17),
                    label: const Text('On the list — tap to leave'),
                  )
                : FilledButton.tonalIcon(
                    onPressed: () => setState(
                      () => _repo.toggleDriveInterest(drive.id, _user.id),
                    ),
                    icon: const Icon(
                      Icons.volunteer_activism_outlined,
                      size: 17,
                    ),
                    label: const Text('Join this drive'),
                  ),
          ),
        ],
      ),
    );
  }

  /// Colour identity for an urgency level: critical is crimson, urgent is
  /// orange and routine is teal. The request card, its detail dialog and the
  /// response rows reuse it so urgency reads at a glance instead of living in
  /// a single tiny pill.
  Color _urgencyAccent(RequestUrgency urgency) {
    switch (urgency) {
      case RequestUrgency.critical:
        return TabangColors.crimson;
      case RequestUrgency.urgent:
        return TabangColors.requestOrange;
      case RequestUrgency.routine:
        return TabangColors.teal;
    }
  }

  /// Requester illustration with the blood type as a small badge on its
  /// corner. Seeing who posted the request makes the board easier to scan than
  /// a blood-type token alone.
  Widget _requesterAvatar(
    BuildContext context,
    AppUser? requester,
    BloodType type,
  ) {
    final dark = context.isDark;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            width: 46,
            height: 46,
            child: TabangPhoto(
              requester?.photoAsset,
              semanticLabel:
                  '${requester?.alias ?? 'Requester'} profile illustration',
              creditLabel: requester?.alias ?? 'Requester',
              fallbackIcon: Icons.person_outline,
              fallbackIconSize: 22,
            ),
          ),
        ),
        Positioned(
          right: -5,
          bottom: -5,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: dark ? TabangColors.brandOnDark : TabangColors.crimson,
              borderRadius: BorderRadius.circular(TabangRadius.pill),
              border: Border.all(color: context.surface, width: 2),
            ),
            child: Text(
              type.label,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.1,
                fontWeight: FontWeight.w800,
                color: dark ? TabangColors.donorRedInk : Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRequestCard(
    BuildContext context,
    BloodRequest request, {
    required bool isOwn,
    bool highlighted = false,
  }) {
    final responses = _repo.responsesFor(request.id);
    final myResponse = _isDonor
        ? _repo.responseForDonor(request.id, _user.id)
        : null;
    final compatibleDonors = _repo.compatibleDonorsForRequest(request).length;
    final compatibleUnits = _repo
        .compatibleUnitsFor(
          recipientType: request.bloodType,
          component: request.component,
        )
        .length;

    final progress = request.unitsNeeded == 0
        ? 0.0
        : (request.unitsFulfilled / request.unitsNeeded).clamp(0.0, 1.0);
    final accent = _urgencyAccent(request.urgency);
    final requester = _repo.userById(request.requesterId);

    // Only the transient jump target outlines the card. Urgency is carried by
    // the pill and by the coloured icons and progress bar below, so the card
    // keeps the plain rounded surface of every other card on the page. (The
    // old full-width urgency strip across the top edge read as a stray rule
    // laid over the rounded corner rather than part of the card, and a
    // permanent crimson border on every critical request made the locator
    // outline ambiguous.)
    //
    // The whole card is the affordance for the full record: the three-dot menu
    // repeated "View details" and made the request board look like a settings
    // list. Cancel request stays as an explicit button in the footer.
    return SurfaceCard(
      highlighted: highlighted,
      padding: EdgeInsets.zero,
      onTap: () => _showRequestDetails(context, request, isOwn: isOwn),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The requester's picture, with the blood type as a small
                // badge, so a reader can tell at a glance who is asking.
                _requesterAvatar(context, requester, request.bloodType),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        request.patientAlias,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: context.textColor,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${request.component.label} · '
                        '${request.unitsNeeded} unit'
                        '${request.unitsNeeded == 1 ? '' : 's'}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: context.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isOwn) ...[
                        const SizedBox(height: 3),
                        Text(
                          'Your request',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // Status and urgency share the top-right corner. They sit in
                // one row when both labels fit ("Open" + "Critical") and wrap
                // right-aligned when a long state such as "Awaiting
                // verification" needs the full width.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      StatusPill(
                        request.status.label,
                        tone: toneForRequest(request.status),
                        dense: true,
                      ),
                      StatusPill(
                        request.urgency.label,
                        tone: toneForUrgency(request.urgency),
                        dense: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: context.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Location and time get their own quiet line.
                Row(
                  children: [
                    Expanded(
                      child: _meta(
                        context,
                        Icons.local_hospital_outlined,
                        request.hospital,
                        color: accent,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: TabangSpace.lg,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _meta(
                      context,
                      Icons.place_outlined,
                      request.barangay,
                      color: accent,
                    ),
                    // A reviewed request reads "Verified" so staff approval is
                    // visible inside the list, not only in the full record.
                    if (request.reviewedById != null &&
                        request.status != RequestStatus.pendingReview &&
                        request.status != RequestStatus.rejected &&
                        request.status != RequestStatus.cancelled)
                      const StatusPill(
                        'Verified',
                        tone: Tone.success,
                        icon: Icons.verified_outlined,
                        dense: true,
                      ),
                    if (request.scheduledFor != null)
                      _meta(
                        context,
                        Icons.event_available_outlined,
                        'Slot ${formatDateTime(request.scheduledFor!)}',
                        color: accent,
                      )
                    else
                      _meta(
                        context,
                        Icons.schedule,
                        formatRelative(request.createdAt),
                        color: accent,
                      ),
                  ],
                ),

                // The requester sees where the review stands: waiting for
                // staff, or rejected with the reason staff entered.
                if (isOwn && request.isAwaitingReview) ...[
                  const SizedBox(height: TabangSpace.md),
                  _reviewNotice(
                    context,
                    icon: Icons.pending_actions_outlined,
                    color: TabangColors.warning,
                    text:
                        'Awaiting chapter verification. Staff are checking the '
                        'documents and the booked slot before this request is '
                        'posted or held from stock.',
                  ),
                ] else if (isOwn &&
                    request.status == RequestStatus.rejected) ...[
                  const SizedBox(height: TabangSpace.md),
                  _reviewNotice(
                    context,
                    icon: Icons.assignment_late_outlined,
                    color: TabangColors.danger,
                    text:
                        'Rejected by chapter staff: '
                        '${request.reviewNote ?? 'No reason recorded.'}',
                  ),
                ] else if (isOwn &&
                    (request.status == RequestStatus.matched ||
                        request.status == RequestStatus.open ||
                        request.status == RequestStatus.fulfilled)) ...[
                  // The requester must be able to tell verification happened,
                  // not just notice that the pending notice vanished.
                  const SizedBox(height: TabangSpace.md),
                  _reviewNotice(
                    context,
                    icon: Icons.verified_outlined,
                    color: TabangColors.success,
                    text: request.status == RequestStatus.fulfilled
                        ? 'Verified and fulfilled by chapter staff. Thank you — '
                              'this donation is recorded in the chapter activity log.'
                        : request.source == RequestSource.bloodBank
                        ? 'Verified by chapter staff — your slot is confirmed and '
                              'compatible units are held for you. '
                              '${request.assignedUnitIds.isEmpty ? '' : '${request.assignedUnitIds.length} unit${request.assignedUnitIds.length == 1 ? '' : 's'} on hold. '}'
                              'Staff will notify you when the units are released.'
                        : 'Verified by chapter staff — your slot is confirmed and '
                              'the request is visible to compatible donors. New '
                              'responses appear on this card.',
                  ),
                ],

                // The clinical note is part of the private medical record. It
                // is shown to the requester here and to chapter staff in the
                // review queue, never to another community user reading the
                // board.
                if (isOwn && request.note != null) ...[
                  const SizedBox(height: TabangSpace.md),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(TabangSpace.md),
                    decoration: BoxDecoration(
                      color: context.surfaceAlt,
                      borderRadius: BorderRadius.circular(TabangRadius.sm),
                    ),
                    child: Text(
                      request.note!,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                        color: context.textColor,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: TabangSpace.md),
                // Fulfilment is one line with a bar instead of a third meta
                // pill.
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(TabangRadius.pill),
                        child: LinearProgressIndicator(
                          minHeight: 8,
                          value: progress,
                          color: progress >= 1 ? TabangColors.success : accent,
                          backgroundColor: accent.withValues(alpha: 0.16),
                        ),
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    Text(
                      '${request.unitsFulfilled} of ${request.unitsNeeded} fulfilled',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: TabangSpace.md),
                // The channel reads as one quiet sentence; the state already
                // sits in the pill at the top right.
                Text(
                  '${request.source == RequestSource.bloodBank ? 'Blood bank' : 'Donor network'}'
                  '${request.source == RequestSource.bloodBank ? ' · $compatibleUnits compatible unit${compatibleUnits == 1 ? '' : 's'} in stock, processed by chapter staff' : ' · $compatibleDonors compatible eligible donor${compatibleDonors == 1 ? '' : 's'} can respond'}',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    fontWeight: FontWeight.w500,
                    color: context.textMuted,
                  ),
                ),
                if (isOwn && responses.isNotEmpty) ...[
                  const SizedBox(height: TabangSpace.md),
                  Divider(color: context.border, height: 1),
                  const SizedBox(height: TabangSpace.md),
                  Text(
                    'Donor responses (${responses.length})',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: context.textColor,
                      letterSpacing: 0.1,
                    ),
                  ),
                  const SizedBox(height: TabangSpace.sm),
                  ...responses.map(
                    (response) => _buildResponseRow(context, request, response),
                  ),
                ],
                const SizedBox(height: TabangSpace.lg),
                // Wrap, not Row: on a phone the respond and cancel buttons
                // stack instead of overflowing their card. Generous spacing
                // keeps adjacent actions from reading as one control.
                Wrap(
                  spacing: TabangSpace.md,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (myResponse != null)
                      StatusPill(
                        myResponse.status == ResponseStatus.pending
                            ? 'Response sent'
                            : myResponse.status.label,
                        tone: myResponse.status == ResponseStatus.selected
                            ? Tone.success
                            : Tone.info,
                      )
                    else if (_isDonor &&
                        !isOwn &&
                        request.status == RequestStatus.open &&
                        request.source == RequestSource.donorNetwork)
                      ElevatedButton.icon(
                        onPressed: _canRespond(request)
                            ? () => _respondToRequest(context, request)
                            : null,
                        icon: const Icon(Icons.volunteer_activism, size: 17),
                        label: Text(_respondLabel(request)),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TabangSpace.lg + 2,
                            vertical: 10,
                          ),
                        ),
                      ),
                    if (isOwn && request.isAwaitingReview)
                      OutlinedButton.icon(
                        // Edit the requester's own copy. staffPatientLabel
                        // would carry the staff-only patient name for staff
                        // accounts; a community edit only knows the token.
                        onPressed: () => showBloodRequestDialog(
                          context,
                          _user,
                          editing: _user.role.isAdminSide
                              ? request
                              : request.copyWith(clearPatientName: true),
                          showPatientNameField: _user.role.isAdminSide,
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('Update request'),
                      ),
                    if (isOwn &&
                        request.status != RequestStatus.fulfilled &&
                        request.status != RequestStatus.cancelled)
                      OutlinedButton(
                        onPressed: () {
                          final ok = _repo.cancelRequest(
                            request.id,
                            actorId: _user.id,
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            TabangSnackBar(
                              content: Text(
                                ok ? 'Request cancelled.' : 'This request can no longer be cancelled.',
                              ),
                            ),
                          );
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TabangSpace.lg + 2,
                            vertical: 10,
                          ),
                        ),
                        child: const Text('Cancel request'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewNotice(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String text,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(color: color.withValues(alpha: 0.38)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.5,
                fontWeight: FontWeight.w500,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Full record for one request, opened by tapping its card.
  void _showRequestDetails(
    BuildContext context,
    BloodRequest request, {
    required bool isOwn,
  }) {
    final responses = _repo.responsesFor(request.id);
    final compatibleDonors = _repo.compatibleDonorsForRequest(request).length;
    final compatibleUnits = _repo
        .compatibleUnitsFor(
          recipientType: request.bloodType,
          component: request.component,
        )
        .length;
    final myResponse = _isDonor
        ? _repo.responseForDonor(request.id, _user.id)
        : null;
    // Medical documents, staff review text and the requester's clinical note
    // are private to the requester and chapter staff. A donor browsing the
    // community board must never be able to open another person's uploads.
    final canSeePrivate = isOwn || _user.role.isAdminSide;
    final canRespond =
        _isDonor &&
        !isOwn &&
        request.acceptsDonorResponses &&
        _canRespond(request);
    final accent = _urgencyAccent(request.urgency);

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final dark = dialogContext.isDark;
        final band = accent.withValues(alpha: dark ? 0.2 : 0.08);
        final info = dark ? const Color(0xFF9CC4F5) : TabangColors.info;

        Widget sectionTitle(IconData icon, String title) {
          return Padding(
            padding: const EdgeInsets.only(bottom: TabangSpace.sm),
            child: Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: dialogContext.textColor,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return TabangDialog(
          title: request.patientAlias,
          subtitle: 'Request ${request.id} · ${request.status.label}',
          icon: Icons.bloodtype_outlined,
          maxWidth: 500,
          actions: TabangDialogActions(
            leading: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
            trailing: [
              if (canRespond)
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    _respondToRequest(context, request);
                  },
                  icon: const Icon(Icons.volunteer_activism, size: 18),
                  label: Text(_respondLabel(request)),
                ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Urgency band: blood type token, what is needed and how urgent
              // it is, on a flat tint of the urgency colour.
              Container(
                padding: const EdgeInsets.all(TabangSpace.md),
                decoration: BoxDecoration(
                  color: band,
                  borderRadius: BorderRadius.circular(TabangRadius.md),
                  border: Border.all(
                    color: accent.withValues(alpha: dark ? 0.5 : 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    BloodTypeChip(request.bloodType, size: 48),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${request.unitsNeeded} unit'
                            '${request.unitsNeeded == 1 ? '' : 's'} '
                            '${request.component.label.toLowerCase()}',
                            style: TextStyle(
                              fontSize: 15.5,
                              height: 1.25,
                              fontWeight: FontWeight.w800,
                              color: dialogContext.textColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${request.unitsFulfilled} of '
                            '${request.unitsNeeded} fulfilled',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: dialogContext.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    StatusPill(
                      request.urgency.label,
                      tone: toneForUrgency(request.urgency),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: TabangSpace.lg),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 13, 14, 5),
                decoration: BoxDecoration(
                  color: dialogContext.surfaceAlt.withValues(
                    alpha: dark ? 0.7 : 0.55,
                  ),
                  borderRadius: BorderRadius.circular(TabangRadius.md),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _detail(dialogContext, 'Request ID', request.id),
                    _detail(
                      dialogContext,
                      'Component',
                      request.component.label,
                    ),
                    _detail(
                      dialogContext,
                      'Units',
                      '${request.unitsFulfilled} of ${request.unitsNeeded} '
                          'fulfilled',
                    ),
                    _detail(
                      dialogContext,
                      'Patient facility',
                      request.hospital,
                    ),
                    _detail(dialogContext, 'Barangay', request.barangay),
                    _detail(
                      dialogContext,
                      'Urgency',
                      '${request.urgency.label} · ${request.urgency.detail}',
                    ),
                    _detail(dialogContext, 'Status', request.status.label),
                    if (request.scheduledFor != null)
                      _detail(
                        dialogContext,
                        'Blood-bank slot',
                        formatDateTime(request.scheduledFor!),
                      ),
                    _detail(
                      dialogContext,
                      'Posted',
                      formatRelative(request.createdAt),
                    ),
                    _detail(
                      dialogContext,
                      'Channel',
                      request.source == RequestSource.bloodBank
                          ? 'Blood bank · $compatibleUnits compatible unit'
                                '${compatibleUnits == 1 ? '' : 's'} in stock'
                          : 'Donor network · $compatibleDonors compatible '
                                'eligible donor'
                                '${compatibleDonors == 1 ? '' : 's'}',
                    ),
                  ],
                ),
              ),
              if (!canSeePrivate &&
                  (request.documents.isNotEmpty ||
                      (request.note != null && request.note!.isNotEmpty) ||
                      (request.reviewNote != null &&
                          request.reviewNote!.isNotEmpty))) ...[
                const SizedBox(height: TabangSpace.md),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(TabangSpace.md),
                  decoration: BoxDecoration(
                    color: dialogContext.infoBg,
                    borderRadius: BorderRadius.circular(TabangRadius.sm),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(Icons.lock_outline, size: 18, color: info),
                      ),
                      const SizedBox(width: TabangSpace.sm),
                      Expanded(
                        child: Text(
                          'Medical documents and the requester\'s private '
                          'notes are visible only to the requester and '
                          'chapter staff.',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            fontWeight: FontWeight.w500,
                            color: dialogContext.textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (canSeePrivate && request.documents.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.lg),
                sectionTitle(Icons.attach_file_rounded, 'Documents'),
                RequestDocumentList(documents: request.documents, dense: true),
              ],
              if (canSeePrivate &&
                  request.reviewNote != null &&
                  request.reviewNote!.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.lg),
                sectionTitle(Icons.rate_review_outlined, 'Chapter review note'),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(TabangSpace.md),
                  decoration: BoxDecoration(
                    color: TabangColors.danger.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(TabangRadius.sm),
                    border: Border.all(
                      color: TabangColors.danger.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    request.reviewNote!,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                      color: dialogContext.textColor,
                    ),
                  ),
                ),
              ],
              if (canSeePrivate &&
                  request.note != null &&
                  request.note!.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.lg),
                sectionTitle(Icons.sticky_note_2_outlined, 'Clinical note'),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(TabangSpace.md),
                  decoration: BoxDecoration(
                    color: dialogContext.surfaceAlt.withValues(
                      alpha: dark ? 0.7 : 0.6,
                    ),
                    borderRadius: BorderRadius.circular(TabangRadius.sm),
                  ),
                  child: Text(
                    request.note!,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.5,
                      fontWeight: FontWeight.w500,
                      color: dialogContext.textColor,
                    ),
                  ),
                ),
              ],
              if (isOwn && responses.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.lg),
                sectionTitle(
                  Icons.how_to_reg_outlined,
                  'Donor responses (${responses.length})',
                ),
                for (final response in responses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.person_outline,
                            size: 16,
                            color: dialogContext.textMuted,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${_repo.userById(response.donorId)?.mapHandle ?? 'Donor'}'
                            ' · ${response.status.label} · '
                            '${formatRelative(response.createdAt)}',
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                              color: dialogContext.textColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (myResponse != null) ...[
                const SizedBox(height: TabangSpace.md),
                Container(
                  padding: const EdgeInsets.all(TabangSpace.md),
                  decoration: BoxDecoration(
                    color: dialogContext.infoBg,
                    borderRadius: BorderRadius.circular(TabangRadius.sm),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.how_to_reg_outlined, size: 18, color: info),
                      const SizedBox(width: TabangSpace.sm),
                      Expanded(
                        child: Text(
                          'Your response: ${myResponse.status.label}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: dialogContext.textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _detail(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: context.textMuted,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _meta(
    BuildContext context,
    IconData icon,
    String text, {
    Color? color,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color ?? context.textMuted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: context.textMuted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResponseRow(
    BuildContext context,
    BloodRequest request,
    RequestResponse response,
  ) {
    final donor = _repo.userById(response.donorId);
    final donorLabel = donor?.mapHandle ?? 'Donor';
    final eligibility = donor == null
        ? null
        : EligibilityEngine.evaluate(donor, component: request.component);
    final donorType = donor?.bloodType;
    final stillCompatible =
        donorType != null &&
        Compatibility.canDonateComponentTo(
          donorType,
          request.bloodType,
          request.component,
        );
    // A donor selected by another requester stays listed so the requester can
    // see what happened, but cannot be reserved twice from this queue.
    final commitment = _repo.commitmentForDonor(
      response.donorId,
      excludingRequestId: request.id,
    );
    final canSelect =
        response.status == ResponseStatus.pending &&
        request.status == RequestStatus.open &&
        stillCompatible &&
        (eligibility?.isEligible ?? false) &&
        commitment == null;

    return Container(
      margin: const EdgeInsets.only(bottom: TabangSpace.sm),
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.surfaceAlt.withValues(alpha: context.isDark ? 0.8 : 0.7),
        borderRadius: BorderRadius.circular(TabangRadius.sm),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: TabangColors.crimson.withValues(alpha: 0.12),
            child: const Text(
              '#',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: TabangColors.crimson,
              ),
            ),
          ),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      donorLabel,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: context.textColor,
                      ),
                    ),
                    if (donor?.bloodType != null)
                      Text(
                        donor!.bloodType!.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.textMuted,
                        ),
                      ),
                    if (donor?.shareBarangay ?? false)
                      Text(
                        donor!.barangay,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: context.textMuted,
                        ),
                      ),
                  ],
                ),
                if (response.message != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    response.message!,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: context.textColor,
                    ),
                  ),
                ],
                const SizedBox(height: 2),
                Text(
                  commitment != null
                      ? 'Coordinating request ${commitment.requestId} · still '
                            'visible, but cannot be selected twice'
                      : eligibility == null
                      ? 'Donor record unavailable'
                      : eligibility.isEligible
                      ? 'Eligible now · responded '
                            '${formatRelative(response.createdAt)}'
                      : '${eligibility.summary} · responded '
                            '${formatRelative(response.createdAt)}',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: commitment != null
                        ? TabangColors.info
                        : eligibility != null &&
                              !eligibility.isEligible &&
                              eligibility.blocker == EligibilityBlocker.cooldown
                        ? TabangColors.warning
                        : context.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: TabangSpace.sm),
          if (response.status == ResponseStatus.selected)
            const StatusPill('Selected', tone: Tone.success, dense: true)
          else if (response.status == ResponseStatus.declined)
            const StatusPill('Declined', tone: Tone.neutral, dense: true)
          else if (commitment != null)
            const StatusPill('Coordinating', tone: Tone.info, dense: true)
          else if (canSelect)
            TextButton(
              onPressed: () => _selectResponse(context, request, response),
              child: const Text('Select donor'),
            ),
        ],
      ),
    );
  }

  bool _compatible(BloodRequest request) {
    final type = _user.bloodType;
    return type != null &&
        Compatibility.canDonateComponentTo(
          type,
          request.bloodType,
          request.component,
        );
  }

  bool _canRespond(BloodRequest request) =>
      _compatible(request) &&
      EligibilityEngine.evaluate(
        _user,
        component: request.component,
      ).isEligible;

  String _respondLabel(BloodRequest request) {
    if (_user.bloodType == null) return 'Blood type missing';
    if (!_compatible(request)) return 'Not compatible';
    final eligibility = EligibilityEngine.evaluate(
      _user,
      component: request.component,
    );
    if (!eligibility.isEligible) {
      if (eligibility.blocker == EligibilityBlocker.cooldown) {
        return 'In cooldown';
      }
      return 'Not eligible';
    }
    return 'Respond';
  }

  void _respondToRequest(BuildContext context, BloodRequest request) {
    final eligibility = EligibilityEngine.evaluate(
      _user,
      component: request.component,
    );
    if (!eligibility.isEligible) {
      showDialog<void>(
        context: context,
        builder: (dialogContext) => TabangDialog(
          title: 'Not eligible right now',
          icon: Icons.hourglass_bottom_rounded,
          iconBackground: TabangColors.warning.withValues(alpha: 0.16),
          iconColor: TabangColors.warning,
          maxWidth: 440,
          actions: TabangDialogActions(
            trailing: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Understood'),
              ),
            ],
          ),
          child: Text(
            '${eligibility.summary}.\n\n'
            '${eligibility.eligibleFrom != null ? 'You can donate '
                      '${request.component.label.toLowerCase()} again from '
                      '${formatDate(eligibility.eligibleFrom!)}. ' : ''}'
            'TABANG enforces component-specific donation intervals to protect '
            'donor health.',
            style: TextStyle(
              fontSize: 15,
              height: 1.55,
              fontWeight: FontWeight.w500,
              color: dialogContext.textMuted,
            ),
          ),
        ),
      );
      return;
    }

    final message = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => TabangDialog(
        title: 'Respond to request',
        subtitle: 'Your real name stays hidden until both sides agree.',
        icon: Icons.volunteer_activism_outlined,
        maxWidth: 460,
        actions: TabangDialogActions(
          leading: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
          trailing: [
            FilledButton.icon(
              onPressed: () {
                final response = _repo.respondToRequest(
                  requestId: request.id,
                  donorId: _user.id,
                  message: message.text,
                );
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  TabangSnackBar(
                    content: Text(
                      response == null
                          ? 'Could not send response. The request may have '
                                'closed or your eligibility changed.'
                          : 'Response sent. The requester will be notified and '
                                'may select you.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.send_rounded, size: 18),
              label: const Text('Send response'),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(TabangSpace.md),
              decoration: BoxDecoration(
                color: dialogContext.infoBg,
                borderRadius: BorderRadius.circular(TabangRadius.sm),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    size: 18,
                    color: dialogContext.isDark
                        ? const Color(0xFF9CC4F5)
                        : TabangColors.info,
                  ),
                  const SizedBox(width: TabangSpace.sm),
                  Expanded(
                    child: Text(
                      'Your anonymous handle "${_user.mapHandle}" is shared '
                      'first. A private chat opens only if the requester selects you.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
                        color: dialogContext.textColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: TabangSpace.md),
            TextField(
              controller: message,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Message to requester (optional)',
                hintText: 'Availability, preferred schedule, questions',
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _selectResponse(
    BuildContext context,
    BloodRequest request,
    RequestResponse response,
  ) {
    final donor = _repo.userById(response.donorId);
    final commitment = _repo.commitmentForDonor(
      response.donorId,
      excludingRequestId: request.id,
    );
    if (commitment != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        TabangSnackBar(
          content: Text(
            '${donor?.mapHandle ?? 'This donor'} is already coordinating '
            'request ${commitment.requestId}. They stay visible here, but '
            'cannot be reserved for a second active request.',
          ),
        ),
      );
      return;
    }
    if (donor != null && !_repo.hasReciprocalChat(_user.id, donor.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        TabangSnackBar(
          content: Text(
            'Message ${donor.mapHandle} first. Both of you need to exchange at '
            'least one message before a donor can be selected.',
          ),
        ),
      );
      return;
    }

    final thread = _repo.selectResponse(
      responseId: response.id,
      selectedById: _user.id,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          thread == null
              ? 'Could not select this donor. They may no longer be eligible, '
                    'or the request may have closed.'
              : 'Donor selected. A private coordination thread is ready in '
                    'Messages.',
        ),
      ),
    );
  }

  void _showNewRequestDialog(BuildContext context) {
    showBloodRequestDialog(context, _user);
  }
}
