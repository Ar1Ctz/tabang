import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/core/wire.dart';

void main() {
  final repo = TabangRepository.instance;
  const staff = 'USR-010';
  const admin = 'USR-011';
  const community = ['USR-001', 'USR-009', 'USR-038'];

  bool propose({
    String actor = staff,
    String name = 'North Clinic',
    String kind = 'clinic',
    String note = 'West entrance',
    double lat = 6.75,
    double lng = 125.35,
  }) => repo.requestFacility(
    actorId: actor,
    name: name,
    kind: kind,
    note: note,
    lat: lat,
    lng: lng,
  );

  setUp(repo.resetForTesting);
  tearDown(() {
    repo.onCommand = null;
    repo.operationId = null;
    repo.resetForTesting();
  });

  test('only staff and admins can submit, and only admins decide once', () {
    final before = repo.changes;
    for (final actor in [
      ...community,
      'missing',
      TabangRepository.chapterAccountId,
    ]) {
      expect(propose(actor: actor), isFalse);
    }
    expect(repo.changes, before);
    expect(propose(), isTrue);
    final id = repo.pendingFacilities.single.id;
    for (final actor in [...community, staff, 'missing']) {
      for (final approve in [true, false]) {
        expect(
          repo.reviewFacility(id, actorId: actor, approve: approve),
          isFalse,
        );
      }
    }
    expect(repo.changes, before + 1);
    expect(repo.approvedFacilities, isEmpty);
    expect(repo.reviewFacility(id, actorId: admin, approve: true), isTrue);
    expect(repo.reviewFacility(id, actorId: admin, approve: false), isFalse);
    expect(repo.pendingFacilities, isEmpty);
    expect(repo.approvedFacilities.single.id, id);
    expect(repo.changes, before + 2);
  });

  test('admin requests still need review; rejection cannot affect a retry', () {
    expect(propose(actor: admin), isTrue);
    final oldId = repo.pendingFacilities.single.id;
    expect(repo.approvedFacilities, isEmpty);
    expect(repo.reviewFacility(oldId, actorId: admin, approve: false), isTrue);
    expect(repo.pendingFacilities, isEmpty);
    expect(propose(), isTrue);
    expect(repo.pendingFacilities.single.id, isNot(oldId));
    expect(repo.reviewFacility(oldId, actorId: admin, approve: true), isFalse);
    expect(repo.approvedFacilities, isEmpty);
  });

  test('signed-in accounts cannot impersonate staff or bypass suspension', () {
    expect(propose(), isTrue);
    final id = repo.pendingFacilities.single.id;
    repo.currentUser = repo.userById(community.first);
    expect(repo.pendingFacilities, isEmpty);
    expect(propose(name: 'Second Clinic'), isFalse);
    repo.currentUser = repo.userById(staff);
    expect(repo.reviewFacility(id, actorId: admin, approve: true), isFalse);
    repo.setUserStatus(staff, AccountStatus.suspended);
    expect(propose(name: 'Second Clinic'), isFalse);
  });

  test(
    'validates pin kind, public text, contact details and duplicate names',
    () {
      for (final name in [
        '',
        '  ',
        '---',
        '123',
        'a' * 101,
        ...DigosFacilities.names,
        ' Philippine Red Cross - DAVAO del Sur Chapter ',
        'Digos   doctors hospital',
      ]) {
        expect(propose(name: name), isFalse, reason: name);
      }
      for (final contact in [
        'desk@example.test',
        '09171234567',
        '+63 (917) 123-4567',
        '555 0123',
        'https://example.test',
        '@desk',
      ]) {
        expect(propose(name: 'Clinic $contact'), isFalse, reason: contact);
        expect(propose(note: contact), isFalse, reason: contact);
      }
      expect(propose(note: 'x' * 201), isFalse);
      expect(propose(kind: 'chapter'), isFalse);
      expect(
        propose(name: '  North   Clinic ', note: '  West entrance  '),
        isTrue,
      );
      expect(repo.pendingFacilities.single.name, 'North Clinic');
      expect(repo.pendingFacilities.single.note, 'West entrance');
      expect(propose(name: 'NORTH-CLINIC', kind: 'hospital'), isFalse);
      expect(
        repo.reviewFacility(
          repo.pendingFacilities.single.id,
          actorId: admin,
          approve: true,
        ),
        isTrue,
      );
      expect(propose(name: 'North Clinic.'), isFalse);
    },
  );

  test('checks the city perimeter in map frame but preserves real coordinates', () {
    expect(propose(lat: double.nan), isFalse);
    expect(propose(lng: double.infinity), isFalse);
    expect(propose(lat: 0, lng: 0), isFalse);
    expect(
      propose(lat: 6.94, lng: 125.38),
      isFalse,
    ); // Inside camera bounds only.
    // These two points change sides of the perimeter after applying the offset.
    expect(propose(lat: 6.721), isFalse);
    expect(propose(lat: 6.954, lng: 125.32), isTrue);
    expect(repo.pendingFacilities.single.lat, 6.954);
    expect(repo.pendingFacilities.single.lng, 125.32);
  });

  test('snapshots persist both queues but community only gets public pins', () {
    final legacy = repo.exportState()
      ..remove('approvedFacilities')
      ..remove('pendingFacilities');
    expect(propose(), isTrue);
    final publicId = repo.pendingFacilities.single.id;
    expect(
      repo.reviewFacility(publicId, actorId: admin, approve: true),
      isTrue,
    );
    expect(
      propose(name: 'Unlisted Hospital', kind: 'hospital', note: 'Annex C'),
      isTrue,
    );
    final pendingId = repo.pendingFacilities.single.id;
    final disk = jsonEncode(repo.exportState());
    repo.resetForTesting();
    expect(repo.pendingFacilities, isEmpty);
    expect(repo.approvedFacilities, isEmpty);
    repo.loadState(jsonDecode(disk));
    for (final actor in [admin, staff]) {
      final view = repo.viewFor(repo.userById(actor)!);
      expect(view['pendingFacilities'].single['id'], pendingId);
    }
    for (final actor in community) {
      final view = repo.viewFor(repo.userById(actor)!);
      expect(view['pendingFacilities'], isEmpty);
      for (final hidden in [pendingId, 'Unlisted Hospital', 'Annex C']) {
        expect(jsonEncode(view), isNot(contains(hidden)));
      }
      expect(view['approvedFacilities'].single, {
        'id': publicId,
        'name': 'North Clinic',
        'kind': 'clinic',
        'note': 'West entrance',
        'lat': 6.75,
        'lng': 125.35,
      });
    }
    repo.loadState(legacy);
    expect(repo.approvedFacilities, isEmpty);
    expect(repo.pendingFacilities, isEmpty);
  });

  test(
    'only successful actions are queued and server replay uses the same id',
    () {
      final commands = <String>[];
      final args = <Json>[];
      repo.onCommand = (command, fields) {
        commands.add(command);
        args.add(fields);
      };
      expect(propose(), isTrue);
      expect(propose(), isFalse);
      final id = repo.pendingFacilities.single.id;
      expect(repo.reviewFacility(id, actorId: staff, approve: false), isFalse);
      expect(repo.reviewFacility(id, actorId: admin, approve: true), isTrue);
      expect(commands, ['requestFacility', 'reviewFacility']);
      expect(args.last['id'], id);
      expect(args.last['approve'], isTrue);
      repo.onCommand = null;
      repo.resetForTesting();
      repo.operationId = args.first['operationId'];
      expect(propose(), isTrue);
      expect(repo.pendingFacilities.single.id, id);
    },
  );
}
