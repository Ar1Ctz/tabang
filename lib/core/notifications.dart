import 'package:flutter/material.dart';

import 'models.dart';
import 'repository.dart';

/// What a notification is about. Mirrors the kinds the chapter backend sends
/// so the icon, tone and "Important" grouping stay consistent everywhere.
enum NotificationKind {
  warning,
  account,
  request,
  application,
  message,
  drive,
  stock,
  report,
  system,
}

/// One entry in a person's notification inbox.
///
/// Notifications are derived from the live study data (warnings, request
/// statuses, applications, unread messages, drives, stock levels) rather than
/// stored separately, so they can never disagree with the screens they talk
/// about. [id] is stable for a given event, which is what the read store keys
/// on: once an event is marked read it stays read, and a later change to the
/// same record (a new status, a new message) produces a new id and therefore a
/// fresh unread entry.
@immutable
class AppNotification {
  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.icon,
    this.isImportant = false,
    this.createdAt,
    this.startsRead = false,
  });

  final String id;
  final NotificationKind kind;
  final String title;
  final String body;
  final IconData icon;

  /// Warnings, decisions and things waiting for the reader's attention.
  final bool isImportant;
  final DateTime? createdAt;

  /// True when the underlying record is already acknowledged elsewhere (for
  /// example a warning confirmed at sign-in). It stays seen unless the user
  /// explicitly marks it unread in the inbox.
  final bool startsRead;
}

/// Read, unread and pinned state for derived notifications.
///
/// The store is a thin view over [TabangRepository]'s persisted notification
/// snapshot. Every change goes through the repository's action queue, so when
/// the app is connected to the backend the same state is saved there and
/// survives a reload or another device. Offline and in widget tests it simply
/// lives in the in-memory repository snapshot.
///
/// Three sets are kept per user:
///  * `read` — notifications whose event has been seen;
///  * `unread` — explicit "mark as unread" overrides, including for records
///    that start read (for example an already-acknowledged warning);
///  * `pinned` — notifications starred to stay visible in the bell tray even
///    after they are read.
class NotificationReadStore extends ChangeNotifier {
  NotificationReadStore._() {
    _signature = _repoSignature();
    _repo.addListener(_syncFromRepository);
  }

  static final NotificationReadStore instance = NotificationReadStore._();
  final TabangRepository _repo = TabangRepository.instance;
  late String _signature;

  String _repoSignature() {
    String part(Set<String> ids) {
      final list = ids.toList()..sort();
      return list.join('\u0001');
    }

    // Repository state is keyed by user; the store only needs a change signal.
    final users = <String>{
      for (final u in _repo.users) u.id,
      TabangRepository.chapterAccountId,
    }.toList()..sort();
    final buffer = StringBuffer();
    for (final uid in users) {
      buffer
        ..write(uid)
        ..write('\u0002')
        ..write(part(_repo.notificationReadFor(uid)))
        ..write('\u0003')
        ..write(part(_repo.notificationUnreadFor(uid)))
        ..write('\u0003')
        ..write(part(_repo.notificationPinnedFor(uid)))
        ..write('\u0002');
    }
    return buffer.toString();
  }

  void _syncFromRepository() {
    final next = _repoSignature();
    if (next == _signature) return;
    _signature = next;
    notifyListeners();
  }

  bool isRead(String userId, String notificationId) =>
      _repo.notificationReadFor(userId).contains(notificationId);

  bool isUnread(String userId, AppNotification item) {
    if (_repo.notificationUnreadFor(userId).contains(item.id)) return true;
    return !item.startsRead && !isRead(userId, item.id);
  }

  int unreadCount(String userId, List<AppNotification> items) =>
      items.where((item) => isUnread(userId, item)).length;

  bool isPinned(String userId, String notificationId) =>
      _repo.notificationPinnedFor(userId).contains(notificationId);

  /// General updates the reader dismissed from the bell popover with Clear.
  /// This is session-only on purpose: it hides rows from the tray, never marks
  /// them read, and the full inbox keeps showing them as unread.
  final Map<String, Set<String>> _clearedFromTray = {};

  /// True when [notificationId] was cleared from the popover tray without
  /// being marked read.
  bool isClearedFromTray(String userId, String notificationId) =>
      _clearedFromTray[userId]?.contains(notificationId) ?? false;

  /// Dismisses [notificationIds] from the popover tray only. Their unread
  /// state is untouched, so the inbox still lists them and Mark all read there
  /// still applies. Pinning a cleared item or marking it unread again brings
  /// it back to the tray.
  void clearFromTray(String userId, Iterable<String> notificationIds) {
    final current = _clearedFromTray[userId];
    final next = {...?current, ...notificationIds};
    if (next.length == (current?.length ?? 0)) return;
    _clearedFromTray[userId] = next;
    notifyListeners();
  }

  void _restoreCleared(String userId, Iterable<String> notificationIds) {
    final cleared = _clearedFromTray[userId];
    if (cleared == null) return;
    final before = cleared.length;
    cleared.removeAll(notificationIds);
    if (cleared.length == before) return;
    if (cleared.isEmpty) _clearedFromTray.remove(userId);
    notifyListeners();
  }

  int pinnedCount(String userId) => _repo.notificationPinnedFor(userId).length;

  void _write(
    String userId, {
    Set<String>? read,
    Set<String>? unread,
    Set<String>? pinned,
  }) {
    _repo.setNotificationState(
      userId,
      read: read ?? _repo.notificationReadFor(userId),
      unread: unread ?? _repo.notificationUnreadFor(userId),
      pinned: pinned ?? _repo.notificationPinnedFor(userId),
    );
  }

  void markRead(String userId, String notificationId) =>
      markManyRead(userId, [notificationId]);

  void markUnread(String userId, String notificationId) =>
      markManyUnread(userId, [notificationId]);

  void markManyRead(String userId, Iterable<String> notificationIds) {
    final ids = notificationIds.toList(growable: false);
    if (ids.isEmpty) return;
    final read = {..._repo.notificationReadFor(userId), ...ids};
    final unread = {..._repo.notificationUnreadFor(userId)}..removeAll(ids);
    _write(userId, read: read, unread: unread);
  }

  void markManyUnread(String userId, Iterable<String> notificationIds) {
    final ids = notificationIds.toList(growable: false);
    if (ids.isEmpty) return;
    final read = {..._repo.notificationReadFor(userId)}..removeAll(ids);
    final unread = {..._repo.notificationUnreadFor(userId), ...ids};
    _write(userId, read: read, unread: unread);
    // Marking unread again is an explicit request to see it in the tray.
    _restoreCleared(userId, ids);
  }

  void markAllRead(String userId, Iterable<AppNotification> items) {
    final read = {..._repo.notificationReadFor(userId)};
    final unread = {..._repo.notificationUnreadFor(userId)};
    for (final item in items) {
      unread.remove(item.id);
      if (!item.startsRead) read.add(item.id);
    }
    _write(userId, read: read, unread: unread);
  }

  void markAllUnread(
    String userId,
    Iterable<AppNotification> items, {
    bool includeStartsRead = false,
  }) {
    final read = {..._repo.notificationReadFor(userId)};
    final unread = {..._repo.notificationUnreadFor(userId)};
    for (final item in items) {
      if (item.startsRead && !includeStartsRead) continue;
      read.remove(item.id);
      unread.add(item.id);
    }
    _write(userId, read: read, unread: unread);
  }

  void pin(String userId, String notificationId) =>
      setPinned(userId, notificationId, true);

  void unpin(String userId, String notificationId) =>
      setPinned(userId, notificationId, false);

  void setPinned(String userId, String notificationId, bool pinned) {
    final next = {..._repo.notificationPinnedFor(userId)};
    final changed = pinned
        ? next.add(notificationId)
        : next.remove(notificationId);
    if (!changed) return;
    _write(userId, pinned: next);
    if (pinned) _restoreCleared(userId, [notificationId]);
  }

  void setManyPinned(
    String userId,
    Iterable<String> notificationIds,
    bool pinned,
  ) {
    final ids = notificationIds.toList(growable: false);
    if (ids.isEmpty) return;
    final next = {..._repo.notificationPinnedFor(userId)};
    final before = next.length;
    if (pinned) {
      next.addAll(ids);
    } else {
      next.removeAll(ids);
    }
    if (next.length == before) return;
    _write(userId, pinned: next);
  }

  /// Used by tests so one case cannot leak notification state into the next.
  void resetForTesting() {
    _repo.clearNotificationStateForTesting();
    if (_clearedFromTray.isNotEmpty) {
      _clearedFromTray.clear();
      notifyListeners();
    }
    _syncFromRepository();
  }
}

const List<String> _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _shortDate(DateTime date) =>
    '${_monthNames[date.month - 1]} ${date.day}, ${date.year}';

String _dayKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

String _preview(String text, {int max = 120}) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.length <= max) return clean;
  return '${clean.substring(0, max - 1).trimRight()}…';
}

/// Builds the inbox for [user] from the current repository state.
///
/// Community members hear about their own account: warnings, their requests,
/// their donor registration, unread messages, upcoming drives and blood types
/// with no stock. Staff and admins additionally get the work queues that are
/// waiting on them: requests to verify, donor applications, drives to approve,
/// user reports and critical shortages.
List<AppNotification> buildNotifications(
  AppUser user,
  TabangRepository repo, {
  DateTime? now,
}) {
  final clock = now ?? DateTime.now();
  final items = <AppNotification>[];
  final staffSide = user.role.isAdminSide;

  // ---- account warnings (everyone) -------------------------------------
  for (final warning in repo.warningsFor(user.id)) {
    items.add(
      AppNotification(
        id: 'warning:${warning.id}',
        kind: NotificationKind.warning,
        title: 'Account warning · Level ${warning.level}',
        body: _preview(warning.message, max: 150),
        icon: Icons.warning_amber_rounded,
        isImportant: true,
        createdAt: warning.issuedAt,
        startsRead: warning.acknowledgedAt != null,
      ),
    );
  }

  // ---- the user's own blood requests ------------------------------------
  final ownRequests =
      repo.requests.where((r) => r.requesterId == user.id).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  for (final r in ownRequests) {
    final summary =
        '${r.bloodType.label} ${r.component.label} for ${r.patientAlias} '
        'at ${r.hospital}';
    final id = 'request:${r.id}:${r.status.name}';
    switch (r.status) {
      case RequestStatus.pendingReview:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.request,
            title: 'Request ${r.id} is awaiting verification',
            body: '$summary · awaiting staff review',
            icon: Icons.hourglass_top_rounded,
            createdAt: r.createdAt,
          ),
        );
      case RequestStatus.open:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.request,
            title: 'Request ${r.id} is now open',
            body:
                '$summary · ${r.unitsOutstanding} '
                'unit${r.unitsOutstanding == 1 ? '' : 's'} still needed',
            icon: Icons.campaign_outlined,
            isImportant: true,
            createdAt: r.createdAt,
          ),
        );
      case RequestStatus.matched:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.request,
            title: 'Request ${r.id} is matched',
            body:
                '$summary · ${r.unitsFulfilled} of ${r.unitsNeeded} reserved'
                '${r.scheduledFor != null ? ' · pick-up ${_shortDate(r.scheduledFor!)}' : ''}',
            icon: Icons.fact_check_outlined,
            isImportant: true,
            createdAt: r.createdAt,
          ),
        );
      case RequestStatus.fulfilled:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.request,
            title: 'Request ${r.id} was fulfilled',
            body: '$summary · all units released',
            icon: Icons.check_circle_outline,
            isImportant: true,
            createdAt: r.createdAt,
          ),
        );
      case RequestStatus.rejected:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.request,
            title: 'Request ${r.id} was not approved',
            body:
                '$summary${r.reviewNote?.trim().isNotEmpty == true ? ' · ${_preview(r.reviewNote!, max: 110)}' : ''}',
            icon: Icons.report_gmailerrorred_outlined,
            isImportant: true,
            createdAt: r.createdAt,
          ),
        );
      case RequestStatus.cancelled:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.request,
            title: 'Request ${r.id} was cancelled',
            body: summary,
            icon: Icons.cancel_outlined,
            createdAt: r.createdAt,
          ),
        );
    }
  }

  // ---- the user's donor registration ------------------------------------
  final application = repo.donorApplicationFor(user.id);
  if (application != null) {
    final docs = application.requestedDocuments;
    final id = 'application:${application.id}:${application.status.name}';
    switch (application.status) {
      case DonorApplicationStatus.pending:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.application,
            title: 'Donor registration submitted',
            body:
                'Bring your ID to the PRC chapter for screening · '
                '${_shortDate(application.submittedAt)}',
            icon: Icons.assignment_turned_in_outlined,
            createdAt: application.submittedAt,
          ),
        );
      case DonorApplicationStatus.documentsRequested:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.application,
            title: 'Donor registration: documents requested',
            body: [
              if (docs.isNotEmpty) 'Bring or send: ${docs.join(', ')}',
              if (application.staffNote?.trim().isNotEmpty == true)
                _preview(application.staffNote!, max: 110),
              if (docs.isEmpty &&
                  application.staffNote?.trim().isNotEmpty != true)
                'Open Donor Hub to see what is needed.',
            ].join(' · '),
            icon: Icons.description_outlined,
            isImportant: true,
            createdAt: application.submittedAt,
          ),
        );
      case DonorApplicationStatus.verified:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.application,
            title: 'You are a verified blood donor',
            body: 'Matching requests can now reach you.',
            icon: Icons.verified_user_outlined,
            isImportant: true,
            createdAt: application.submittedAt,
          ),
        );
      case DonorApplicationStatus.rejected:
        items.add(
          AppNotification(
            id: id,
            kind: NotificationKind.application,
            title: 'Donor registration not accepted',
            body: application.staffNote?.trim().isNotEmpty == true
                ? application.staffNote!.trim()
                : 'Visit the PRC chapter to talk to staff.',
            icon: Icons.assignment_late_outlined,
            isImportant: true,
            createdAt: application.submittedAt,
          ),
        );
    }
  }

  // ---- unread messages ---------------------------------------------------
  final messageItems = <AppNotification>[];
  for (final thread in repo.threadsFor(user.id)) {
    final unread = thread.unreadCountFor(user.id);
    if (unread <= 0) continue;
    final last = thread.lastMessage;
    final otherAlias = thread.isGroup
        ? (thread.groupName ?? 'Group conversation')
        : (thread.participantAId == user.id
              ? thread.participantBAlias
              : thread.participantAAlias);
    messageItems.add(
      AppNotification(
        id: 'message:${thread.id}:${last?.id ?? unread}',
        kind: NotificationKind.message,
        title: 'New message from $otherAlias',
        body: last != null && last.text.trim().isNotEmpty
            ? '$unread unread · “${_preview(last.text, max: 84)}”'
            : '$unread unread message${unread == 1 ? '' : 's'}',
        icon: Icons.chat_bubble_outline,
        createdAt: last?.sentAt,
      ),
    );
  }
  items.addAll(messageItems);

  // ---- drives and stock --------------------------------------------------
  if (staffSide) {
    // Work queues waiting on chapter staff.
    final pendingRequests = repo.staffRequestQueue
        .where(
          (r) =>
              r.status == RequestStatus.pendingReview &&
              r.requesterId != user.id,
        )
        .toList();
    for (final r in pendingRequests) {
      items.add(
        AppNotification(
          id: 'staff:request:${r.id}:pendingReview',
          kind: NotificationKind.request,
          title: 'Request ${r.id} needs verification',
          body:
              '${r.bloodType.label} · ${r.component.label} · '
              '${r.unitsNeeded} unit${r.unitsNeeded == 1 ? '' : 's'} for '
              '${r.staffPatientLabel}'
              '${r.hasPatientName ? ' (${r.patientAlias})' : ''}',
          icon: Icons.fact_check_outlined,
          isImportant: true,
          createdAt: r.createdAt,
        ),
      );
    }

    for (final a in repo.openDonorApplications) {
      final applicant = repo.userById(a.userId);
      items.add(
        AppNotification(
          id: 'staff:application:${a.id}:${a.status.name}',
          kind: NotificationKind.application,
          title: a.status == DonorApplicationStatus.documentsRequested
              ? 'Donor applicant is completing requirements'
              : 'Donor application needs review',
          body:
              '${applicant?.alias ?? 'An applicant'} '
              '${a.hasExistingCard ? 'already has a PRC donor card' : 'is registering a new donor card'}'
              '${a.preferredVisit != null ? ' · visit ${_shortDate(a.preferredVisit!)}' : ''}',
          icon: Icons.assignment_ind_outlined,
          isImportant: a.status == DonorApplicationStatus.pending,
          createdAt: a.submittedAt,
        ),
      );
    }

    for (final d in repo.pendingDrives) {
      items.add(
        AppNotification(
          id: 'staff:drive:${d.id}',
          kind: NotificationKind.drive,
          title: 'Blood drive awaiting approval',
          body:
              '${d.title} · ${d.venue}, ${d.barangay} · '
              '${_shortDate(d.startsAt)}',
          icon: Icons.event_available_outlined,
          isImportant: true,
          createdAt: d.startsAt,
        ),
      );
    }

    for (final report in repo.reports) {
      if (report.status != ReportStatus.open) continue;
      items.add(
        AppNotification(
          id: 'staff:report:${report.id}',
          kind: NotificationKind.report,
          title: 'User report needs review',
          body:
              '${report.reportedAlias}: ${report.reason}'
              '${report.details?.trim().isNotEmpty == true ? ' · ${_preview(report.details!, max: 96)}' : ''}',
          icon: Icons.flag_outlined,
          isImportant: true,
          createdAt: report.createdAt,
        ),
      );
    }

    final today = _dayKey(clock);
    for (final type in repo.criticalShortageTypes) {
      items.add(
        AppNotification(
          id: 'staff:shortage:${type.name}:$today',
          kind: NotificationKind.stock,
          title: 'Critical shortage: ${type.label}',
          body:
              'No ${type.label} units in stock · review donors or schedule a drive',
          icon: Icons.bloodtype_outlined,
          isImportant: true,
          createdAt: clock,
        ),
      );
    }
  } else {
    // Upcoming drives: the next two that have not ended yet.
    final upcoming = repo.drives.where((d) => d.endsAt.isAfter(clock)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    for (final d in upcoming.take(2)) {
      items.add(
        AppNotification(
          id: 'drive:${d.id}:${d.startsAt.toIso8601String()}',
          kind: NotificationKind.drive,
          title: 'Upcoming blood drive: ${d.title}',
          body:
              '${_shortDate(d.startsAt)} · ${d.venue}, ${d.barangay} · walk-ins welcome',
          icon: Icons.event_outlined,
          createdAt: d.startsAt,
        ),
      );
    }

    final today = _dayKey(clock);
    for (final type in repo.criticalShortageTypes) {
      items.add(
        AppNotification(
          id: 'shortage:${type.name}:$today',
          kind: NotificationKind.stock,
          title: '${type.label} is out of stock',
          body:
              'No ${type.label} units in stock right now'
              '${type == user.bloodType ? ' · as a ${type.label} donor you may be a match' : ''}',
          icon: Icons.water_drop_outlined,
          createdAt: clock,
        ),
      );
    }
  }

  // Newest first inside each group; entries without a timestamp go last.
  int byNewest(AppNotification a, AppNotification b) {
    final at = a.createdAt;
    final bt = b.createdAt;
    if (at == null && bt == null) return a.title.compareTo(b.title);
    if (at == null) return 1;
    if (bt == null) return -1;
    final cmp = bt.compareTo(at);
    return cmp != 0 ? cmp : a.id.compareTo(b.id);
  }

  final important = items.where((n) => n.isImportant).toList()..sort(byNewest);
  final general = items.where((n) => !n.isImportant).toList()..sort(byNewest);
  return [...important, ...general];
}
