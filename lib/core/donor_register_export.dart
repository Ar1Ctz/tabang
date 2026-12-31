/// Paper and spreadsheet outputs for the chapter donor register.
///
/// The register mirrors the column order of the Red Cross donor list
/// (A–M: date, donor, age, sex, donor number, blood type, component, site,
/// remarks, count, class, address, contact) while standardising dates,
/// adding a clear header row and using synthetic TABANG data only.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';
import 'pdf_export.dart';
import 'print_layout.dart';
import 'register_columns.dart';
export 'register_columns.dart';

final List<String> donationRegisterColumns = List.unmodifiable(
  RegisterColumn.values.map((column) => column.label),
);

/// Builds the timestamped output file name.
String registerExportFileName(RegisterExportFormat format, {DateTime? at}) {
  return tabangExportFileName(
    'donor-register',
    at ?? DateTime.now(),
    extension: format.extension,
  );
}

/// One row per visit; identity and donor-status columns use the linked account.
List<String> donationRegisterRow(
  DonationRegisterEntry entry, {
  List<RegisterColumn> columns = RegisterColumn.values,
}) => [for (final column in columns) column.text(entry)];

/// True when [a] and [b] list the same columns in the same order.
bool _sameColumns(List<RegisterColumn> a, List<RegisterColumn> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _csvCell(String raw) {
  var value = raw
      .replaceAll('\r\n', ' ')
      .replaceAll('\n', ' ')
      .replaceAll('\r', ' ');
  if (value.isNotEmpty) {
    final first = value[0];
    // A phone number such as +63 900 000 0000 is not a formula, so keep it
    // verbatim. Anything else led by =, +, - or @ gets the formula guard.
    final phoneLike = RegExp(r'^\+\d[\d\s()\-]*$').hasMatch(value);
    if (!phoneLike && '=+-@'.contains(first)) {
      // Keep spreadsheet apps from evaluating a free-text cell as a formula.
      value = "'$value";
    }
  }
  if (value.contains(',') || value.contains('"')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// RFC 4180-style CSV with CRLF rows, a header row and formula-injection
/// guards on free-text cells. [columns] limits the file to the columns the
/// table is showing; omitted means every register column.
String buildDonorRegisterCsv(
  List<DonationRegisterEntry> entries, {
  List<RegisterColumn>? columns,
}) {
  final cols = columns == null || columns.isEmpty
      ? RegisterColumn.values
      : columns;
  final buffer = StringBuffer()
    ..write(cols.map((c) => _csvCell(c.label)).join(','))
    ..write('\r\n');
  for (final entry in entries) {
    buffer
      ..write(donationRegisterRow(entry, columns: cols).map(_csvCell).join(','))
      ..write('\r\n');
  }
  return buffer.toString();
}

/// UTF-8 CSV bytes with a BOM so Excel recognises the encoding.
Uint8List buildDonorRegisterCsvBytes(
  List<DonationRegisterEntry> entries, {
  List<RegisterColumn>? columns,
}) => Uint8List.fromList(
  utf8.encode('\uFEFF${buildDonorRegisterCsv(entries, columns: columns)}'),
);

const _registerColumnWeights = <double>[
  0.95,
  2.0,
  0.45,
  0.42,
  1.5,
  0.72,
  1.0,
  2.0,
  0.7,
  0.8,
  1.25,
  1.8,
  1.35,
];

const _driveSiteColor = PdfColor.fromInt(0xff00b050);
const _walkInSiteColor = PdfColor.fromInt(0xff00b0f0);

String _printCell(RegisterColumn column, DonationRegisterEntry row) {
  final value = column.text(row).replaceAll(' — ', ' - ');
  return value.isEmpty ? '-' : value;
}

// Small tables instead of squeezing 29 columns onto one landscape sheet.
const _accountPrintSections = {
  'Current account details': [
    RegisterColumn.donorNumber,
    RegisterColumn.donorName,
    RegisterColumn.alias,
    RegisterColumn.role,
    RegisterColumn.status,
    RegisterColumn.email,
    RegisterColumn.registered,
  ],
  'Donor record': [
    RegisterColumn.donorNumber,
    RegisterColumn.birthDate,
    RegisterColumn.weight,
    RegisterColumn.donations,
    RegisterColumn.lastDonation,
    RegisterColumn.lastComponent,
    RegisterColumn.bloodCard,
    RegisterColumn.directory,
  ],
  'Screening and account notes': [
    RegisterColumn.donorNumber,
    RegisterColumn.donationTypes,
    RegisterColumn.eligibility,
    RegisterColumn.warnings,
    RegisterColumn.suspensionReason,
  ],
};

/// Paginated donor register (landscape by default). [paper] lets the print dialog pass its
/// own page format; [entries] should already be filtered to [scope].
/// [columns] prints only the columns the table is showing; omitted (or the
/// classic visit view) keeps the tuned A–M column widths.
Future<Uint8List> buildDonorRegisterPdfBytes(
  List<DonationRegisterEntry> entries, {
  PdfPageFormat? paper,
  String scope = 'All records',
  DateTime? generatedAt,
  List<RegisterColumn>? columns,
}) async {
  final generated = generatedAt ?? DateTime.now();
  final format = (paper ?? PrintPaper.a4.format(true)).applyMargin(
    left: 20,
    top: 20,
    right: 20,
    bottom: 24,
  );
  final tableColumns = columns == null || columns.isEmpty
      ? RegisterView.visits.columns
      : columns;
  const crimson = PdfColor.fromInt(0xffb3261e);
  // Split wide selections into readable column groups, using the same row
  // number across groups so repeated donations remain distinguishable.
  final capacity = (format.availableWidth / 55).floor().clamp(
    1,
    tableColumns.length,
  );
  final groupCount = (tableColumns.length / capacity).ceil();
  final perGroup = (tableColumns.length / groupCount).ceil();
  final groups = [
    for (int i = 0; i < tableColumns.length; i += perGroup)
      tableColumns.skip(i).take(perGroup).toList(),
  ];
  pw.Widget ledger(List<RegisterColumn> tableColumns) {
    final offset = groups.length > 1 ? 1 : 0;
    final size = (format.availableWidth / tableColumns.length / 8.5).clamp(
      7.1,
      10.0,
    );
    final classic = _sameColumns(tableColumns, RegisterView.visits.columns);
    final weights = classic
        ? _registerColumnWeights
        : [
            for (final c in tableColumns)
              (c == RegisterColumn.donorNumber || c == RegisterColumn.donorClass
                      ? 22
                      : c.excelWidth.clamp(8, 32)) /
                  12,
          ];
    final centered = {
      for (final (i, c) in tableColumns.indexed)
        if (const {
          RegisterColumn.date,
          RegisterColumn.age,
          RegisterColumn.sex,
          RegisterColumn.bloodType,
          RegisterColumn.component,
          RegisterColumn.count,
          RegisterColumn.donorClass,
        }.contains(c))
          i + offset: pw.Alignment.center,
    };
    final strong = {
      for (final (i, c) in tableColumns.indexed)
        if (c == RegisterColumn.count || c == RegisterColumn.donorClass)
          i + offset,
    };
    final siteIndex = tableColumns.contains(RegisterColumn.site)
        ? tableColumns.indexOf(RegisterColumn.site) + offset
        : -1;
    return pw.TableHelper.fromTextArray(
      headers: [if (offset == 1) '#', for (final c in tableColumns) c.label],
      data: [
        for (final (i, entry) in entries.indexed)
          [
            if (offset == 1) '${i + 1}',
            for (final c in tableColumns) _printCell(c, entry),
          ],
      ],
      headerCount: 1,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.4),
      ),
      headerDecoration: const pw.BoxDecoration(color: crimson),
      headerStyle: pw.TextStyle(
        color: PdfColors.white,
        fontSize: size,
        fontWeight: pw.FontWeight.bold,
      ),
      headerAlignment: pw.Alignment.centerLeft,
      headerPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 5),
      oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
      cellStyle: pw.TextStyle(fontSize: size, color: PdfColors.grey900),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
      cellAlignments: centered,
      textStyleBuilder: (column, cell, rowNum) {
        if (strong.contains(column)) {
          return pw.TextStyle(
            fontSize: size,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.grey900,
          );
        }
        return null;
      },
      cellDecoration: (column, cell, rowNum) {
        if (column != siteIndex) return const pw.BoxDecoration();
        final index = rowNum - 1;
        if (index < 0 || index >= entries.length) {
          return const pw.BoxDecoration();
        }
        return pw.BoxDecoration(
          color: entries[index].siteKind == DonationSiteKind.drive
              ? _driveSiteColor
              : _walkInSiteColor,
        );
      },
      columnWidths: {
        if (offset == 1) 0: const pw.FixedColumnWidth(28),
        for (var i = 0; i < weights.length; i++)
          i + offset: pw.FlexColumnWidth(weights[i]),
      },
    );
  }

  final donorCount = entries.map((entry) => entry.donorId).toSet().length;
  // Print the ledger at its original readable width; account details repeat
  // once per included donor in the appendix, linked by the same Donor No.
  final accounts = {for (final e in entries) e.donorId: e}.values.toList();
  final document = pw.Document(
    title: 'TABANG Donor Register',
    author: 'TABANG',
    subject: 'Donor register export - simulated data',
  );

  document.addPage(
    pw.MultiPage(
      theme: await loadTabangPdfTheme(),
      pageFormat: format,
      maxPages: 200,
      header: (context) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              'TABANG    /    DIGOS CITY',
              style: const pw.TextStyle(
                color: crimson,
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              'Donor register',
              style: const pw.TextStyle(
                fontSize: 22,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 3),
            pw.Text(
              'Scope: $scope    |    ${entries.length} ${entries.length == 1 ? 'row' : 'rows'}    |    '
              '$donorCount ${donorCount == 1 ? 'donor' : 'donors'}    |    Generated '
              '${formatRegisterDate(generated)} ${generated.hour.toString().padLeft(2, '0')}:${generated.minute.toString().padLeft(2, '0')}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
            ),
          ],
        ),
      ),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Flexible(
            child: pw.Text(
              'Simulated research data - staff use only. Green = drive, blue = chapter walk-in.',
              style: const pw.TextStyle(
                fontSize: 7.5,
                color: PdfColors.grey700,
              ),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
          ),
        ],
      ),
      build: (context) => [
        if (entries.isEmpty)
          pw.Text('No donations match this scope.')
        else
          for (var i = 0; i < groups.length; i++) ...[
            if (groups.length > 1) ...[
              pw.NewPage(freeSpace: 92),
              pw.Header(
                level: 1,
                text: 'Donations · ${i + 1} of ${groups.length}',
              ),
            ],
            ledger(groups[i]),
          ],
        if (accounts.isNotEmpty) ...[
          for (final section in _accountPrintSections.entries) ...[
            pw.NewPage(freeSpace: 108),
            pw.Header(level: 1, text: section.key),
            pw.TableHelper.fromTextArray(
              headers: [for (final c in section.value) c.label],
              data: [
                for (final donor in accounts)
                  [for (final c in section.value) _printCell(c, donor)],
              ],
              headerDecoration: const pw.BoxDecoration(color: crimson),
              headerStyle: const pw.TextStyle(
                color: PdfColors.white,
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
              ),
              cellStyle: const pw.TextStyle(fontSize: 9),
              cellAlignment: pw.Alignment.centerLeft,
              headerAlignment: pw.Alignment.centerLeft,
              columnWidths: {
                for (final (i, c) in section.value.indexed)
                  i: pw.FlexColumnWidth(c.excelWidth),
              },
            ),
          ],
        ],
      ],
    ),
  );
  return document.save();
}

// ------------------------------------------------------------------- XLSX

String _xmlEscape(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final valid =
        rune == 0x9 ||
        rune == 0xA ||
        rune == 0xD ||
        (rune >= 0x20 && rune <= 0xD7FF) ||
        (rune >= 0xE000 && rune <= 0xFFFD) ||
        (rune >= 0x10000 && rune <= 0x10FFFF);
    final safe = valid ? String.fromCharCode(rune) : ' ';
    switch (safe) {
      case '&':
        buffer.write('&amp;');
      case '<':
        buffer.write('&lt;');
      case '>':
        buffer.write('&gt;');
      case '"':
        buffer.write('&quot;');
      case "'":
        buffer.write('&apos;');
      default:
        buffer.write(safe);
    }
  }
  return buffer.toString();
}

String _columnName(int index) {
  var value = index + 1;
  final letters = StringBuffer();
  while (value > 0) {
    final remainder = (value - 1) % 26;
    letters.write(String.fromCharCode(65 + remainder));
    value = (value - 1) ~/ 26;
  }
  return letters.toString().split('').reversed.join();
}

int _excelDateSerial(DateTime date) => DateTime.utc(
  date.year,
  date.month,
  date.day,
).difference(DateTime.utc(1899, 12, 30)).inDays;

String _xlsxInline(String ref, int style, String value) =>
    '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">'
    '${_xmlEscape(value)}</t></is></c>';

String _xlsxNumber(String ref, int style, num value) =>
    '<c r="$ref" s="$style"><v>$value</v></c>';

String _xlsxSheet(
  List<DonationRegisterEntry> entries,
  List<RegisterColumn> columns,
) {
  final rows = StringBuffer();
  // Header row, row 1.
  rows.write('<row r="1">');
  for (var col = 0; col < columns.length; col++) {
    rows.write(_xlsxInline('${_columnName(col)}1', 1, columns[col].label));
  }
  rows.write('</row>');

  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final row = i + 2;
    rows.write('<row r="$row">');
    for (var col = 0; col < columns.length; col++) {
      final column = columns[col];
      final value = column.value(entry);
      if (value == null) continue;
      final cell = '${_columnName(col)}$row';
      if (value is DateTime) {
        rows.write(_xlsxNumber(cell, 3, _excelDateSerial(value)));
      } else if (value is num) {
        rows.write(_xlsxNumber(cell, 4, value));
      } else {
        final style = switch (column) {
          RegisterColumn.site =>
            entry.siteKind == DonationSiteKind.drive ? 5 : 6,
          RegisterColumn.sex ||
          RegisterColumn.bloodType ||
          RegisterColumn.component ||
          RegisterColumn.remarks ||
          RegisterColumn.count ||
          RegisterColumn.donorClass => 4,
          _ => 2,
        };
        rows.write(_xlsxInline(cell, style, value.toString()));
      }
    }
    rows.write('</row>');
  }

  final range = 'A1:${_columnName(columns.length - 1)}${entries.length + 1}';
  final cols = StringBuffer();
  for (var i = 0; i < columns.length; i++) {
    cols.write(
      '<col min="${i + 1}" max="${i + 1}" width="${columns[i].excelWidth}" '
      'customWidth="1"/>',
    );
  }
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>'
      '<dimension ref="$range"/>'
      '<sheetViews><sheetView workbookViewId="0">'
      '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/>'
      '</sheetView></sheetViews>'
      '<sheetFormatPr defaultRowHeight="15"/>'
      '<cols>$cols</cols>'
      '<sheetData>$rows</sheetData>'
      '<autoFilter ref="$range"/>'
      '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
      '<pageSetup orientation="landscape" paperSize="9" fitToWidth="1" fitToHeight="0"/>'
      '</worksheet>';
}

const _xlsxStyles = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="1"><numFmt numFmtId="164" formatCode="mm/dd/yyyy"/></numFmts>
<fonts count="2">
<font><sz val="11"/><color theme="1"/><name val="Calibri"/><family val="2"/></font>
<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/><family val="2"/></font>
</fonts>
<fills count="5">
<fill><patternFill patternType="none"/></fill>
<fill><patternFill patternType="gray125"/></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FFB3261E"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF00B050"/><bgColor indexed="64"/></patternFill></fill>
<fill><patternFill patternType="solid"><fgColor rgb="FF00B0F0"/><bgColor indexed="64"/></patternFill></fill>
</fills>
<borders count="2">
<border><left/><right/><top/><bottom/><diagonal/></border>
<border><left style="thin"><color rgb="FFD0D0D0"/></left><right style="thin"><color rgb="FFD0D0D0"/></right><top style="thin"><color rgb="FFD0D0D0"/></top><bottom style="thin"><color rgb="FFD0D0D0"/></bottom><diagonal/></border>
</borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="7">
<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center" wrapText="1"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="164" fontId="0" fillId="0" borderId="1" xfId="0" applyNumberFormat="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
<xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>
<xf numFmtId="0" fontId="0" fillId="3" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
<xf numFmtId="0" fontId="0" fillId="4" borderId="1" xfId="0" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center"/></xf>
</cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
<dxfs count="0"/>
<tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>
</styleSheet>''';

const _xlsxContentTypes =
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>''';

const _xlsxRootRels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''';

const _xlsxWorkbook = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<bookViews><workbookView/></bookViews>
<sheets><sheet name="Donors" sheetId="1" r:id="rId1"/></sheets>
</workbook>''';

const _xlsxWorkbookRels =
    '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';

final List<int> _crcTable = List<int>.generate(256, (value) {
  var c = value;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc = _crcTable[(crc ^ byte) & 0xFF] ^ (crc >> 8);
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

class _StoredEntry {
  const _StoredEntry(this.name, this.bytes);
  final String name;
  final List<int> bytes;
}

void _writeU16(BytesBuilder out, int value) {
  final data = ByteData(2)..setUint16(0, value & 0xFFFF, Endian.little);
  out.add(data.buffer.asUint8List());
}

void _writeU32(BytesBuilder out, int value) {
  final data = ByteData(4)..setUint32(0, value & 0xFFFFFFFF, Endian.little);
  out.add(data.buffer.asUint8List());
}

/// Minimal stored (uncompressed) ZIP container. OOXML files are a ZIP of XML
/// parts; writing stored entries in pure Dart avoids extra dependencies and
/// works the same on web, desktop and in tests.
Uint8List _buildStoredZip(List<_StoredEntry> entries, DateTime stamp) {
  final local = stamp.toLocal();
  final year = local.year < 1980 ? 1980 : local.year;
  final dosTime =
      (local.hour << 11) | (local.minute << 5) | (local.second ~/ 2);
  final dosDate = ((year - 1980) << 9) | (local.month << 5) | local.day;
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  var offset = 0;
  const utf8Flag = 0x0800;

  for (final entry in entries) {
    final nameBytes = utf8.encode(entry.name);
    final crc = _crc32(entry.bytes);
    final size = entry.bytes.length;

    _writeU32(out, 0x04034b50);
    _writeU16(out, 20);
    _writeU16(out, utf8Flag);
    _writeU16(out, 0);
    _writeU16(out, dosTime);
    _writeU16(out, dosDate);
    _writeU32(out, crc);
    _writeU32(out, size);
    _writeU32(out, size);
    _writeU16(out, nameBytes.length);
    _writeU16(out, 0);
    out.add(nameBytes);
    out.add(entry.bytes);

    _writeU32(central, 0x02014b50);
    _writeU16(central, 20);
    _writeU16(central, 20);
    _writeU16(central, utf8Flag);
    _writeU16(central, 0);
    _writeU16(central, dosTime);
    _writeU16(central, dosDate);
    _writeU32(central, crc);
    _writeU32(central, size);
    _writeU32(central, size);
    _writeU16(central, nameBytes.length);
    _writeU16(central, 0);
    _writeU16(central, 0);
    _writeU16(central, 0);
    _writeU16(central, 0);
    _writeU32(central, 0);
    _writeU32(central, offset);
    central.add(nameBytes);

    offset += 30 + nameBytes.length + size;
  }

  final centralBytes = central.toBytes();
  // ZIP order is local entries, then the central directory, then the
  // end-of-central-directory record.
  out.add(centralBytes);
  _writeU32(out, 0x06054b50);
  _writeU16(out, 0);
  _writeU16(out, 0);
  _writeU16(out, entries.length);
  _writeU16(out, entries.length);
  _writeU32(out, centralBytes.length);
  _writeU32(out, offset);
  _writeU16(out, 0);
  return out.toBytes();
}

/// Excel workbook (`.xlsx`) with the `Donors` sheet, frozen header row,
/// auto-filter, real date cells, column widths modelled on the chapter list
/// and green/blue site fills.
Uint8List buildDonorRegisterXlsxBytes(
  List<DonationRegisterEntry> entries, {
  DateTime? generatedAt,
  List<RegisterColumn>? columns,
}) {
  final xml = utf8.encode(
    _xlsxSheet(
      entries,
      columns == null || columns.isEmpty ? RegisterColumn.values : columns,
    ),
  );
  return _buildStoredZip([
    _StoredEntry('[Content_Types].xml', utf8.encode(_xlsxContentTypes)),
    _StoredEntry('_rels/.rels', utf8.encode(_xlsxRootRels)),
    _StoredEntry('xl/workbook.xml', utf8.encode(_xlsxWorkbook)),
    _StoredEntry('xl/_rels/workbook.xml.rels', utf8.encode(_xlsxWorkbookRels)),
    _StoredEntry('xl/styles.xml', utf8.encode(_xlsxStyles)),
    _StoredEntry('xl/worksheets/sheet1.xml', xml),
  ], generatedAt ?? DateTime.now());
}
