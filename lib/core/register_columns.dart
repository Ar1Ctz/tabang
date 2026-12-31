import 'eligibility.dart';
import 'models.dart';

/// Column contract for the staff table and its paper/spreadsheet outputs.
/// A–M retain the chapter's visit format. The following fields are current
/// account facts, joined by donorId, not facts recorded at the time of a visit.
enum RegisterFilter { text, choice, dateParts, barangay }

enum RegisterOrder {
  none('', ''),
  alphabetical('A → Z', 'Z → A'),
  numeric('Low → High', 'High → Low'),
  date('Oldest first', 'Newest first'),
  bloodType('O- → AB+', 'AB+ → O-');

  const RegisterOrder(this.asc, this.desc);
  final String asc;
  final String desc;
}

enum RegisterColumn {
  date('Date', RegisterFilter.dateParts, RegisterOrder.date, 122, 13),
  donorName(
    'Donor name',
    RegisterFilter.text,
    RegisterOrder.alphabetical,
    210,
    29,
  ),
  age('Age', RegisterFilter.text, RegisterOrder.numeric, 76, 6),
  sex('Sex', RegisterFilter.choice, RegisterOrder.none, 72, 5),
  donorNumber('Donor No.', RegisterFilter.text, RegisterOrder.numeric, 166, 19),
  bloodType(
    'Blood type',
    RegisterFilter.choice,
    RegisterOrder.bloodType,
    112,
    11,
  ),
  component(
    'Component',
    RegisterFilter.choice,
    RegisterOrder.alphabetical,
    120,
    12,
  ),
  site(
    'Drive / Site',
    RegisterFilter.choice,
    RegisterOrder.alphabetical,
    210,
    25,
  ),
  remarks('Remarks', RegisterFilter.choice, RegisterOrder.none, 110, 12),
  count('Count', RegisterFilter.choice, RegisterOrder.numeric, 118, 10),
  donorClass('Class', RegisterFilter.choice, RegisterOrder.none, 160, 14),
  address(
    'Barangay / Address',
    RegisterFilter.barangay,
    RegisterOrder.none,
    248,
    48,
  ),
  contact('Contact', RegisterFilter.text, RegisterOrder.none, 166, 20),
  alias('Alias', RegisterFilter.text, RegisterOrder.alphabetical, 176, 24),
  role('Role', RegisterFilter.choice, RegisterOrder.none, 178, 23),
  status('Account status', RegisterFilter.choice, RegisterOrder.none, 152, 19),
  email('Email', RegisterFilter.text, RegisterOrder.none, 250, 35),
  registered(
    'Registered',
    RegisterFilter.dateParts,
    RegisterOrder.date,
    136,
    14,
  ),
  birthDate(
    'Birth date',
    RegisterFilter.dateParts,
    RegisterOrder.date,
    136,
    14,
  ),
  weight('Weight (kg)', RegisterFilter.text, RegisterOrder.numeric, 128, 14),
  donations(
    'Total donations',
    RegisterFilter.text,
    RegisterOrder.numeric,
    146,
    17,
  ),
  lastDonation(
    'Last donation',
    RegisterFilter.dateParts,
    RegisterOrder.date,
    148,
    16,
  ),
  lastComponent(
    'Last component',
    RegisterFilter.choice,
    RegisterOrder.none,
    196,
    24,
  ),
  bloodCard('Blood card', RegisterFilter.choice, RegisterOrder.none, 146, 16),
  directory('Directory', RegisterFilter.choice, RegisterOrder.none, 158, 18),
  donationTypes(
    'Donation types',
    RegisterFilter.text,
    RegisterOrder.none,
    212,
    36,
  ),
  eligibility(
    'Eligibility',
    RegisterFilter.choice,
    RegisterOrder.none,
    230,
    37,
  ),
  warnings(
    'Active warnings',
    RegisterFilter.choice,
    RegisterOrder.numeric,
    148,
    16,
  ),
  suspensionReason(
    'Suspension reason',
    RegisterFilter.text,
    RegisterOrder.none,
    240,
    34,
  );

  const RegisterColumn(
    this.label,
    this.kind,
    this.order,
    this.width,
    this.excelWidth,
  );
  final String label;
  final RegisterFilter kind;
  final RegisterOrder order;
  final double width;
  final double excelWidth;
  String get ascLabel => order.asc;
  String get descLabel => order.desc;

  Object? value(DonationRegisterEntry e) {
    final u = e.account;
    return switch (this) {
      date => e.donatedAt,
      donorName => e.donorName,
      age => e.age,
      sex => e.sex,
      donorNumber => e.donorNumber,
      bloodType => e.bloodType.label,
      component => e.component.code,
      site => e.site,
      remarks => e.remarks,
      count => e.statusCode,
      donorClass => e.donorClass,
      address => e.address,
      contact => e.contact,
      alias => u?.alias,
      role => u?.role.label,
      status => u?.status.label,
      email => u?.email,
      registered => u?.registeredOn,
      birthDate => u?.birthDate,
      weight => u?.weightKg,
      donations => u?.totalDonations,
      lastDonation => u?.lastDonationDate,
      lastComponent => u?.lastDonationComponent?.label,
      bloodCard =>
        u == null
            ? null
            : u.bloodCardVerified
            ? 'Verified'
            : 'Not verified',
      directory =>
        u == null
            ? null
            : u.isAvailable
            ? 'Visible'
            : 'Hidden by donor',
      donationTypes =>
        u == null
            ? null
            : u.allowedComponents?.map((c) => c.label).join(', ') ??
                  'All types allowed',
      eligibility => u == null ? null : EligibilityEngine.evaluate(u).summary,
      warnings => u?.warningCount,
      suspensionReason => u?.suspensionReason,
    };
  }

  String text(DonationRegisterEntry e) => switch (value(e)) {
    null => '',
    DateTime d => formatRegisterDate(d),
    double n when n == n.truncateToDouble() => n.toStringAsFixed(0),
    final v => v.toString(),
  };
}

/// Resolves stored column names back to columns in the canonical order.
///
/// Unknown names are dropped so an older or hand-edited snapshot can never
/// break the table; an empty result means "nothing stored".
List<RegisterColumn>? readRegisterColumns(Object? raw) {
  if (raw is! List) return null;
  final names = raw.whereType<String>().toSet();
  final picked = [
    for (final column in RegisterColumn.values)
      if (names.contains(column.name)) column,
  ];
  return picked.isEmpty ? null : List.unmodifiable(picked);
}

/// The column names as stored in the snapshot and sent to the server.
List<String> registerColumnNames(Iterable<RegisterColumn> columns) => [
  for (final column in RegisterColumn.values)
    if (columns.contains(column)) column.name,
];

String formatRegisterDate(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$month/$day/${date.year.toString().padLeft(4, '0')}';
}

/// The groups are views of the same donations, not additional rows. Date, name and
/// donor number repeat as anchors so moving between groups preserves context.
enum RegisterView {
  visits('Donations', [
    RegisterColumn.date,
    RegisterColumn.donorName,
    RegisterColumn.age,
    RegisterColumn.sex,
    RegisterColumn.donorNumber,
    RegisterColumn.bloodType,
    RegisterColumn.component,
    RegisterColumn.site,
    RegisterColumn.remarks,
    RegisterColumn.count,
    RegisterColumn.donorClass,
    RegisterColumn.address,
    RegisterColumn.contact,
  ]),
  account('Donor account', [
    RegisterColumn.date,
    RegisterColumn.donorName,
    RegisterColumn.donorNumber,
    RegisterColumn.alias,
    RegisterColumn.role,
    RegisterColumn.status,
    RegisterColumn.email,
    RegisterColumn.contact,
    RegisterColumn.address,
    RegisterColumn.registered,
    RegisterColumn.birthDate,
    RegisterColumn.weight,
    RegisterColumn.warnings,
    RegisterColumn.suspensionReason,
  ]),
  eligibility('Donation status', [
    RegisterColumn.date,
    RegisterColumn.donorName,
    RegisterColumn.donorNumber,
    RegisterColumn.bloodType,
    RegisterColumn.donations,
    RegisterColumn.lastDonation,
    RegisterColumn.lastComponent,
    RegisterColumn.bloodCard,
    RegisterColumn.directory,
    RegisterColumn.donationTypes,
    RegisterColumn.eligibility,
  ]);

  const RegisterView(this.label, this.columns);
  final String label;
  final List<RegisterColumn> columns;
}
