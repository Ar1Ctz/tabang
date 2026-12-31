import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:tabang/core/repository.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/wire.dart';

/// Integration smoke test. The process and test database are isolated from any
/// running study. No hosted account, Google session or project key is needed.
Future<void> main() async {
  final dir = await Directory.systemTemp.createTemp('tabang-test-');
  final file = File('${dir.path}/test.json');
  final adminPassword = 'study-${DateTime.now().microsecondsSinceEpoch}';
  Process? server;
  var url = '';
  var counter = 1;
  void check(bool value, String label) {
    if (!value) throw StateError(label);
  }

  bool listEquals(List<dynamic> a, List<dynamic> b) =>
      a.length == b.length &&
      List.generate(a.length, (i) => a[i] == b[i]).every((same) => same);

  Future<void> start() async {
    final child = await Process.start(
      Platform.resolvedExecutable,
      ['server/main.dart'],
      environment: {
        'PORT': '0',
        'HOST': '127.0.0.1',
        'TABANG_DATA': file.path,
        'TABANG_ADMIN_PASSWORD': adminPassword,
        if (Platform.isWindows)
          'SystemRoot': Platform.environment['SystemRoot']!,
      },
      includeParentEnvironment: false,
    );
    server = child;
    child.stderr.transform(utf8.decoder).listen(stderr.write);
    final line = await child.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .firstWhere((s) => s.startsWith('TABANG on '))
        .timeout(const Duration(seconds: 60));
    url = '${line.split(' ')[2]}/api';
  }

  Future<void> stop() async {
    server?.kill();
    await server?.exitCode;
    server = null;
  }

  Future<Json> post(String path, Json fields, [String? token]) async {
    final reply = await http.post(
      Uri.parse('$url/$path'),
      headers: {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode(encodeValue(fields)),
    );
    final body = jsonDecode(utf8.decode(reply.bodyBytes));
    check(
      reply.statusCode == 200,
      '$path ${reply.statusCode}: ${body['error']}',
    );
    return body;
  }

  /// Sends a request that must be refused, and returns the server's message.
  Future<String> refused(String path, Json fields, [String? token]) async {
    final reply = await http.post(
      Uri.parse('$url/$path'),
      headers: {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      },
      body: jsonEncode(encodeValue(fields)),
    );
    final body = jsonDecode(utf8.decode(reply.bodyBytes));
    check(reply.statusCode != 200, '$path should have been refused');
    return '${body['error']}';
  }

  Json commandBody(String command, Json fields) => {
    'command': command,
    'args': {
      'operationId': (counter++).toRadixString(16).padLeft(32, '0'),
      ...fields,
    },
  };

  Future<Json> act(String token, String command, Json fields) =>
      post('action', commandBody(command, fields), token);
  try {
    await start();
    final form = {
      'firstName': 'Mira',
      'lastName': 'Sample',
      'alias': 'StudyMira',
      'barangay': 'Aplaya',
      'email': 'sample@example.test',
      'phone': '09999999999',
      'password': 'sample-use-only',
      'birthDate': '1995-05-04',
    };
    final minor = await refused('register', {
      ...form,
      'email': 'minor@example.test',
      'alias': 'StudyMinor',
      'birthDate': '${DateTime.now().year - 17}-01-15',
    });
    check(minor.contains('at least'), 'Under-18 registration must be refused');
    final missingBirth = await refused(
      'register',
      {...form, 'email': 'nobirth@example.test', 'alias': 'StudyNoBirth'}
        ..remove('birthDate'),
    );
    check(missingBirth.contains('birth date'), 'Birth date is required');
    final existingDonor = await refused('register', {
      ...form,
      'email': 'juan.delacruz@tabang.app',
      'alias': 'StudyJuan',
    });
    check(
      existingDonor.contains('already registered as a donor'),
      'Existing donors cannot register again',
    );
    final login = await post('register', form);
    final id = login['userId'] as String;
    final token = login['token'] as String;
    final repo = TabangRepository.instance;
    repo.loadState(login['data'], userId: id);
    check(
      repo.currentUser!.role == UserRole.user && repo.threads.isEmpty,
      'Community sign-in',
    );
    check(
      repo.users
          .where((u) => u.id != id)
          .every(
            (u) =>
                u.email.isEmpty &&
                u.phone.isEmpty &&
                u.birthDate == null &&
                u.weightKg == null,
          ),
      'Directory privacy',
    );
    check(
      repo.requests.every((r) => r.note == null && r.documents.isEmpty),
      'Request privacy',
    );
    check(
      repo.donationRegister.isEmpty && repo.registerExports.isEmpty,
      'Community login must not receive the staff donor register',
    );
    final setup = repo.currentUser!.copyWith(
      photoAsset: 'assets/images/avatars/avatar_002.png',
      onboardingCompleted: true,
      notifyChat: false,
    );
    final saved = await act(token, 'updateUser', {'updated': setup});
    repo.loadState(saved['data'], userId: id);
    check(
      repo.currentUser!.onboardingCompleted && !repo.currentUser!.notifyChat,
      'Setup',
    );
    final admin = await post('login', {
      'email': 'admin@tabang.app',
      'password': adminPassword,
    });
    final adminId = admin['userId'] as String;
    final staffToken = admin['token'] as String;
    final seededRegister = admin['data']['donationRegister'] as List;
    check(
      seededRegister.isNotEmpty &&
          (admin['data']['registerExports'] as List).isEmpty &&
          seededRegister.every(
            (raw) =>
                (raw as Map)['donorNumber'] is String &&
                (raw['donorNumber'] as String).startsWith('PRC8002-26') &&
                raw['donorClass'] is String &&
                raw['statusCode'] is String,
          ),
      'Staff login receives the seeded donor register',
    );
    // staffToken above belongs to the administrator. Provision a separate
    // clinical account in this disposable database to exercise the role split.
    const clinicalEmail = 'clinical@example.test';
    final clinicalAccount = await post('managed', {
      'firstName': 'Test',
      'lastName': 'Clinician',
      'alias': 'PinTester',
      'email': clinicalEmail,
      'phone': '',
      'barangay': 'Zone 1',
      'role': 'staff',
    }, staffToken);
    final clinical = await post('login', {
      'email': clinicalEmail,
      'password': clinicalAccount['password'],
    });
    final clinicalToken = clinical['token'] as String;
    final pin = {
      'actorId': clinical['userId'],
      'name': 'Study Clinic',
      'kind': 'clinic',
      'note': 'Ground floor',
      'lat': 6.75,
      'lng': 125.35,
    };
    await refused(
      'action',
      commandBody('requestFacility', {...pin, 'actorId': id}),
      token,
    );
    await refused(
      'action',
      commandBody('requestFacility', {...pin, 'lat': 0}),
      clinicalToken,
    );
    final proposed = await act(clinicalToken, 'requestFacility', pin);
    final pinId = proposed['data']['pendingFacilities'].single['id'] as String;
    final privateView = await post('sync', {}, token);
    check(
      (privateView['data']['pendingFacilities'] as List).isEmpty &&
          !jsonEncode(privateView).contains('Study Clinic') &&
          !jsonEncode(privateView).contains(pinId),
      'Community cannot see proposed pins',
    );
    final decision = {'id': pinId, 'actorId': adminId, 'approve': true};
    await refused(
      'action',
      commandBody('reviewFacility', {
        ...decision,
        'actorId': clinical['userId'],
      }),
      clinicalToken,
    );
    await refused(
      'action',
      commandBody('reviewFacility', decision),
      clinicalToken,
    );
    await act(staffToken, 'reviewFacility', decision);
    final queued = await act(staffToken, 'requestFacility', {
      ...pin,
      'actorId': adminId,
      'kind': 'hospital',
      'name': 'Queued Hospital',
    });
    final queuedId = queued['data']['pendingFacilities'].single['id'] as String;
    final appointment = repo.bloodBankSlots().first;
    final submission = <String, dynamic>{
      'requesterId': id,
      'patientAlias': 'Patient A',
      'bloodType': BloodType.oPos,
      'component': BloodComponent.packedRbc,
      'unitsNeeded': 1,
      'hospital': 'Demo facility',
      'barangay': 'Aplaya',
      'urgency': RequestUrgency.routine,
      'source': RequestSource.donorNetwork,
      'postToDonorNetwork': true,
      'scheduledFor': appointment,
      'documents': [
        for (final kind in RequestDocuments.required)
          {
            'kind': kind,
            'fileName': 'sample.pdf',
            'bytes': base64Encode(utf8.encode('%PDF-1.7\n%%EOF')),
            'sizeBytes': 14,
          },
      ],
    };
    final request = await act(token, 'addRequest', submission);
    final requestId = request['data']['requests'][0]['id'];
    final amended = await act(token, 'addRequest', {
      ...submission,
      'editId': requestId,
      'patientAlias': 'Revised sample',
    });
    check(
      amended['data']['requests'].length == request['data']['requests'].length,
      'Edit must not duplicate a pending request',
    );
    final pending = await post('sync', {}, staffToken);
    check(
      pending['data']['requests'][0]['id'] == requestId &&
          pending['data']['requests'][0]['patientAlias'] == 'Revised sample' &&
          pending['data']['requests'][0]['documents'].length == 3,
      'Staff submission',
    );
    await act(staffToken, 'verifyRequest', {
      'requestId': requestId,
      'actorId': adminId,
      'unitIds': [],
    });
    final refreshed = await post('sync', {}, token);
    check(
      refreshed['data']['requests'][0]['status'] == 'open',
      'Request review',
    );
    check(
      (refreshed['data']['donationRegister'] as List).isEmpty &&
          (refreshed['data']['registerExports'] as List).isEmpty,
      'Community sync must not expose staff register records',
    );
    await act(token, 'cancelRequest', {'requestId': requestId, 'actorId': id});
    await act(token, 'sendStaffFeedback', {
      'userId': id,
      'category': 'Help',
      'message': 'Sample note',
    });
    await act(staffToken, 'addBloodUnit', {
      'actorId': adminId,
      'bloodType': BloodType.aPos,
      'component': BloodComponent.plasma,
      'storageBay': 'P1',
      'barcode': 'STUDY-TEST-001',
    });

    // Donor register: recording a donation appends a ledger row and export
    // history logs outputs, all persisted through the back-end snapshot.
    final recorded = await act(staffToken, 'recordDonation', {
      'userId': 'USR-008',
      'component': 'platelets',
    });
    final registerAfter = recorded['data']['donationRegister'] as List;
    final newRows = registerAfter
        .cast<Map>()
        .where(
          (row) =>
              row['donorId'] == 'USR-008' &&
              row['statusCode'] == '1ST' &&
              row['donorClass'] == 'NEW' &&
              row['component'] == 'platelets' &&
              row['siteKind'] == 'walkIn' &&
              row['remarks'] == 'NR',
        )
        .toList();
    check(newRows.length == 1, 'Donation recording appends a register row');
    final allRowIds = registerAfter
        .cast<Map>()
        .map((row) => row['id'] as String)
        .toList();
    final logArgs = {
      'format': 'excel',
      'fileName': 'tabang-donor-register-study.xlsx',
      'rowCount': registerAfter.length,
      'scope': 'All records',
      'rowIds': allRowIds,
    };
    final denied = await refused('action', {
      'command': 'logRegisterExport',
      'args': {
        'operationId': (counter++).toRadixString(16).padLeft(32, '0'),
        ...logArgs,
      },
    }, token);
    check(
      denied.toLowerCase().contains('unavailable') ||
          denied.toLowerCase().contains('staff'),
      'Community accounts cannot log register exports',
    );
    final logged = await act(staffToken, 'logRegisterExport', logArgs);
    var exports = logged['data']['registerExports'] as List;
    check(
      exports.length == 1 &&
          (exports.first as Map)['id'] == 'REG-EXP-0001' &&
          (exports.first as Map)['format'] == 'excel' &&
          (exports.first as Map)['fileName'] ==
              'tabang-donor-register-study.xlsx' &&
          (exports.first as Map)['exportedById'] == adminId &&
          (exports.first as Map)['rowCount'] == registerAfter.length &&
          (exports.first as Map)['scope'] == 'All records' &&
          listEquals((exports.first as Map)['rowIds'] as List, allRowIds),
      'Staff export is logged with actor, format, row count and captured rows',
    );
    for (final badRows in [
      ['REG-BAD-1', 'REG-BAD-1'],
      ['REG-BAD-1', 'REG-BAD-2'],
      'not-a-list',
      [1, 2, 3],
    ]) {
      final badArgs = {
        'format': 'csv',
        'fileName': 'tabang-donor-register-study.csv',
        'rowCount': 3,
        'scope': 'This month',
        'rowIds': badRows,
      };
      final badDenied = await refused('action', {
        'command': 'logRegisterExport',
        'args': {
          'operationId': (counter++).toRadixString(16).padLeft(32, '0'),
          ...badArgs,
        },
      }, staffToken);
      check(
        badDenied.contains('Use valid export rows.'),
        'Invalid export row snapshot is refused ($badRows)',
      );
    }
    final pickedRowIds = allRowIds.sublist(0, 3);
    final loggedCsv = await act(staffToken, 'logRegisterExport', {
      'format': 'csv',
      'fileName': 'tabang-donor-register-study.csv',
      'rowCount': 3,
      'scope': 'This month',
      'rowIds': pickedRowIds,
    });
    exports = loggedCsv['data']['registerExports'] as List;
    check(
      exports.length == 2 &&
          exports.cast<Map>().any(
            (row) =>
                row['id'] == 'REG-EXP-0002' &&
                row['format'] == 'csv' &&
                row['scope'] == 'This month' &&
                row['exportedById'] == adminId &&
                listEquals(row['rowIds'] as List, pickedRowIds),
          ),
      'Export history increments, keeps scope and the captured rows',
    );
    final privateLog = await act(token, 'logDocumentExport', {
      'userId': id,
      'source': 'profile',
      'action': 'print',
      'fileName': 'sample.pdf',
      'paper': 'letter',
      'landscape': false,
    });
    check(
      (privateLog['data']['personalExports'] as List).length == 1 &&
          (privateLog['data']['registerExports'] as List).isEmpty,
      'Private print is owner only',
    );
    await post('logout', {}, token);
    await stop();
    await start();
    final back = await post('login', form);
    repo.loadState(back['data'], userId: id);
    check(
      repo.currentUser?.photoAsset == setup.photoAsset &&
          !repo.currentUser!.notifyChat,
      'Persisted setup',
    );
    check(
      repo.requests.first.status == RequestStatus.cancelled,
      'Persisted cancellation',
    );
    check(repo.threads.single.messages.length == 2, 'Persisted chat');
    check(
      repo.units.any((u) => u.barcode == 'STUDY-TEST-001'),
      'Inventory persisted',
    );
    check(
      repo.donationRegister.isEmpty && repo.registerExports.isEmpty,
      'Community session after restart still hides the register',
    );
    final adminAgain = await post('login', {
      'email': 'admin@tabang.app',
      'password': adminPassword,
    });
    check(
      repo.personalExports.single.paper == PrintPaper.letter &&
          (adminAgain['data']['personalExports'] as List).isEmpty,
      'Private history persists and is not sent to staff',
    );
    final published = back['data']['approvedFacilities'].single as Json;
    check(
      repo.approvedFacilities.single.id == pinId &&
          repo.approvedFacilities.single.name == pin['name'] &&
          published.length == 6 &&
          published.keys.toSet().containsAll([
            'id',
            'name',
            'kind',
            'note',
            'lat',
            'lng',
          ]) &&
          !jsonEncode(back).contains('Queued Hospital') &&
          adminAgain['data']['pendingFacilities'].single['id'] == queuedId,
      'Restart preserves approved pins and keeps the review queue private',
    );
    final rejected = await act(
      adminAgain['token'] as String,
      'reviewFacility',
      {'actorId': adminId, 'id': queuedId, 'approve': false},
    );
    check(
      (rejected['data']['pendingFacilities'] as List).isEmpty &&
          rejected['data']['approvedFacilities'].single['id'] == pinId,
      'Rejection clears only the pending pin',
    );
    final persistedRegister = adminAgain['data']['donationRegister'] as List;
    check(
      persistedRegister.cast<Map>().any(
        (row) =>
            row['donorId'] == 'USR-008' &&
            row['statusCode'] == '1ST' &&
            row['donorClass'] == 'NEW' &&
            row['component'] == 'platelets',
      ),
      'Donor register entry persisted across restart',
    );
    final persistedExports = adminAgain['data']['registerExports'] as List;
    check(
      persistedExports.length == 2 &&
          persistedExports.cast<Map>().any(
            (row) =>
                row['id'] == 'REG-EXP-0001' &&
                row['fileName'] == 'tabang-donor-register-study.xlsx' &&
                row['exportedById'] == adminId &&
                listEquals(row['rowIds'] as List, allRowIds),
          ) &&
          persistedExports.cast<Map>().any(
            (row) =>
                row['id'] == 'REG-EXP-0002' &&
                row['fileName'] == 'tabang-donor-register-study.csv' &&
                row['scope'] == 'This month' &&
                listEquals(row['rowIds'] as List, pickedRowIds),
          ),
      'Register export history and captured rows persist across restart',
    );
    // The next export continues the counter after the restart.
    final nextLog = await act(
      adminAgain['token'] as String,
      'logRegisterExport',
      {
        'format': 'pdf',
        'paper': 'tabloid',
        'landscape': false,
        'action': 'download',
        'fileName': 'tabang-donor-register-study.pdf',
        'rowCount': registerAfter.length,
        'scope': 'All records',
      },
    );
    final nextExports = nextLog['data']['registerExports'] as List;
    check(
      nextExports.cast<Map>().any(
        (row) =>
            row['id'] == 'REG-EXP-0003' &&
            row['paper'] == 'tabloid' &&
            row['landscape'] == false &&
            (row['rowIds'] as List).isEmpty,
      ),
      'Export numbering continues after restart',
    );
    final staffLog = await act(
      adminAgain['token'] as String,
      'logDocumentExport',
      {
        'userId': adminId,
        'source': 'inventory',
        'action': 'download',
        'fileName': 'tabang-inventory-ledger-2026-12-30-120115-234567.pdf',
        'reportSnapshot': {
          'generatedAt': '2026-12-30T12:01:15',
          'rows': [
            ['STUDY-TEST-001', 'O+', 'WB', 'Bay 1', '2027-01-01', 'Available'],
          ],
        },
        'paper': 'legal',
        'landscape': true,
      },
    );
    check(
      (staffLog['data']['registerExports'] as List).length == 4 &&
          (staffLog['data']['personalExports'] as List).isEmpty,
      'Staff reports do not mix with member prints',
    );
    await stop();
    await start();
    final reportLogin = await post('login', {
      'email': 'admin@tabang.app',
      'password': adminPassword,
    });
    final report = (reportLogin['data']['registerExports'] as List)
        .cast<Map>()
        .singleWhere((r) => r['source'] == 'inventory');
    check(
      report['reportSnapshot']['rows'][0][0] == 'STUDY-TEST-001' &&
          report['landscape'] == true,
      'Saved report table and layout survive API restart',
    );
    stdout.writeln(
      'PASS - registration, privacy, setup, facility pins, review, cancellation, chat, inventory, donor register, export tracking, restart and login',
    );
  } finally {
    await stop();
    if (await file.exists()) await file.delete();
    if (await dir.list().isEmpty) await dir.delete();
  }
}
