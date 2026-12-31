import 'package:flutter/material.dart';

import '../../widgets/map_location_picker.dart';

import 'package:latlong2/latlong.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/digos_vector_map.dart';
import '../../widgets/illustrations.dart';
import '../../widgets/layout.dart';
import '../../widgets/tabang_dropdown.dart';
import 'operations_map_page.dart';

/// Blood-drive management for the chapter.
///
/// Staff propose a drive; an admin approves or rejects it; an admin can cancel a
/// drive that is already scheduled. Only approved drives reach the donor-facing
/// surfaces, and every decision in here reports itself through a snackbar whose
/// Undo puts the drive back where it was — so a mis-tap never silently drops a
/// scheduled drive or publishes an unreviewed one.
class DriveManagementPage extends StatefulWidget {
  const DriveManagementPage({
    super.key,
    required this.currentUser,
    this.embedded = false,
    this.onOpenMap,
  });

  final AppUser currentUser;
  final ValueChanged<BloodDrive>? onOpenMap;

  /// The workspace already supplies top padding and a Drives tab.
  final bool embedded;

  @override
  State<DriveManagementPage> createState() => _DriveManagementPageState();
}

class _DriveManagementPageState extends State<DriveManagementPage> {
  final TabangRepository _repo = TabangRepository.instance;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Only an admin approves, rejects or cancels; staff can propose.
  bool get _isAdmin => widget.currentUser.role.canManageStaff;

  /// Chapter staff and admins may propose; only admins decide.
  bool get _canPropose => widget.currentUser.role.isAdminSide;

  @override
  Widget build(BuildContext context) {
    final pad = context.pagePadding;
    final pending = _repo.pendingDrives;
    final scheduled =
        _repo.allDrives
            .where((d) => d.approval == DriveApproval.approved)
            .toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    final cancelled = _repo.cancelledDrives;
    final rejected = _repo.allDrives
        .where((d) => d.approval == DriveApproval.rejected)
        .toList();

    return SingleChildScrollView(
      padding: widget.embedded
          ? EdgeInsets.fromLTRB(pad.left, 0, pad.right, pad.bottom)
          : pad,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Blood drives',
                  style: TextStyle(
                    fontSize: widget.embedded ? 17 : 21,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
              ),
              const HelpTip(
                title: 'Drive approval',
                message:
                    'Staff propose a drive. An admin must approve it before it appears on '
                    'Home, the community drive list and the public map.\n\n'
                    'An admin can reject a proposal with a reason, cancel a scheduled drive '
                    'or restore a rejected or cancelled drive.',
              ),
              if (_canPropose) ...[
                const SizedBox(width: TabangSpace.sm),
                FilledButton.icon(
                  onPressed: _openAddDrive,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TabangSpace.md,
                    ),
                  ),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add drive'),
                ),
              ],
            ],
          ),
          const SizedBox(height: TabangSpace.lg),

          if (pending.isNotEmpty) ...[
            const SectionLabel('Awaiting approval'),
            for (final drive in pending) _driveCard(context, drive),
            const SizedBox(height: TabangSpace.lg),
          ],

          const SectionLabel('Scheduled'),
          if (scheduled.isEmpty)
            const EmptyState(
              art: TabangArt.inventory,
              title: 'No drives scheduled',
              message:
                  'Approved drives appear here and on the donor Home page.',
            )
          else
            for (final drive in scheduled) _driveCard(context, drive),

          if (rejected.isNotEmpty) ...[
            const SizedBox(height: TabangSpace.lg),
            const SectionLabel('Rejected'),
            for (final drive in rejected) _driveCard(context, drive),
          ],

          if (cancelled.isNotEmpty) ...[
            const SizedBox(height: TabangSpace.lg),
            const SectionLabel('Cancelled'),
            for (final drive in cancelled) _driveCard(context, drive),
          ],
        ],
      ),
    );
  }

  void _openMap(BloodDrive drive) {
    final open = widget.onOpenMap;
    if (open != null) {
      open(drive);
      return;
    }
    // Standalone use still gets the same pin and a way back to the schedule.
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Map view')),
          body: OperationsMapPage(
            user: widget.currentUser,
            focusDriveId: drive.id,
          ),
        ),
      ),
    );
  }

  Widget _driveCard(BuildContext context, BloodDrive drive) {
    final proposer = _repo.userById(drive.proposedById ?? '');
    final tone = switch (drive.approval) {
      DriveApproval.pending => Tone.warning,
      DriveApproval.approved =>
        drive.status == 'Ongoing' ? Tone.success : Tone.info,
      DriveApproval.cancelled => Tone.neutral,
      DriveApproval.rejected => Tone.danger,
    };
    void openDetails() =>
        showStaffDriveDetails(context, drive, onMapView: () => _openMap(drive));
    final manage = <Widget>[
      if (drive.approval == DriveApproval.pending) ...[
        if (_isAdmin) ...[
          FilledButton(
            onPressed: () => _approve(drive),
            child: const Text('Approve'),
          ),
          TextButton(
            onPressed: () => _reject(drive),
            child: const Text('Reject'),
          ),
        ],
        if (_isAdmin || drive.proposedById == widget.currentUser.id)
          TextButton(
            onPressed: () => _withdraw(drive),
            child: const Text('Withdraw'),
          ),
      ] else if (_isAdmin && drive.isLive)
        TextButton.icon(
          onPressed: () => _cancel(drive),
          icon: const Icon(Icons.event_busy_outlined, size: 17),
          label: const Text('Cancel drive'),
        )
      else if (_isAdmin && drive.approval == DriveApproval.rejected)
        TextButton(
          onPressed: () => _undoRejection(drive),
          child: const Text('Back to the queue'),
        )
      else if (_isAdmin && drive.approval == DriveApproval.cancelled)
        TextButton(
          onPressed: () => _restore(drive),
          child: const Text('Restore drive'),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: TabangSpace.md),
      child: SurfaceCard(
        key: ValueKey('staffDrive-${drive.id}'),
        onTap: openDetails,
        padding: const EdgeInsets.all(TabangSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    drive.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: context.textColor,
                    ),
                  ),
                ),
                const SizedBox(width: TabangSpace.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: StatusPill(
                    drive.isLive ? drive.status : drive.approval.label,
                    tone: tone,
                    dense: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: TabangSpace.xs),
            StaffDriveFacts(drive),
            if (drive.approval == DriveApproval.pending && proposer != null)
              Text(
                'Proposed by ${proposer.alias}',
                style: TextStyle(fontSize: 12.5, color: context.textMuted),
              ),
            if (drive.reviewNote != null)
              Text(
                'Note: ${drive.reviewNote}',
                style: TextStyle(fontSize: 12.5, color: context.textMuted),
              ),
            const SizedBox(height: TabangSpace.md),
            Divider(height: 1, color: context.border),
            const SizedBox(height: TabangSpace.sm),
            Wrap(
              spacing: TabangSpace.sm,
              runSpacing: TabangSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  onPressed: openDetails,
                  icon: const Icon(Icons.info_outline, size: 17),
                  label: const Text('Details'),
                ),
                if (staffDrivePoint(drive) != null)
                  OutlinedButton.icon(
                    onPressed: () => _openMap(drive),
                    icon: const Icon(Icons.map_outlined, size: 17),
                    label: const Text('Map view'),
                  ),
                ...manage,
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- actions

  Future<void> _approve(BloodDrive drive) async {
    final ok = await confirmAction(
      context,
      title: 'Approve this drive?',
      message:
          '${drive.title} will be published to donors on the Home page and the '
          'map as soon as it is approved.',
      confirmLabel: 'Approve',
    );
    if (!ok || !mounted) return;
    final approved = _repo.approveDrive(
      drive.id,
      actorId: widget.currentUser.id,
    );
    _report(
      context,
      approved
          ? '${drive.title} is scheduled.'
          : 'That drive is no longer pending.',
      undo: approved
          ? () => _repo.undoDriveApproval(
              drive.id,
              actorId: widget.currentUser.id,
            )
          : null,
      undone: 'Approval undone. The drive is back in the queue.',
    );
  }

  Future<void> _reject(BloodDrive drive) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reject this drive?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The proposer sees your reason.',
              style: TextStyle(fontSize: 13.5, color: dialogContext.textMuted),
            ),
            const SizedBox(height: TabangSpace.sm),
            TextField(
              controller: reason,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Reason (optional)',
                isDense: true,
              ),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final rejected = _repo.rejectDriveProposal(
      drive.id,
      actorId: widget.currentUser.id,
      reason: reason.text,
    );
    _report(
      context,
      rejected
          ? '${drive.title} was rejected.'
          : 'That drive is no longer pending.',
      undo: rejected
          ? () => _repo.undoDriveRejection(
              drive.id,
              actorId: widget.currentUser.id,
            )
          : null,
      undone: 'Rejection undone. The drive is back in the queue.',
    );
  }

  Future<void> _cancel(BloodDrive drive) async {
    final ok = await confirmAction(
      context,
      title: 'Cancel this drive?',
      message:
          '${drive.title} will be removed from the donor Home page and the map. '
          'You can restore it from here, or with Undo.',
      confirmLabel: 'Cancel drive',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final cancelled = _repo.cancelBloodDrive(
      drive.id,
      actorId: widget.currentUser.id,
    );
    _report(
      context,
      cancelled
          ? '${drive.title} was cancelled.'
          : 'That drive is not scheduled.',
      undo: cancelled
          ? () => _repo.undoDriveCancellation(
              drive.id,
              actorId: widget.currentUser.id,
            )
          : null,
      undone: 'Cancellation undone. The drive is scheduled again.',
    );
  }

  Future<void> _withdraw(BloodDrive drive) async {
    final ok = await confirmAction(
      context,
      title: 'Withdraw this proposal?',
      message: '${drive.title} will be removed from the approval queue.',
      confirmLabel: 'Withdraw',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final withdrawn = _repo.withdrawDriveProposal(
      drive.id,
      actorId: widget.currentUser.id,
    );
    _report(
      context,
      withdrawn ? 'Proposal withdrawn.' : 'That proposal cannot be withdrawn.',
    );
  }

  void _undoRejection(BloodDrive drive) {
    final restored = _repo.undoDriveRejection(
      drive.id,
      actorId: widget.currentUser.id,
    );
    if (restored) setState(() {});
  }

  void _restore(BloodDrive drive) {
    final restored = _repo.undoDriveCancellation(
      drive.id,
      actorId: widget.currentUser.id,
    );
    if (restored) setState(() {});
  }

  /// Reports the outcome of a decision and, when it worked, offers Undo.
  void _report(
    BuildContext context,
    String message, {
    VoidCallback? undo,
    String? undone,
  }) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      TabangSnackBar(
        content: Text(message),
        duration: const Duration(seconds: 6),
        action: undo == null
            ? null
            : SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  undo();
                  if (undone != null) {
                    messenger.showSnackBar(
                      TabangSnackBar(content: Text(undone)),
                    );
                  }
                },
              ),
      ),
    );
  }

  Future<void> _openAddDrive() {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => _AddDriveDialog(
        onSubmit: (draft) {
          final drive = _repo.proposeBloodDrive(
            actorId: widget.currentUser.id,
            title: draft.title,
            venue: draft.venue,
            barangay: draft.barangay,
            startsAt: draft.startsAt,
            endsAt: draft.endsAt,
            expectedDonors: draft.expectedDonors,
            lat: draft.lat,
            lng: draft.lng,
            note: draft.note,
          );
          if (drive == null) return false;
          _report(
            context,
            '${drive.title} was sent for approval.',
            undo: () => _repo.withdrawDriveProposal(
              drive.id,
              actorId: widget.currentUser.id,
            ),
            undone: 'Proposal withdrawn.',
          );
          return true;
        },
      ),
    );
  }
}

/// What the add-drive form produces.
class _DriveDraft {
  const _DriveDraft({
    required this.title,
    required this.venue,
    required this.barangay,
    required this.startsAt,
    required this.endsAt,
    required this.expectedDonors,
    this.lat,
    this.lng,
    this.note,
  });

  final String title;
  final String venue;
  final String barangay;
  final DateTime startsAt;
  final DateTime endsAt;
  final int expectedDonors;

  /// True OSM coordinates of the pinned venue, when the proposer placed it on
  /// the map. Null falls back to the barangay centroid.
  final double? lat;
  final double? lng;
  final String? note;
}

/// Venue, barangay, window and headcount for a proposed drive.
class _AddDriveDialog extends StatefulWidget {
  const _AddDriveDialog({required this.onSubmit});

  /// Returns true when the drive was accepted, so the dialog can close.
  final bool Function(_DriveDraft draft) onSubmit;

  @override
  State<_AddDriveDialog> createState() => _AddDriveDialogState();
}

class _AddDriveDialogState extends State<_AddDriveDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _venue = TextEditingController();
  final _donors = TextEditingController(text: '60');
  final _note = TextEditingController();

  String? _barangay;

  /// Venue pin in the map frame. The barangay is detected from it when the
  /// proposer places it on the map.
  LatLng? _pin;
  DateTime _startDate = DateTime.now().add(const Duration(days: 7));
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 15, minute: 0);

  DateTime get _startsAt => DateTime(
    _startDate.year,
    _startDate.month,
    _startDate.day,
    _startTime.hour,
    _startTime.minute,
  );
  DateTime get _endsAt => DateTime(
    _startDate.year,
    _startDate.month,
    _startDate.day,
    _endTime.hour,
    _endTime.minute,
  );

  @override
  void dispose() {
    _title.dispose();
    _venue.dispose();
    _donors.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Opens the map picker; a chosen point fills [_pin] and, when it lands
  /// inside a barangay, auto-detects [_barangay].
  Future<void> _pickLocation() async {
    final result = await showDialog<MapLocation>(
      context: context,
      builder: (context) => MapLocationPicker(initial: _pin),
    );
    if (result == null) return;
    setState(() {
      _pin = result.point;
      if (result.barangay != null) _barangay = result.barangay;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a blood drive'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The drive is sent to the chapter admin for approval before '
                  'donors see it.',
                  style: TextStyle(fontSize: 13.5, color: context.textMuted),
                ),
                const SizedBox(height: TabangSpace.md),
                TextFormField(
                  controller: _title,
                  decoration: const InputDecoration(
                    labelText: 'Drive title',
                    hintText: 'e.g. Barangay Ruparan Health Drive',
                    isDense: true,
                  ),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Give the drive a title'
                      : null,
                ),
                const SizedBox(height: TabangSpace.sm),
                TextFormField(
                  controller: _venue,
                  decoration: const InputDecoration(
                    labelText: 'Venue',
                    hintText: 'e.g. Ruparan Covered Court',
                    isDense: true,
                  ),
                  validator: (value) =>
                      (value ?? '').trim().isEmpty ? 'Where is it held?' : null,
                ),
                const SizedBox(height: TabangSpace.md),
                OutlinedButton.icon(
                  onPressed: _pickLocation,
                  icon: const Icon(Icons.place_outlined, size: 17),
                  label: Text(
                    _pin == null
                        ? 'Pin the venue on the map'
                        : 'Venue pinned · change location',
                  ),
                ),
                if (_pin != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    _barangay == null
                        ? 'That point is outside a barangay — tap inside one.'
                        : 'Barangay detected: $_barangay (filled in below, '
                              'editable).',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: _barangay == null
                          ? TabangColors.danger
                          : context.textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: TabangSpace.sm),
                TabangDropdown<String>(
                  initialValue: _barangay,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Barangay',
                    isDense: true,
                  ),
                  items: [
                    for (final name in DigosBarangays.all)
                      DropdownMenuItem(value: name, child: Text(name)),
                  ],
                  onChanged: (value) => setState(() => _barangay = value),
                  validator: (value) =>
                      value == null ? 'Which barangay hosts it?' : null,
                ),
                const SizedBox(height: TabangSpace.sm),
                Row(
                  children: [
                    Expanded(
                      child: _picker(
                        context,
                        label: 'Date',
                        value: formatDate(_startDate),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _startDate,
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(
                              const Duration(days: 365),
                            ),
                          );
                          if (picked != null) {
                            setState(() => _startDate = picked);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    Expanded(
                      child: _picker(
                        context,
                        label: 'Starts',
                        value: _startTime.format(context),
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: _startTime,
                          );
                          if (picked != null) {
                            setState(() => _startTime = picked);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    Expanded(
                      child: _picker(
                        context,
                        label: 'Ends',
                        value: _endTime.format(context),
                        onTap: () async {
                          final picked = await showTimePicker(
                            context: context,
                            initialTime: _endTime,
                          );
                          if (picked != null) setState(() => _endTime = picked);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: TabangSpace.sm),
                TextFormField(
                  controller: _donors,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Expected donors',
                    isDense: true,
                  ),
                  validator: (value) {
                    final parsed = int.tryParse((value ?? '').trim());
                    if (parsed == null || parsed <= 0) {
                      return 'How many donors do you expect?';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: TabangSpace.sm),
                TextFormField(
                  controller: _note,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Note for the admin (optional)',
                    isDense: true,
                  ),
                ),
              ],
            ),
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
            if (_formKey.currentState?.validate() != true) return;
            final accepted = widget.onSubmit(
              _DriveDraft(
                title: _title.text,
                venue: _venue.text,
                barangay: _barangay!,
                startsAt: _startsAt,
                endsAt: _endsAt,
                expectedDonors: int.parse(_donors.text.trim()),
                lat: _pin == null
                    ? null
                    : DigosVectorMap.fromMapFrame(_pin!).latitude,
                lng: _pin == null
                    ? null
                    : DigosVectorMap.fromMapFrame(_pin!).longitude,
                note: _note.text,
              ),
            );
            if (!accepted) {
              // The window is the only thing the form cannot validate inline.
              ScaffoldMessenger.of(context).showSnackBar(
                const TabangSnackBar(
                  content: Text('The drive must end after it starts.'),
                ),
              );
              return;
            }
            Navigator.pop(context);
          },
          child: const Text('Send for approval'),
        ),
      ],
    );
  }

  Widget _picker(
    BuildContext context, {
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(TabangRadius.sm),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, isDense: true),
        child: Text(value, style: const TextStyle(fontSize: 14)),
      ),
    );
  }
}
