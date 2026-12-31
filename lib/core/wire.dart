// Typed wire format shared by the Flutter client and Dart server.
import 'dart:convert';
import 'dart:typed_data';

import 'models.dart';

typedef Json = Map<String, dynamic>;

Object? encodeValue(Object? value) {
  if (value is DateTime) return value.toIso8601String();
  if (value is Enum) return value.name;
  if (value is Uint8List) return base64Encode(value);
  if (value is Iterable) return value.map(encodeValue).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), encodeValue(v)));
  }
  if (value is BloodUnit) {
    return <String, dynamic>{
      'barcode': encodeValue(value.barcode),
      'bloodType': encodeValue(value.bloodType),
      'component': encodeValue(value.component),
      'storageBay': encodeValue(value.storageBay),
      'status': encodeValue(value.status),
      'collectedOn': encodeValue(value.collectedOn),
      'expiresOn': encodeValue(value.expiresOn),
      'reservedBy': encodeValue(value.reservedBy),
      'reservationNote': encodeValue(value.reservationNote),
      'reservedAt': encodeValue(value.reservedAt),
    };
  }
  if (value is RemovedUnitRecord) {
    return <String, dynamic>{
      'unit': encodeValue(value.unit),
      'removedAt': encodeValue(value.removedAt),
      'removedById': encodeValue(value.removedById),
      'restored': encodeValue(value.restored),
    };
  }
  if (value is AccountWarning) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'userId': encodeValue(value.userId),
      'level': encodeValue(value.level),
      'message': encodeValue(value.message),
      'issuedById': encodeValue(value.issuedById),
      'issuedByAlias': encodeValue(value.issuedByAlias),
      'issuedAt': encodeValue(value.issuedAt),
      'acknowledgedAt': encodeValue(value.acknowledgedAt),
    };
  }
  if (value is AppUser) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'firstName': encodeValue(value.firstName),
      'middleName': encodeValue(value.middleName),
      'lastName': encodeValue(value.lastName),
      'alias': encodeValue(value.alias),
      'email': encodeValue(value.email),
      'phone': encodeValue(value.phone),
      'barangay': encodeValue(value.barangay),
      'role': encodeValue(value.role),
      'photoAsset': encodeValue(value.photoAsset),
      'registeredOn': encodeValue(value.registeredOn),
      'bloodType': encodeValue(value.bloodType),
      'birthDate': encodeValue(value.birthDate),
      'weightKg': encodeValue(value.weightKg),
      'status': encodeValue(value.status),
      'warningCount': encodeValue(value.warningCount),
      'suspensionReason': encodeValue(value.suspensionReason),
      'lastDonationDate': encodeValue(value.lastDonationDate),
      'lastDonationComponent': encodeValue(value.lastDonationComponent),
      'totalDonations': encodeValue(value.totalDonations),
      'isAvailable': encodeValue(value.isAvailable),
      'lastActiveAt': encodeValue(value.lastActiveAt),
      'bloodCardVerified': encodeValue(value.bloodCardVerified),
      'shareBarangay': encodeValue(value.shareBarangay),
      'notifyRequests': encodeValue(value.notifyRequests),
      'notifyChat': encodeValue(value.notifyChat),
      'notifyNews': encodeValue(value.notifyNews),
      'onboardingCompleted': encodeValue(value.onboardingCompleted),
      'allowedComponents': encodeValue(value.allowedComponents),
    };
  }
  if (value is RequestDocument) {
    return <String, dynamic>{
      'kind': encodeValue(value.kind),
      'fileName': encodeValue(value.fileName),
      'bytes': encodeValue(value.bytes),
      'previewAsset': encodeValue(value.previewAsset),
      'sizeBytes': encodeValue(value.sizeBytes),
    };
  }
  if (value is BloodRequest) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'requesterId': encodeValue(value.requesterId),
      'patientAlias': encodeValue(value.patientAlias),
      'patientName': encodeValue(value.patientName),
      'bloodType': encodeValue(value.bloodType),
      'component': encodeValue(value.component),
      'unitsNeeded': encodeValue(value.unitsNeeded),
      'hospital': encodeValue(value.hospital),
      'barangay': encodeValue(value.barangay),
      'urgency': encodeValue(value.urgency),
      'createdAt': encodeValue(value.createdAt),
      'status': encodeValue(value.status),
      'unitsFulfilled': encodeValue(value.unitsFulfilled),
      'source': encodeValue(value.source),
      'note': encodeValue(value.note),
      'documents': encodeValue(value.documents),
      'scheduledFor': encodeValue(value.scheduledFor),
      'postToDonorNetwork': encodeValue(value.postToDonorNetwork),
      'reviewNote': encodeValue(value.reviewNote),
      'reviewedById': encodeValue(value.reviewedById),
      'assignedUnitIds': encodeValue(value.assignedUnitIds),
    };
  }
  if (value is RequestResponse) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'requestId': encodeValue(value.requestId),
      'donorId': encodeValue(value.donorId),
      'donorAlias': encodeValue(value.donorAlias),
      'createdAt': encodeValue(value.createdAt),
      'message': encodeValue(value.message),
      'status': encodeValue(value.status),
    };
  }
  if (value is UserReport) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'reporterId': encodeValue(value.reporterId),
      'reporterAlias': encodeValue(value.reporterAlias),
      'reportedUserId': encodeValue(value.reportedUserId),
      'reportedAlias': encodeValue(value.reportedAlias),
      'reason': encodeValue(value.reason),
      'details': encodeValue(value.details),
      'createdAt': encodeValue(value.createdAt),
      'threadId': encodeValue(value.threadId),
      'status': encodeValue(value.status),
    };
  }
  if (value is ChatMessage) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'senderId': encodeValue(value.senderId),
      'senderAlias': encodeValue(value.senderAlias),
      'text': encodeValue(value.text),
      'sentAt': encodeValue(value.sentAt),
      'flag': encodeValue(value.flag),
      'flagReason': encodeValue(value.flagReason),
      'sentAsChapter': encodeValue(value.sentAsChapter),
    };
  }
  if (value is ChatThread) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'participantAId': encodeValue(value.participantAId),
      'participantAAlias': encodeValue(value.participantAAlias),
      'participantBId': encodeValue(value.participantBId),
      'participantBAlias': encodeValue(value.participantBAlias),
      'messages': encodeValue(value.messages),
      'identityRevealed': encodeValue(value.identityRevealed),
      'groupName': encodeValue(value.groupName),
      'memberIds': encodeValue(value.memberIds),
      'memberReadAt': encodeValue(value.memberReadAt),
      'identityRevealRequestedBy': encodeValue(value.identityRevealRequestedBy),
      'isMuted': encodeValue(value.isMuted),
      'unblockedAt': encodeValue(value.unblockedAt),
      'participantAReadAt': encodeValue(value.participantAReadAt),
      'participantBReadAt': encodeValue(value.participantBReadAt),
    };
  }
  if (value is DonorApplication) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'userId': encodeValue(value.userId),
      'submittedAt': encodeValue(value.submittedAt),
      'status': encodeValue(value.status),
      'hasExistingCard': encodeValue(value.hasExistingCard),
      'cardNumber': encodeValue(value.cardNumber),
      'preferredVisit': encodeValue(value.preferredVisit),
      'note': encodeValue(value.note),
      'requestedDocuments': encodeValue(value.requestedDocuments),
      'staffNote': encodeValue(value.staffNote),
    };
  }
  if (value is FacilityRequest) {
    return <String, dynamic>{
      'id': value.id,
      'name': value.name,
      'note': value.note,
      'kind': value.kind,
      'lat': value.lat,
      'lng': value.lng,
    };
  }
  if (value is BloodDrive) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'title': encodeValue(value.title),
      'venue': encodeValue(value.venue),
      'barangay': encodeValue(value.barangay),
      'startsAt': encodeValue(value.startsAt),
      'endsAt': encodeValue(value.endsAt),
      'expectedDonors': encodeValue(value.expectedDonors),
      'isOpenForRegistration': encodeValue(value.isOpenForRegistration),
      'photoAsset': encodeValue(value.photoAsset),
      'approval': encodeValue(value.approval),
      'proposedById': encodeValue(value.proposedById),
      'reviewedById': encodeValue(value.reviewedById),
      'reviewNote': encodeValue(value.reviewNote),
      'lat': encodeValue(value.lat),
      'lng': encodeValue(value.lng),
    };
  }
  if (value is ContentItem) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'title': encodeValue(value.title),
      'subtitle': encodeValue(value.subtitle),
      'body': encodeValue(value.body),
      'tag': encodeValue(value.tag),
      'category': encodeValue(value.category),
      'imageAsset': encodeValue(value.imageAsset),
    };
  }
  if (value is ReadinessTargets) {
    return <String, dynamic>{
      'unitTarget': encodeValue(value.unitTarget),
      'donorTarget': encodeValue(value.donorTarget),
      'requestPressureCap': encodeValue(value.requestPressureCap),
      'communityTarget': encodeValue(value.communityTarget),
    };
  }
  if (value is DonationRegisterEntry) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'donorId': encodeValue(value.donorId),
      'donatedAt': encodeValue(value.donatedAt),
      'donorName': encodeValue(value.donorName),
      'age': encodeValue(value.age),
      'sex': encodeValue(value.sex),
      'donorNumber': encodeValue(value.donorNumber),
      'bloodType': encodeValue(value.bloodType),
      'component': encodeValue(value.component),
      'site': encodeValue(value.site),
      'siteKind': encodeValue(value.siteKind),
      'remarks': encodeValue(value.remarks),
      'statusCode': encodeValue(value.statusCode),
      'donorClass': encodeValue(value.donorClass),
      'address': encodeValue(value.address),
      'contact': encodeValue(value.contact),
    };
  }
  if (value is RegisterExportRecord) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'exportedAt': encodeValue(value.exportedAt),
      'exportedById': encodeValue(value.exportedById),
      'exportedByAlias': encodeValue(value.exportedByAlias),
      'format': encodeValue(value.format),
      'fileName': encodeValue(value.fileName),
      'rowCount': encodeValue(value.rowCount),
      'source': value.source.name,
      if (value.reportSnapshot != null)
        'reportSnapshot': value.reportSnapshot!.toJson(),
      'action': value.action?.name,
      'paper': value.paper?.name,
      'landscape': value.landscape,
      'scope': encodeValue(value.scope),
      'rowIds': encodeValue(value.rowIds),
      'columns': encodeValue(value.columns),
    };
  }
  if (value is ActivityEvent) {
    return <String, dynamic>{
      'id': encodeValue(value.id),
      'kind': encodeValue(value.kind),
      'actorId': encodeValue(value.actorId),
      'actorAlias': encodeValue(value.actorAlias),
      'subjectId': encodeValue(value.subjectId),
      'subjectAlias': encodeValue(value.subjectAlias),
      'summary': encodeValue(value.summary),
      'at': encodeValue(value.at),
    };
  }
  return value;
}

BloodUnit readBloodUnit(Json data) => BloodUnit(
  barcode: data['barcode'] as String,
  bloodType: BloodType.values.byName(data['bloodType'] as String),
  component: BloodComponent.values.byName(data['component'] as String),
  storageBay: data['storageBay'] as String,
  status: UnitStatus.values.byName(data['status'] as String),
  collectedOn: DateTime.parse(data['collectedOn'] as String),
  expiresOn: DateTime.parse(data['expiresOn'] as String),
  reservedBy: data['reservedBy'] == null ? null : data['reservedBy'] as String,
  reservationNote: data['reservationNote'] == null
      ? null
      : data['reservationNote'] as String,
  reservedAt: data['reservedAt'] == null
      ? null
      : DateTime.parse(data['reservedAt'] as String),
);

RemovedUnitRecord readRemovedUnitRecord(Json data) => RemovedUnitRecord(
  unit: readBloodUnit(data['unit'] as Json),
  removedAt: DateTime.parse(data['removedAt'] as String),
  removedById: data['removedById'] as String,
  restored: data['restored'] as bool,
);

AccountWarning readAccountWarning(Json data) => AccountWarning(
  id: data['id'] as String,
  userId: data['userId'] as String,
  level: data['level'] as int,
  message: data['message'] as String,
  issuedById: data['issuedById'] as String,
  issuedByAlias: data['issuedByAlias'] as String,
  issuedAt: DateTime.parse(data['issuedAt'] as String),
  acknowledgedAt: data['acknowledgedAt'] == null
      ? null
      : DateTime.parse(data['acknowledgedAt'] as String),
);

AppUser readAppUser(Json data) => AppUser(
  id: data['id'] as String,
  firstName: data['firstName'] as String,
  middleName: data['middleName'] == null ? null : data['middleName'] as String,
  lastName: data['lastName'] as String,
  alias: data['alias'] as String,
  email: data['email'] as String,
  phone: data['phone'] as String,
  barangay: data['barangay'] as String,
  role: UserRole.values.byName(data['role'] as String),
  photoAsset: data['photoAsset'] == null ? null : data['photoAsset'] as String,
  registeredOn: DateTime.parse(data['registeredOn'] as String),
  bloodType: data['bloodType'] == null
      ? null
      : BloodType.values.byName(data['bloodType'] as String),
  birthDate: data['birthDate'] == null
      ? null
      : DateTime.parse(data['birthDate'] as String),
  weightKg: data['weightKg'] == null
      ? null
      : (data['weightKg'] as num).toDouble(),
  status: AccountStatus.values.byName(data['status'] as String),
  warningCount: data['warningCount'] as int,
  suspensionReason: data['suspensionReason'] == null
      ? null
      : data['suspensionReason'] as String,
  lastDonationDate: data['lastDonationDate'] == null
      ? null
      : DateTime.parse(data['lastDonationDate'] as String),
  lastDonationComponent: data['lastDonationComponent'] == null
      ? null
      : BloodComponent.values.byName(data['lastDonationComponent'] as String),
  totalDonations: data['totalDonations'] as int,
  isAvailable: data['isAvailable'] as bool,
  lastActiveAt: data['lastActiveAt'] == null
      ? null
      : DateTime.parse(data['lastActiveAt'] as String),
  bloodCardVerified: data['bloodCardVerified'] as bool,
  shareBarangay: data['shareBarangay'] as bool,
  notifyRequests: data['notifyRequests'] as bool,
  notifyChat: data['notifyChat'] as bool,
  notifyNews: data['notifyNews'] as bool,
  onboardingCompleted: data['onboardingCompleted'] as bool,
  allowedComponents: data['allowedComponents'] == null
      ? null
      : (data['allowedComponents'] as List)
            .map((item) => BloodComponent.values.byName(item as String))
            .toList(),
);

RequestDocument readRequestDocument(Json data) => RequestDocument(
  kind: data['kind'] as String,
  fileName: data['fileName'] as String,
  bytes: data['bytes'] == null ? null : base64Decode(data['bytes'] as String),
  previewAsset: data['previewAsset'] == null
      ? null
      : data['previewAsset'] as String,
  sizeBytes: data['sizeBytes'] as int,
);

BloodRequest readBloodRequest(Json data) => BloodRequest(
  id: data['id'] as String,
  requesterId: data['requesterId'] as String,
  patientAlias: data['patientAlias'] as String,
  patientName: data['patientName'] == null
      ? null
      : data['patientName'] as String,
  bloodType: BloodType.values.byName(data['bloodType'] as String),
  component: BloodComponent.values.byName(data['component'] as String),
  unitsNeeded: data['unitsNeeded'] as int,
  hospital: data['hospital'] as String,
  barangay: data['barangay'] as String,
  urgency: RequestUrgency.values.byName(data['urgency'] as String),
  createdAt: DateTime.parse(data['createdAt'] as String),
  status: RequestStatus.values.byName(data['status'] as String),
  unitsFulfilled: data['unitsFulfilled'] as int,
  source: RequestSource.values.byName(data['source'] as String),
  note: data['note'] == null ? null : data['note'] as String,
  documents: (data['documents'] as List)
      .map((item) => readRequestDocument(item as Json))
      .toList(),
  scheduledFor: data['scheduledFor'] == null
      ? null
      : DateTime.parse(data['scheduledFor'] as String),
  postToDonorNetwork: data['postToDonorNetwork'] as bool,
  reviewNote: data['reviewNote'] == null ? null : data['reviewNote'] as String,
  reviewedById: data['reviewedById'] == null
      ? null
      : data['reviewedById'] as String,
  assignedUnitIds: (data['assignedUnitIds'] as List)
      .map((item) => item as String)
      .toList(),
);

RequestResponse readRequestResponse(Json data) => RequestResponse(
  id: data['id'] as String,
  requestId: data['requestId'] as String,
  donorId: data['donorId'] as String,
  donorAlias: data['donorAlias'] as String,
  createdAt: DateTime.parse(data['createdAt'] as String),
  message: data['message'] == null ? null : data['message'] as String,
  status: ResponseStatus.values.byName(data['status'] as String),
);

UserReport readUserReport(Json data) => UserReport(
  id: data['id'] as String,
  reporterId: data['reporterId'] as String,
  reporterAlias: data['reporterAlias'] as String,
  reportedUserId: data['reportedUserId'] as String,
  reportedAlias: data['reportedAlias'] as String,
  reason: data['reason'] as String,
  details: data['details'] == null ? null : data['details'] as String,
  createdAt: DateTime.parse(data['createdAt'] as String),
  threadId: data['threadId'] == null ? null : data['threadId'] as String,
  status: ReportStatus.values.byName(data['status'] as String),
);

ChatMessage readChatMessage(Json data) => ChatMessage(
  id: data['id'] as String,
  senderId: data['senderId'] as String,
  senderAlias: data['senderAlias'] as String,
  text: data['text'] as String,
  sentAt: DateTime.parse(data['sentAt'] as String),
  flag: ModerationFlag.values.byName(data['flag'] as String),
  flagReason: data['flagReason'] == null ? null : data['flagReason'] as String,
  sentAsChapter: data['sentAsChapter'] as bool,
);

ChatThread readChatThread(Json data) => ChatThread(
  id: data['id'] as String,
  participantAId: data['participantAId'] as String,
  participantAAlias: data['participantAAlias'] as String,
  participantBId: data['participantBId'] as String,
  participantBAlias: data['participantBAlias'] as String,
  messages: (data['messages'] as List)
      .map((item) => readChatMessage(item as Json))
      .toList(),
  identityRevealed: data['identityRevealed'] as bool,
  groupName: data['groupName'] == null ? null : data['groupName'] as String,
  memberIds: (data['memberIds'] as List).map((item) => item as String).toList(),
  memberReadAt: (data['memberReadAt'] as Json).map(
    (k, v) => MapEntry(k, DateTime.parse(v as String)),
  ),
  identityRevealRequestedBy: data['identityRevealRequestedBy'] == null
      ? null
      : data['identityRevealRequestedBy'] as String,
  isMuted: data['isMuted'] as bool,
  unblockedAt: data['unblockedAt'] == null
      ? null
      : DateTime.parse(data['unblockedAt'] as String),
  participantAReadAt: data['participantAReadAt'] == null
      ? null
      : DateTime.parse(data['participantAReadAt'] as String),
  participantBReadAt: data['participantBReadAt'] == null
      ? null
      : DateTime.parse(data['participantBReadAt'] as String),
);

DonorApplication readDonorApplication(Json data) => DonorApplication(
  id: data['id'] as String,
  userId: data['userId'] as String,
  submittedAt: DateTime.parse(data['submittedAt'] as String),
  status: DonorApplicationStatus.values.byName(data['status'] as String),
  hasExistingCard: data['hasExistingCard'] as bool,
  cardNumber: data['cardNumber'] == null ? null : data['cardNumber'] as String,
  preferredVisit: data['preferredVisit'] == null
      ? null
      : DateTime.parse(data['preferredVisit'] as String),
  note: data['note'] == null ? null : data['note'] as String,
  requestedDocuments: (data['requestedDocuments'] as List)
      .map((item) => item as String)
      .toList(),
  staffNote: data['staffNote'] == null ? null : data['staffNote'] as String,
);

FacilityRequest readFacilityRequest(Json data) => FacilityRequest(
  id: data['id'] as String,
  name: data['name'] as String,
  note: data['note'] as String,
  kind: data['kind'] as String,
  lat: (data['lat'] as num).toDouble(),
  lng: (data['lng'] as num).toDouble(),
);

BloodDrive readBloodDrive(Json data) => BloodDrive(
  id: data['id'] as String,
  title: data['title'] as String,
  venue: data['venue'] as String,
  barangay: data['barangay'] as String,
  startsAt: DateTime.parse(data['startsAt'] as String),
  endsAt: DateTime.parse(data['endsAt'] as String),
  expectedDonors: data['expectedDonors'] as int,
  isOpenForRegistration: data['isOpenForRegistration'] as bool,
  photoAsset: data['photoAsset'] == null ? null : data['photoAsset'] as String,
  approval: DriveApproval.values.byName(data['approval'] as String),
  proposedById: data['proposedById'] == null
      ? null
      : data['proposedById'] as String,
  reviewedById: data['reviewedById'] == null
      ? null
      : data['reviewedById'] as String,
  reviewNote: data['reviewNote'] == null ? null : data['reviewNote'] as String,
  lat: data['lat'] == null ? null : (data['lat'] as num).toDouble(),
  lng: data['lng'] == null ? null : (data['lng'] as num).toDouble(),
);

ContentItem readContentItem(Json data) => ContentItem(
  id: data['id'] as String,
  title: data['title'] as String,
  subtitle: data['subtitle'] as String,
  body: data['body'] as String,
  tag: data['tag'] as String,
  category: ContentCategory.values.byName(data['category'] as String),
  imageAsset: data['imageAsset'] == null ? null : data['imageAsset'] as String,
);

ReadinessTargets readReadinessTargets(Json data) => ReadinessTargets(
  unitTarget: data['unitTarget'] as int,
  donorTarget: data['donorTarget'] as int,
  requestPressureCap: data['requestPressureCap'] as int,
  communityTarget: data['communityTarget'] as int,
);

ActivityEvent readActivityEvent(Json data) => ActivityEvent(
  id: data['id'] as String,
  kind: ActivityKind.values.byName(data['kind'] as String),
  actorId: data['actorId'] as String,
  actorAlias: data['actorAlias'] as String,
  subjectId: data['subjectId'] == null ? null : data['subjectId'] as String,
  subjectAlias: data['subjectAlias'] == null
      ? null
      : data['subjectAlias'] as String,
  summary: data['summary'] as String,
  at: DateTime.parse(data['at'] as String),
);

DonationRegisterEntry readDonationRegisterEntry(Json data) =>
    DonationRegisterEntry(
      id: data['id'] as String,
      donorId: data['donorId'] as String,
      donatedAt: DateTime.parse(data['donatedAt'] as String),
      donorName: data['donorName'] as String,
      age: data['age'] == null ? null : (data['age'] as num).toInt(),
      sex: data['sex'] as String,
      donorNumber: data['donorNumber'] as String,
      bloodType: BloodType.values.byName(data['bloodType'] as String),
      component: BloodComponent.values.byName(data['component'] as String),
      site: data['site'] as String,
      siteKind: DonationSiteKind.values.byName(data['siteKind'] as String),
      remarks: data['remarks'] as String,
      statusCode: data['statusCode'] as String,
      donorClass: data['donorClass'] as String,
      address: data['address'] as String,
      contact: data['contact'] as String,
    );

RegisterExportRecord readRegisterExportRecord(
  Json data,
) => RegisterExportRecord(
  id: data['id'] as String,
  exportedAt: DateTime.parse(data['exportedAt'] as String),
  exportedById: data['exportedById'] as String,
  exportedByAlias: data['exportedByAlias'] as String,
  format: RegisterExportFormat.values.byName(data['format'] as String),
  fileName: data['fileName'] as String,
  rowCount: (data['rowCount'] as num).toInt(),
  source:
      ExportSource.values.asNameMap()[data['source']] ?? ExportSource.register,
  reportSnapshot: ReportSnapshot.read(
    data['reportSnapshot'],
    ExportSource.values.asNameMap()[data['source']] ?? ExportSource.register,
  ),
  action: ExportAction.values.asNameMap()[data['action']],
  paper: PrintPaper.values.asNameMap()[data['paper']],
  landscape: data['landscape'] as bool?,
  scope: data['scope'] as String? ?? 'All records',
  rowIds: (data['rowIds'] as List<dynamic>? ?? const <dynamic>[])
      .whereType<String>()
      .toList(growable: false),
  columns: (data['columns'] as List<dynamic>? ?? const <dynamic>[])
      .whereType<String>()
      .toList(growable: false),
);
