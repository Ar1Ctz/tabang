part of 'repository.dart';

/// The server stores a complete snapshot. Clients only receive a projection
/// for their own account, including signed-in staff's moderation workspace.
extension RepositoryState on TabangRepository {
  Json exportState() => {
    'users': encodeValue(_users),
    'units': encodeValue(_units),
    'removedUnits': encodeValue(_removedUnits),
    'requests': encodeValue(_requests),
    'responses': encodeValue(_responses),
    'warnings': encodeValue(_warnings),
    'threads': encodeValue(_threads),
    'reports': encodeValue(_reports),
    'activity': encodeValue(_activity),
    'drives': encodeValue(_drives),
    'approvedFacilities': encodeValue(_approvedFacilities),
    'pendingFacilities': encodeValue(_pendingFacilities),
    'content': encodeValue(_content),
    'donorApplications': encodeValue(_donorApplications),
    'donationRegister': encodeValue(donationRegister),
    'registerExports': encodeValue(_registerExports),
    'personalExports': encodeValue(_personalExports),
    'registerDefaultColumns': _registerDefaultColumns == null
        ? null
        : registerColumnNames(_registerDefaultColumns!),
    'registerUserColumns': {
      for (final e in _registerUserColumns.entries)
        e.key: registerColumnNames(e.value),
    },
    'nextRegister': _nextRegisterNumber,
    'nextRegisterExport': _nextRegisterExportNumber,
    'driveInterests': _driveInterests.toList(),
    'blocks': _blocks.toList(),
    'unblockedAt': encodeValue(_unblockedAt),
    'targets': encodeValue(_readinessTargets),
    'nextDrive': _nextDriveNumber,
    'seen': {
      for (final e in _tabSeen.entries) e.key: {...e.value},
    },
    'tours': {
      for (final e in _tabToursSeen.entries) e.key: [...e.value],
    },
    'notifications': {
      for (final uid in {
        ..._notificationRead.keys,
        ..._notificationUnread.keys,
        ..._notificationPinned.keys,
      })
        uid: {
          'read': [...?_notificationRead[uid]],
          'unread': [...?_notificationUnread[uid]],
          'pinned': [...?_notificationPinned[uid]],
        },
    },
    'keywords': {
      for (final e in TabangRepository.moderationKeywords.entries)
        e.key.name: [...e.value],
    },
  };

  void loadState(Json data, {String? userId}) {
    List<T> rows<T>(String name, T Function(Json) decode) =>
        (data[name] as List).map((item) => decode(item as Json)).toList();
    _users
      ..clear()
      ..addAll(rows('users', readAppUser));
    _units
      ..clear()
      ..addAll(rows('units', readBloodUnit));
    _removedUnits
      ..clear()
      ..addAll(rows('removedUnits', readRemovedUnitRecord));
    _requests
      ..clear()
      ..addAll(rows('requests', readBloodRequest));
    _responses
      ..clear()
      ..addAll(rows('responses', readRequestResponse));
    _warnings
      ..clear()
      ..addAll(rows('warnings', readAccountWarning));
    _threads
      ..clear()
      ..addAll(rows('threads', readChatThread));
    _reports
      ..clear()
      ..addAll(rows('reports', readUserReport));
    _activity
      ..clear()
      ..addAll(rows('activity', readActivityEvent));
    _drives
      ..clear()
      ..addAll(rows('drives', readBloodDrive));
    // Pre-pin snapshots have neither list. Clear both on account changes too.
    _approvedFacilities.clear();
    _pendingFacilities.clear();
    if (data.containsKey('approvedFacilities')) {
      _approvedFacilities.addAll(
        rows('approvedFacilities', readFacilityRequest),
      );
    }
    if (data.containsKey('pendingFacilities')) {
      _pendingFacilities.addAll(rows('pendingFacilities', readFacilityRequest));
    }
    _content
      ..clear()
      ..addAll(rows('content', readContentItem));
    _donorApplications
      ..clear()
      ..addAll(rows('donorApplications', readDonorApplication));
    if (data.containsKey('donationRegister')) {
      _donationRegister
        ..clear()
        ..addAll(rows('donationRegister', readDonationRegisterEntry));
    } else {
      // Snapshots written before the register existed keep their account
      // progress: rebuild the synthetic ledger from the loaded donors.
      _seedDonationRegisterFromUsers();
    }
    _personalExports.clear();
    if (data.containsKey('personalExports')) {
      _personalExports.addAll(
        rows('personalExports', readRegisterExportRecord),
      );
    }
    if (data.containsKey('registerExports')) {
      _registerExports
        ..clear()
        ..addAll(rows('registerExports', readRegisterExportRecord));
    } else {
      _registerExports.clear();
    }
    // Older snapshots have no column preferences; they fall back to the
    // built-in views.
    _registerDefaultColumns = readRegisterColumns(
      data['registerDefaultColumns'],
    );
    _registerUserColumns.clear();
    final storedColumns = data['registerUserColumns'];
    if (storedColumns is Json) {
      for (final e in storedColumns.entries) {
        final columns = readRegisterColumns(e.value);
        if (columns != null) _registerUserColumns[e.key] = columns;
      }
    }
    _nextRegisterNumber =
        (data['nextRegister'] as num?)?.toInt() ?? _nextRegisterId();
    _nextRegisterExportNumber =
        (data['nextRegisterExport'] as num?)?.toInt() ??
        _nextRegisterExportId();
    _driveInterests
      ..clear()
      ..addAll(List<String>.from(data['driveInterests']));
    _blocks
      ..clear()
      ..addAll(List<String>.from(data['blocks']));
    _unblockedAt
      ..clear()
      ..addAll(
        (data['unblockedAt'] as Json).map(
          (k, v) => MapEntry(k, DateTime.parse(v)),
        ),
      );
    _readinessTargets = readReadinessTargets(data['targets']);
    _nextDriveNumber = data['nextDrive'];
    _tabSeen
      ..clear()
      ..addAll(
        (data['seen'] as Json).map(
          (k, v) => MapEntry(k, Map<String, int>.from(v)),
        ),
      );
    _tabToursSeen
      ..clear()
      ..addAll(
        ((data['tours'] ?? const <String, dynamic>{}) as Json).map(
          (k, v) => MapEntry(k, Set<String>.from(v as List)),
        ),
      );
    _notificationRead.clear();
    _notificationUnread.clear();
    _notificationPinned.clear();
    final notificationState =
        (data['notifications'] ?? const <String, dynamic>{}) as Json;
    notificationState.forEach((uid, raw) {
      final entry = raw as Json;
      Set<String> ids(String key) =>
          Set<String>.from((entry[key] as List?) ?? const <dynamic>[]);
      if (ids('read').isNotEmpty) _notificationRead[uid] = ids('read');
      if (ids('unread').isNotEmpty) _notificationUnread[uid] = ids('unread');
      if (ids('pinned').isNotEmpty) _notificationPinned[uid] = ids('pinned');
    });
    TabangRepository.moderationKeywords
      ..clear()
      ..addAll(
        (data['keywords'] as Json).map(
          (k, v) =>
              MapEntry(ModerationFlag.values.byName(k), List<String>.from(v)),
        ),
      );
    EligibilityEngine.directory
      ..clear()
      ..addAll(
        ((data['eligibility'] ?? <String, dynamic>{}) as Json).map(
          (k, v) => MapEntry(k, List<String>.from(v)),
        ),
      );
    currentUser = userId == null ? null : userById(userId);
    _notify();
  }

  Json viewFor(AppUser viewer) {
    final data = exportState();
    final id = viewer.id;
    data['seen'] = {if (_tabSeen[id] != null) id: _tabSeen[id]};
    data['tours'] = {
      if (_tabToursSeen[id] != null) id: [..._tabToursSeen[id]!],
    };
    data['notifications'] = {
      if (_notificationRead[id] != null ||
          _notificationUnread[id] != null ||
          _notificationPinned[id] != null)
        id: {
          'read': [...?_notificationRead[id]],
          'unread': [...?_notificationUnread[id]],
          'pinned': [...?_notificationPinned[id]],
        },
    };
    // Do not return private activity to staff, even in an admin snapshot.
    data['personalExports'] = viewer.role.isAdminSide
        ? const <dynamic>[]
        : encodeValue(
            _personalExports
                .where((record) => record.exportedById == id)
                .toList(),
          );
    // The donor register and its export history are chapter-staff records.
    // Staff receive the full snapshot; community views get empty lists only.
    if (viewer.role.isAdminSide) return data;
    data['pendingFacilities'] = const <dynamic>[];
    data['donationRegister'] = const <dynamic>[];
    data['registerExports'] = const <dynamic>[];
    data['registerDefaultColumns'] = null;
    data['registerUserColumns'] = const <String, dynamic>{};
    data['nextRegister'] = 1;
    data['nextRegisterExport'] = 1;
    final chats = threadsFor(id);
    final revealed = {
      for (final thread in chats)
        if (!thread.isGroup &&
            thread.identityRevealed &&
            !isBlockedBetween(thread.participantAId, thread.participantBId))
          thread.participantAId == id
              ? thread.participantBId
              : thread.participantAId,
    };
    Json profile(AppUser u) {
      if (u.id == id) return encodeValue(u) as Json;
      final show = revealed.contains(u.id);
      final donor = u.role == UserRole.donor;
      return encodeValue(
        AppUser(
          id: u.id,
          alias: u.alias,
          role: u.role,
          photoAsset: u.photoAsset,
          firstName: show ? u.firstName : '',
          middleName: show ? u.middleName : null,
          lastName: show ? u.lastName : '',
          email: show ? u.email : '',
          phone: show ? u.phone : '',
          barangay: donor && u.shareBarangay ? u.barangay : '',
          registeredOn: DateTime(2000),
          bloodType: donor ? u.bloodType : null,
          status: u.status,
          isAvailable: u.isAvailable,
          shareBarangay: u.shareBarangay,
          onboardingCompleted: true,
        ),
      ) as Json;
    }

    final mine = {
      for (final r in _requests)
        if (r.requesterId == id) r.id,
    };
    final publicIds = communityRequests.map((r) => r.id).toSet();
    bool pair(String key) => key.split('|').contains(id);
    return {
      ...data,
      'users': _users.map(profile).toList(),
      'eligibility': {
        for (final u in donors)
          if (u.id != id)
            u.id: [
              if (EligibilityEngine.evaluate(u).isEligible) 'default',
              for (final c in BloodComponent.values)
                if (EligibilityEngine.evaluate(u, component: c).isEligible)
                  c.name,
            ],
      },
      'units': [
        for (final u in _units)
          if (u.reservedBy == id)
            encodeValue(u)
          else
            {
              ...encodeValue(u) as Json,
              'reservedBy': null,
              'reservationNote': null,
              'reservedAt': null,
            },
      ],
      'removedUnits': [],
      // The patient's actual name is a staff-only fact; community views
      // receive the tokenized reference only, for their own requests too.
      'requests': [
        for (final r in _requests)
          if (mine.contains(r.id))
            {...encodeValue(r) as Json, 'patientName': null}
          else if (publicIds.contains(r.id))
            {
              ...encodeValue(r) as Json,
              'patientName': null,
              'note': null,
              'documents': [],
              'scheduledFor': null,
              'reviewNote': null,
              'reviewedById': null,
              'assignedUnitIds': [],
            },
      ],
      'responses': encodeValue(
        _responses.where((r) => mine.contains(r.requestId) || r.donorId == id),
      ),
      'warnings': encodeValue(_warnings.where((w) => w.userId == id)),
      'threads': encodeValue(chats),
      'reports': encodeValue(_reports.where((r) => r.reporterId == id)),
      'activity': [
        for (final e in _activity.where(
          (e) =>
              e.actorId == id ||
              (e.subjectId == id && e.kind != ActivityKind.report),
        ))
          {...encodeValue(e) as Json, 'summary': _communityActivitySummary(e)},
      ],
      'drives': [
        for (final d in _drives)
          if (d.proposedById == id)
            encodeValue(d)
          else if (d.isLive)
            {
              ...encodeValue(d) as Json,
              'proposedById': null,
              'reviewNote': null,
              'reviewedById': null,
            },
      ],
      'donorApplications': encodeValue(
        _donorApplications.where((a) => a.userId == id),
      ),
      'driveInterests': _driveInterests.where(pair).toList(),
      'blocks': _blocks.where(pair).toList(),
      'unblockedAt': {
        for (final e in _unblockedAt.entries)
          if (pair(e.key)) e.key: e.value.toIso8601String(),
      },
    };
  }

  /// Request activity can be read by its requester, and older snapshots
  /// wrote the staff-visible patient name into the summary text. Project
  /// those lines using the request id (and a unit-hold suffix) only; the
  /// staff view still carries the original audit text.
  String _communityActivitySummary(ActivityEvent event) {
    if (event.kind != ActivityKind.requestSubmitted &&
        event.kind != ActivityKind.requestVerified) {
      return event.summary;
    }
    final summary = event.summary;
    final edit = RegExp(
      r'^(Submitted|Updated) request (REQ-[A-Za-z0-9_-]+) for ',
    ).firstMatch(summary);
    if (edit != null) return '${edit.group(1)} request ${edit.group(2)}';
    final verified = RegExp(r'^Verified request (REQ-[A-Za-z0-9_-]+) for ')
        .firstMatch(summary);
    if (verified != null) {
      final hold = RegExp(r' · (\d+) unit hold$').firstMatch(summary);
      return 'Verified request ${verified.group(1)}'
          '${hold == null ? '' : ' · ${hold.group(1)} unit hold'}';
    }
    final reopened = RegExp(
      r'^Reopened request (REQ-[A-Za-z0-9_-]+) for review after an undo',
    ).firstMatch(summary);
    if (reopened != null) {
      return 'Reopened request ${reopened.group(1)} for review after an undo';
    }
    return summary;
  }

  int _nextRegisterId() {
    var next = 1;
    for (final entry in _donationRegister) {
      final number = int.tryParse(entry.id.split('-').last);
      if (number != null && number >= next) next = number + 1;
    }
    return next;
  }

  int _nextRegisterExportId() {
    var next = 1;
    for (final entry in _registerExports) {
      final number = int.tryParse(entry.id.split('-').last);
      if (number != null && number >= next) next = number + 1;
    }
    return next;
  }
}
