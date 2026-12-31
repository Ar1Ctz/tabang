import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/donor_register_export.dart';
import '../../core/file_download.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/layout.dart';
import '../../widgets/export_history_tile.dart';
import '../../widgets/print_report.dart';
import '../../widgets/tabang_pdf_preview_page.dart';
import '../../widgets/tabang_dropdown.dart';
import '../../widgets/user_record_dialog.dart';

/// One selectable value in a column's checklist, with how many rows it would
/// leave under the other active filters.
class _ColumnOption {
  const _ColumnOption(this.value, this.count);

  final String value;
  final int count;
}

/// One applied search or column filter: the label on its chip and the action
/// that removes just that filter.
class _ActiveRegisterFilter {
  const _ActiveRegisterFilter(this.id, this.label, this.remove);

  /// Stable key suffix: `search` or `column-<name>`.
  final String id;
  final String label;
  final VoidCallback remove;
}

/// The three parts of the date column filter: MM, DD and YYYY. Any part may
/// be left empty; a part that is filled must match that piece of the date.
typedef _DateFilterParts = ({String month, String day, String year});

/// Staff donor register: the chapter's paper-ready donation ledger.
///
/// The register mirrors the Red Cross donor list columns (A–M) followed by the
/// current donor-account fields (through column AC) using synthetic data only.
/// The Donation log has one preview entry for print and downloads. Staff
/// can search by donor name, donor number, barangay or contact, tap a marked
/// column heading to sort it or filter its values (including MM / DD / YYYY
/// date parts), switch between the Donations, Donor account and Donation
/// status views of the same rows, tick specific rows to export only those, and
/// every output is logged through the back-end with the captured row ids so
/// Export history — at the bottom of the page — can preview exactly what was
/// produced.
class DonorRegisterPage extends StatefulWidget {
  const DonorRegisterPage({super.key, required this.user});

  final AppUser user;

  @override
  State<DonorRegisterPage> createState() => _DonorRegisterPageState();
}

class _DonorRegisterPageState extends State<DonorRegisterPage> {
  static const int _pageSize = 25;
  static const int _maxScopeLength = 120;

  final TabangRepository _repo = TabangRepository.instance;
  final TextEditingController _searchController = TextEditingController();
  String _search = '';
  final Map<RegisterColumn, String> _textFilters = {};
  final Map<RegisterColumn, Set<String>> _choiceFilters = {};
  final Map<RegisterColumn, _DateFilterParts> _dates = {};

  /// Built-in view on screen; null while the staff member's own column set
  /// (the "Custom columns" chip) is shown.
  RegisterView? _view = RegisterView.visits;

  /// This staff member's own column choice for the table, loaded from the
  /// snapshot. Null means they follow the chapter default or built-in views.
  List<RegisterColumn>? _customColumns;
  RegisterColumn? _sortColumn;
  bool _sortAscending = true;
  int _page = 0;
  final Set<String> _selectedIds = <String>{};
  RegisterExportFormat? _busy;

  bool _myExports = false;
  RegisterExportFormat? _historyFormat;
  bool _showAllHistory = false;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
    _customColumns = _repo.registerColumnsFor(widget.user.id);
    // An admin-set default (or the member's own earlier choice) opens as the
    // custom table; the built-in views stay one chip away.
    if ((_customColumns ?? _repo.registerDefaultColumns) != null) {
      _view = null;
    }
  }

  /// Columns the table is showing right now: the chosen built-in view, else
  /// the member's own pick, else the chapter default, else Donations.
  List<RegisterColumn> get _activeColumns =>
      _view?.columns ??
      _customColumns ??
      _repo.registerDefaultColumns ??
      RegisterView.visits.columns;

  /// The custom column set available to this member, if any.
  List<RegisterColumn>? get _customOrDefault =>
      _customColumns ?? _repo.registerDefaultColumns;

  /// Lets any chapter staff member tick the columns of their own table, and
  /// lets an admin also save that choice as the chapter default for everyone
  /// else who has not picked their own.
  Future<void> _openColumnsDialog() async {
    final isAdmin = widget.user.role.canManageStaff;
    final choice = await showDialog<_ColumnChoice>(
      context: context,
      builder: (_) => _RegisterColumnsDialog(
        initial: _activeColumns.toSet(),
        isAdmin: isAdmin,
        personalised: _customColumns != null,
        hasDefault: _repo.registerDefaultColumns != null,
      ),
    );
    if (choice == null || !mounted) return;
    if (choice.reset) {
      _repo.setRegisterColumns(widget.user.id, null);
      if (isAdmin) _repo.setRegisterDefaultColumns(const []);
      if (!mounted) return;
      setState(() {
        _customColumns = null;
        _view = _repo.registerDefaultColumns == null
            ? RegisterView.visits
            : null;
      });
      return;
    }
    final columns = choice.columns!;
    _repo.setRegisterColumns(widget.user.id, columns);
    if (isAdmin && choice.asDefault) {
      _repo.setRegisterDefaultColumns(columns);
    }
    if (!mounted) return;
    setState(() {
      _customColumns = columns;
      _view = null;
    });
  }

  @override
  void didUpdateWidget(covariant DonorRegisterPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different staff member signed in under the same page: reload their
    // own column choice instead of showing the previous member's table.
    if (oldWidget.user.id != widget.user.id) {
      _customColumns = _repo.registerColumnsFor(widget.user.id);
      _view = (_customColumns ?? _repo.registerDefaultColumns) != null
          ? null
          : RegisterView.visits;
    }
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static DateTime _day(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  bool _inMonth(DateTime date, DateTime now) =>
      date.year == now.year && date.month == now.month;

  // ---------------------------------------------------------------------------
  // Search, column filters and sorting.
  // ---------------------------------------------------------------------------

  /// True when every whitespace-separated token of [query] appears in
  /// [haystack], ignoring case — "ramos angelica" finds "RAMOS, ANGELICA".
  static bool _matchesTokens(String haystack, String query) {
    final lower = haystack.toLowerCase();
    for (final token in query.trim().toLowerCase().split(RegExp(r'\s+'))) {
      if (token.isNotEmpty && !lower.contains(token)) return false;
    }
    return true;
  }

  static String _phoneDigits(String value) =>
      value.replaceAll(RegExp(r'\D'), '');

  static String _searchHaystack(DonationRegisterEntry e) =>
      '${e.donorName} ${e.donorNumber} ${e.address} ${e.contact} '
      '${_phoneDigits(e.contact)} ${e.account?.alias ?? ''} ${e.account?.email ?? ''}';

  static bool _matchesText(
    RegisterColumn col,
    DonationRegisterEntry row,
    String query,
  ) {
    if (col == RegisterColumn.contact &&
        RegExp(r'^[\d\s()+.-]+$').hasMatch(query)) {
      final digits = _phoneDigits(query);
      return digits.isNotEmpty && _phoneDigits(row.contact).contains(digits);
    }
    return _matchesTokens(col.text(row), query);
  }

  /// Keeps only digits, capped at [maxLength] — used by the MM, DD and YYYY
  /// boxes of the date column filter.
  static String _digitsOnly(String value, int maxLength) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length > maxLength ? digits.substring(0, maxLength) : digits;
  }

  /// True when the donation date matches every filled date part: MM and DD
  /// compare the month and day numbers, YYYY matches the start of the year
  /// (so "2026" is exact and "20" covers the 2000s).
  static bool _matchesDateParts(DateTime? date, _DateFilterParts p) {
    if (date == null) return false;
    if (p.month.isNotEmpty && date.month != int.tryParse(p.month)) {
      return false;
    }
    if (p.day.isNotEmpty && date.day != int.tryParse(p.day)) return false;
    if (p.year.isNotEmpty && !date.year.toString().startsWith(p.year)) {
      return false;
    }
    return true;
  }

  /// Label for the active date parts, e.g. "Date: MM 12 · YYYY 2026".
  static String _dateFilterLabel(RegisterColumn col, _DateFilterParts p) {
    final parts = <String>[
      if (p.month.isNotEmpty) 'MM ${p.month}',
      if (p.day.isNotEmpty) 'DD ${p.day}',
      if (p.year.isNotEmpty) 'YYYY ${p.year}',
    ];
    return '${col.label}: ${parts.join(' · ')}';
  }

  static String _choiceValue(RegisterColumn col, DonationRegisterEntry e) {
    if (col == RegisterColumn.address) {
      // Do not match address substrings: dates, contact and display address
      // remain visit fields, but a barangay selection means one locality.
      final raw = (e.account?.barangay ?? e.address.split(',').first).trim();
      return DigosBarangays.canonical(raw) ??
          DigosBarangays.canonical(
            raw.replaceFirst(RegExp(r'^barangay\s+', caseSensitive: false), ''),
          ) ??
          raw;
    }
    final value = col.text(e);
    return value.isEmpty ? 'Not recorded' : value;
  }

  /// Donation count codes in donation order: 1ST, 1X … 12X, MULTIPLE.
  static int _countRank(String code) {
    if (code == '1ST') return 1;
    if (code == 'MULTIPLE') return 1000;
    final match = RegExp(r'^(\d+)X$').firstMatch(code);
    return match == null ? 500 : int.parse(match.group(1)!) + 1;
  }

  /// Checklist order for a choice column: clinical order for blood type,
  /// component, count and class; alphabetical for the rest.
  static List<String> _choiceOrder(
    RegisterColumn col,
    Iterable<String> values,
  ) {
    final present = values.toSet();
    final List<String> ordered;
    switch (col) {
      case RegisterColumn.bloodType:
        ordered = [for (final type in BloodType.values) type.label];
      case RegisterColumn.component:
        ordered = [for (final item in BloodComponent.values) item.code];
      case RegisterColumn.count:
        ordered = present.toList()
          ..sort((a, b) => _countRank(a).compareTo(_countRank(b)));
      case RegisterColumn.donorClass:
        ordered = const ['NEW', 'REGULAR', 'NON-REGULAR'];
      default:
        ordered = present.toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    final known = ordered.where(present.contains).toList();
    // Anything outside the canonical list still shows, after the known ones.
    final extra = present.where((value) => !ordered.contains(value)).toList()
      ..sort();
    return [...known, ...extra];
  }

  /// Rows that pass the search box and every column filter except [except]
  /// (used for checklist counts, which ignore the column's own choice).
  List<DonationRegisterEntry> _filteredRows(
    List<DonationRegisterEntry> all, {
    RegisterColumn? except,
  }) {
    final query = _search.trim();
    final textQueries = <RegisterColumn, String>{};
    for (final entry in _textFilters.entries) {
      final value = entry.value.trim();
      if (value.isNotEmpty && entry.key != except) {
        textQueries[entry.key] = value;
      }
    }
    final activeChoices = <RegisterColumn, Set<String>>{};
    for (final entry in _choiceFilters.entries) {
      if (entry.value.isNotEmpty && entry.key != except) {
        activeChoices[entry.key] = entry.value;
      }
    }
    final dates = _dates.entries.where((f) => f.key != except);
    if (query.isEmpty &&
        textQueries.isEmpty &&
        activeChoices.isEmpty &&
        dates.isEmpty) {
      return all;
    }
    return all
        .where((entry) {
          if (query.isNotEmpty &&
              !_matchesTokens(_searchHaystack(entry), query)) {
            return false;
          }
          for (final f in dates) {
            if (!_matchesDateParts(f.key.value(entry) as DateTime?, f.value)) {
              return false;
            }
          }
          for (final filter in textQueries.entries) {
            if (!_matchesText(filter.key, entry, filter.value)) {
              return false;
            }
          }
          for (final filter in activeChoices.entries) {
            if (!filter.value.contains(_choiceValue(filter.key, entry))) {
              return false;
            }
          }
          return true;
        })
        .toList(growable: false);
  }

  static int _compareColumn(
    RegisterColumn col,
    DonationRegisterEntry a,
    DonationRegisterEntry b,
  ) {
    if (col == RegisterColumn.bloodType) {
      return a.bloodType.index.compareTo(b.bloodType.index);
    }
    if (col == RegisterColumn.component) {
      return a.component.label.compareTo(b.component.label);
    }
    if (col == RegisterColumn.count) {
      return _countRank(a.statusCode).compareTo(_countRank(b.statusCode));
    }
    final av = col.value(a);
    final bv = col.value(b);
    if (av == null) return bv == null ? 0 : -1;
    if (bv == null) return 1;
    if (av is DateTime && bv is DateTime) return av.compareTo(bv);
    if (av is num && bv is num) return av.compareTo(bv);
    return av.toString().toLowerCase().compareTo(bv.toString().toLowerCase());
  }

  /// Rows in the chosen sort order. Ties keep their register order so the
  /// sort is stable and only reverses when the direction flips.
  List<DonationRegisterEntry> _sorted(List<DonationRegisterEntry> rows) {
    final col = _sortColumn;
    if (col == null) return rows;
    final indexed = rows.indexed.toList();
    indexed.sort((a, b) {
      final order = _compareColumn(col, a.$2, b.$2);
      if (order != 0) return _sortAscending ? order : -order;
      return a.$1.compareTo(b.$1);
    });
    return [for (final item in indexed) item.$2];
  }

  bool get _hasActiveFilters {
    if (_search.trim().isNotEmpty) return true;
    if (_dates.isNotEmpty) return true;
    if (_textFilters.values.any((value) => value.trim().isNotEmpty)) {
      return true;
    }
    return _choiceFilters.values.any((values) => values.isNotEmpty);
  }

  Set<RegisterColumn> get _filteredColumns => {
    ..._dates.keys,
    for (final entry in _textFilters.entries)
      if (entry.value.trim().isNotEmpty) entry.key,
    for (final entry in _choiceFilters.entries)
      if (entry.value.isNotEmpty) entry.key,
  };

  /// Every active search / column filter with the action that removes it, in
  /// column order.
  List<_ActiveRegisterFilter> _activeFilters() {
    final filters = <_ActiveRegisterFilter>[];
    final query = _search.trim();
    if (query.isNotEmpty) {
      filters.add(
        _ActiveRegisterFilter('search', 'Search "$query"', () {
          _searchController.clear();
          _setSearch('');
        }),
      );
    }
    for (final col in RegisterColumn.values) {
      final id = 'column-${col.name}';
      switch (col.kind) {
        case RegisterFilter.dateParts:
          final dateParts = _dates[col];
          if (dateParts != null) {
            filters.add(
              _ActiveRegisterFilter(
                id,
                _dateFilterLabel(col, dateParts),
                () => _clearColumnFilter(col),
              ),
            );
          }
        case RegisterFilter.text:
          final value = _textFilters[col]?.trim() ?? '';
          if (value.isNotEmpty) {
            filters.add(
              _ActiveRegisterFilter(
                id,
                '${col.label}: $value',
                () => _clearColumnFilter(col),
              ),
            );
          }
        case RegisterFilter.barangay:
        case RegisterFilter.choice:
          final selected = _choiceFilters[col];
          if (selected != null && selected.isNotEmpty) {
            final ordered = _choiceOrder(col, selected);
            filters.add(
              _ActiveRegisterFilter(
                id,
                '${col == RegisterColumn.address ? 'Barangay' : col.label}: ${ordered.join(', ')}',
                () => _clearColumnFilter(col),
              ),
            );
          }
      }
    }
    return filters;
  }

  /// Short labels for every active search / column filter, in column order.
  List<String> _filterLabels() => [
    for (final filter in _activeFilters()) filter.label,
  ];

  /// Scope recorded on exports: the active search and column filters.
  String _filterScope() {
    final labels = _filterLabels();
    if (labels.isEmpty) return 'All records';
    return _clipScope(labels);
  }

  /// Joins scope parts without exceeding the back-end's 120-character limit.
  static String _clipScope(List<String> parts) {
    final joined = parts.join(' · ');
    if (joined.length <= _maxScopeLength) return joined;
    final buffer = StringBuffer();
    for (final part in parts) {
      final next = buffer.isEmpty ? part : '$buffer · $part';
      if (next.length > _maxScopeLength - 1) break;
      buffer.write(buffer.isEmpty ? part : ' · $part');
    }
    final clipped = buffer.isEmpty ? parts.first : buffer.toString();
    const room = _maxScopeLength - 1;
    final cut = clipped.length > room ? clipped.substring(0, room) : clipped;
    return '$cut…';
  }

  void _clearSelectionAndResetPage() {
    _selectedIds.clear();
    _page = 0;
  }

  void _clearFilters() {
    if (!_hasActiveFilters && _searchController.text.isEmpty) return;
    setState(() {
      _searchController.clear();
      _search = '';
      _dates.clear();
      _textFilters.clear();
      _choiceFilters.clear();
      _clearSelectionAndResetPage();
    });
  }

  void _setSearch(String value) {
    setState(() {
      _search = value;
      _clearSelectionAndResetPage();
    });
  }

  /// An applied filter shown as a pill with a close mark; tapping it removes
  /// just that search or column filter.
  Widget _removableFilterChip(
    BuildContext context,
    _ActiveRegisterFilter filter,
  ) {
    return Tooltip(
      message: 'Remove this filter',
      child: InkWell(
        key: ValueKey('registerRemoveFilter-${filter.id}'),
        borderRadius: BorderRadius.circular(TabangRadius.pill),
        onTap: filter.remove,
        child: StatusPill(
          filter.label,
          dense: true,
          tone: Tone.info,
          icon: Icons.filter_list_outlined,
          trailingIcon: Icons.close_rounded,
        ),
      ),
    );
  }

  /// Stores the MM, DD and YYYY boxes of the date filter. Each stays empty or
  /// holds digits only; an empty part does not narrow the rows.
  void _setDateFilter(RegisterColumn col, _DateFilterParts parts) {
    setState(() {
      final clean = (
        month: _digitsOnly(parts.month, 2),
        day: _digitsOnly(parts.day, 2),
        year: _digitsOnly(parts.year, 4),
      );
      if (clean.month.isEmpty && clean.day.isEmpty && clean.year.isEmpty) {
        _dates.remove(col);
      } else {
        _dates[col] = clean;
      }
      _clearSelectionAndResetPage();
    });
  }

  void _setTextFilter(RegisterColumn col, String value) {
    setState(() {
      if (value.trim().isEmpty) {
        _textFilters.remove(col);
      } else {
        _textFilters[col] = value;
      }
      _clearSelectionAndResetPage();
    });
  }

  void _setChoiceFilter(RegisterColumn col, Set<String> values) {
    setState(() {
      if (values.isEmpty) {
        _choiceFilters.remove(col);
      } else {
        _choiceFilters[col] = Set<String>.of(values);
      }
      _clearSelectionAndResetPage();
    });
  }

  void _clearColumnFilter(RegisterColumn col) {
    setState(() {
      _dates.remove(col);
      _textFilters.remove(col);
      _choiceFilters.remove(col);
      _clearSelectionAndResetPage();
    });
  }

  void _setSort(RegisterColumn col, bool? ascending) {
    setState(() {
      if (ascending == null) {
        _sortColumn = null;
        _sortAscending = true;
      } else {
        _sortColumn = col;
        _sortAscending = ascending;
      }
      _page = 0;
    });
  }

  /// Opens the sort/filter menu for [col]. Checklist counts are computed
  /// without this column's own filter so every option keeps showing how many
  /// rows it would leave under the other active filters.
  Future<void> _openColumnMenu(
    RegisterColumn col,
    List<DonationRegisterEntry> all,
  ) async {
    final others = _filteredRows(all, except: col);
    final counts = <String, int>{};
    for (final entry in others) {
      final value = _choiceValue(col, entry);
      counts[value] = (counts[value] ?? 0) + 1;
    }
    if (col.kind == RegisterFilter.barangay) {
      final selected = _choiceFilters[col]?.firstOrNull;
      final stored = all.map((e) => _choiceValue(col, e)).toSet();
      final legacy =
          stored
              .where((b) => b.isNotEmpty && !DigosBarangays.all.contains(b))
              .toList()
            ..sort();
      await showTabangPicker<String>(
        sheetKey: const ValueKey('registerBarangayPicker'),
        context: context,
        title: 'Barangay',
        selected: selected,
        items: [
          const DropdownMenuItem<String>(child: Text('All barangays')),
          for (final b in [...DigosBarangays.all, ...legacy])
            DropdownMenuItem(value: b, child: Text(b)),
        ],
        countFor: (b) => b == null ? others.length : counts[b] ?? 0,
        onSelected: (b) => _setChoiceFilter(col, b == null ? {} : {b}),
      );
      return;
    }
    final options = col.kind == RegisterFilter.choice
        ? [
            for (final value in _choiceOrder(col, {
              ...counts.keys,
              ...?_choiceFilters[col],
            }))
              _ColumnOption(value, counts[value] ?? 0),
          ]
        : const <_ColumnOption>[];
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.surface,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 592),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(TabangRadius.lg),
        ),
      ),
      builder: (_) => _ColumnMenuSheet(
        column: col,
        options: options,
        initialText: _textFilters[col] ?? '',
        initialDate: _dates[col] ?? (month: '', day: '', year: ''),
        initialSelected: Set<String>.of(
          _choiceFilters[col] ?? const <String>{},
        ),
        isSorted: _sortColumn == col,
        isAscending: _sortAscending,
        onTextChanged: (value) => _setTextFilter(col, value),
        onDateChanged: (parts) => _setDateFilter(col, parts),
        onSelectionChanged: (values) => _setChoiceFilter(col, values),
        onClearFilter: () => _clearColumnFilter(col),
        onSort: (ascending) => _setSort(col, ascending),
      ),
    );
  }

  /// Opens the rows in view as an in-app PDF preview. The preview offers Print
  /// and a menu for PDF, Excel and CSV downloads.
  Future<void> _printRegister(
    List<DonationRegisterEntry> rows,
    String scope,
  ) async {
    if (_busy != null || rows.isEmpty) return;
    final now = DateTime.now();
    final fileName = registerExportFileName(RegisterExportFormat.pdf, at: now);
    final rowIds = rows.map((entry) => entry.id).toList(growable: false);
    final columns = _activeColumns;
    void record(ExportAction action, PrintPaper paper, bool landscape) {
      if (!mounted) return;
      _recordExport(
        RegisterExportFormat.pdf,
        fileName,
        rows.length,
        scope,
        rowIds,
        registerColumnNames(columns),
        action: action,
        paper: paper,
        landscape: landscape,
      );
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TabangPdfPreviewPage(
          title: 'Donor register',
          fileName: fileName,
          initialLandscape: true,
          buildBytes: (paper) => buildDonorRegisterPdfBytes(
            rows,
            paper: paper,
            scope: scope,
            generatedAt: now,
            columns: columns,
          ),
          additionalDownloads: _spreadsheets(rows, scope, columns),
          onOutput: record,
        ),
      ),
    );
  }

  List<PreviewDownload> _spreadsheets(
    List<DonationRegisterEntry> rows,
    String scope,
    List<RegisterColumn> columns,
  ) => [
    for (final format in [RegisterExportFormat.excel, RegisterExportFormat.csv])
      (
        label: format.label,
        icon: format == RegisterExportFormat.excel
            ? Icons.table_chart_outlined
            : Icons.description_outlined,
        save: () => _downloadRegister(format, rows, scope, columns: columns),
      ),
  ];

  /// Only data formats bypass PDF rendering. Always use captured columns.
  Future<void> _downloadRegister(
    RegisterExportFormat format,
    List<DonationRegisterEntry> rows,
    String scope, {
    List<RegisterColumn>? columns,
  }) async {
    if (!mounted ||
        _busy != null ||
        rows.isEmpty ||
        format == RegisterExportFormat.pdf) {
      return;
    }
    final now = DateTime.now();
    final fileName = registerExportFileName(format, at: now);
    final rowIds = rows.map((entry) => entry.id).toList(growable: false);
    final exportColumns = columns ?? _activeColumns;
    setState(() => _busy = format);
    try {
      final bytes = format == RegisterExportFormat.excel
          ? buildDonorRegisterXlsxBytes(
              rows,
              generatedAt: now,
              columns: exportColumns,
            )
          : buildDonorRegisterCsvBytes(rows, columns: exportColumns);
      await saveBinaryFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: format.mimeType,
      );
      if (!mounted) return;
      _recordExport(
        format,
        fileName,
        rows.length,
        scope,
        rowIds,
        registerColumnNames(exportColumns),
      );
    } catch (_) {
      _showExportFailure(
        'Could not export the donor register. Please try again.',
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _showExportFailure(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(TabangSnackBar(content: Text(message)));
  }

  void _recordExport(
    RegisterExportFormat format,
    String fileName,
    int rowCount,
    String scope,
    List<String> rowIds,
    List<String> columns, {
    ExportAction action = ExportAction.download,
    PrintPaper? paper,
    bool? landscape,
  }) {
    final logged = _repo.logRegisterExport(
      action: action,
      paper: paper,
      landscape: landscape,
      format: format,
      fileName: fileName,
      rowCount: rowCount,
      scope: scope,
      rowIds: rowIds,
      columns: columns,
    );
    final label = switch (format) {
      RegisterExportFormat.pdf => 'PDF',
      RegisterExportFormat.excel => 'Excel',
      RegisterExportFormat.csv => 'CSV',
    };
    final rowWord = rowCount == 1 ? 'row' : 'rows';
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          logged
              ? 'Exported $rowCount $rowWord as $label · logged in export '
                    'history.'
              : 'Exported $rowCount $rowWord as $label.',
        ),
      ),
    );
  }

  /// Opens a history record: PDF outputs launch the PDF preview, Excel and
  /// CSV outputs open a dialog listing the rows the file captured.
  Future<void> _openExport(RegisterExportRecord record) async {
    final byId = <String, DonationRegisterEntry>{
      for (final entry in _repo.donationRegister) entry.id: entry,
    };
    final captured = <DonationRegisterEntry>[];
    var missing = 0;
    for (final id in record.rowIds) {
      final entry = byId[id];
      if (entry != null) {
        captured.add(entry);
      } else {
        missing++;
      }
    }
    final legacy = record.rowIds.isEmpty;
    // Older records saved no column list; they were always Donations.
    final recordedColumns =
        readRegisterColumns(record.columns) ?? RegisterView.visits.columns;
    if (record.format == RegisterExportFormat.pdf &&
        !legacy &&
        captured.isNotEmpty) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TabangPdfPreviewPage(
            title: 'Donor register',
            fileName: record.fileName,
            additionalDownloads: _spreadsheets(
              captured,
              record.scope,
              recordedColumns,
            ),
            initialPaper: record.paper ?? PrintPaper.a4,
            initialLandscape: record.landscape ?? true,
            onOutput: (action, paper, landscape) {
              if (!mounted) return;
              _recordExport(
                RegisterExportFormat.pdf,
                record.fileName,
                captured.length,
                record.scope,
                captured.map((row) => row.id).toList(),
                registerColumnNames(recordedColumns),
                action: action,
                paper: paper,
                landscape: landscape,
              );
            },
            buildBytes: (paper) => buildDonorRegisterPdfBytes(
              captured,
              paper: paper,
              scope: record.scope,
              generatedAt: record.exportedAt,
              columns: recordedColumns,
            ),
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    final again = await showDialog<bool>(
      context: context,
      builder: (_) => _ExportPreviewDialog(
        record: record,
        entries: captured,
        missing: missing,
      ),
    );
    if (again == true && mounted && captured.isNotEmpty) {
      await _downloadRegister(
        record.format,
        captured,
        record.scope,
        columns: recordedColumns,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final all = _repo.donationRegister;
    final rows = _sorted(_filteredRows(all));
    final selected = rows
        .where((entry) => _selectedIds.contains(entry.id))
        .toList(growable: false);
    final hasSelection = selected.isNotEmpty;
    final exportRows = hasSelection ? selected : rows;
    final scope = hasSelection
        ? 'Selected rows (${selected.length})'
        : _filterScope();
    final exports = _repo.staffExports;
    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(context),
          const SizedBox(height: TabangSpace.lg),
          _buildMetrics(context, all, exports, now),
          const SizedBox(height: TabangSpace.lg),
          _buildProgress(context, all, now),
          const SizedBox(height: TabangSpace.xl),
          _buildLedgerCard(context, all, rows, selected, exportRows, scope),
          const SizedBox(height: TabangSpace.lg),
          _buildHistoryCard(context, exports, now),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Flexible(child: PageHeader(title: 'Donor register')),
            SizedBox(width: TabangSpace.xs),
            HelpTip(
              key: ValueKey('donorRegisterHelp'),
              title: 'Donor register',
              message:
                  'Each row is one donation. A donor who donates twice appears twice.\n\n'
                  'Find — Search by name, donor number, alias, email, barangay or phone.\n\n'
                  'Columns — Donations shows what was recorded for each donation. Donor account and Donation status show current information. Tap a marked heading to filter.\n\n'
                  'Export — Select specific rows, or leave them unchecked to export all matching donations.',
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'View donations and export chapter records.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.45,
            color: context.textMuted,
          ),
        ),
      ],
    );
  }

  /// Opens individual column settings alongside the preset views.
  Widget _buildColumnsButton(BuildContext context) {
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    return Tooltip(
      message: 'Choose table columns',
      child: OutlinedButton.icon(
        key: const ValueKey('registerColumnsButton'),
        onPressed: _openColumnsDialog,
        icon: const Icon(Icons.view_column_outlined, size: 17),
        label: const Text('Columns'),
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          backgroundColor: accent.withValues(alpha: dark ? 0.16 : 0.07),
          side: BorderSide(color: accent.withValues(alpha: 0.45)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TabangRadius.sm),
          ),
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: TabangSpace.md),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
      ),
    );
  }

  /// A single entry point prevents a fixed-format PDF download bypassing preview.
  Widget _buildExportActions(List<DonationRegisterEntry> rows, String scope) {
    final canExport = rows.isNotEmpty && _busy == null;
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    // Matches the theme's onPrimary so the print glyph stays readable on the
    // pale crimson used in dark mode and on the full crimson in light mode.
    final accentFg = dark ? const Color(0xFF56100B) : Colors.white;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(TabangRadius.sm),
    );
    const size = Size(42, 42);
    final printButton = IconButton(
      key: const ValueKey('registerExportPrint'),
      tooltip: 'Print or download',
      onPressed: canExport ? () => _printRegister(rows, scope) : null,
      style: IconButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: accentFg,
        disabledBackgroundColor: dark
            ? TabangColors.darkBorder
            : TabangColors.lightBorder,
        disabledForegroundColor: context.textMuted,
        minimumSize: size,
        fixedSize: size,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: shape,
      ),
      icon: const Icon(Icons.print_outlined, size: 19),
    );
    return SizedBox(
      key: const ValueKey('registerExportActions'),
      child: printButton,
    );
  }

  Widget _buildMetrics(
    BuildContext context,
    List<DonationRegisterEntry> all,
    List<RegisterExportRecord> exports,
    DateTime now,
  ) {
    final donors = all.map((entry) => entry.donorId).toSet().length;
    final donorAccounts = _repo.donors.length;
    final thisMonth = all
        .where((entry) => _inMonth(entry.donatedAt, now))
        .length;
    final firstTime = all.where((entry) => entry.donorClass == 'NEW').length;
    final regular = all.where((entry) => entry.donorClass == 'REGULAR').length;
    final lastExport = exports.isEmpty ? null : exports.first;
    final tiles = [
      MetricTile(
        key: const ValueKey('registerMetricTotal'),
        label: 'Donations on register',
        value: all.length.toString(),
        icon: Icons.bloodtype_outlined,
        tone: Tone.brand,
        footnote: '$firstTime first-time · $regular regular',
      ),
      MetricTile(
        key: const ValueKey('registerMetricDonors'),
        label: 'Donors on register',
        value: donors.toString(),
        icon: Icons.people_outline,
        tone: Tone.info,
        footnote: '$donors of $donorAccounts donor accounts',
      ),
      MetricTile(
        key: const ValueKey('registerMetricMonth'),
        label: 'This month',
        value: thisMonth.toString(),
        icon: Icons.calendar_month_outlined,
        tone: Tone.success,
        footnote: '${_monthName(now.month)} ${now.year}',
      ),
      MetricTile(
        key: const ValueKey('registerMetricExports'),
        label: 'Outputs tracked',
        value: exports.length.toString(),
        icon: Icons.ios_share_outlined,
        tone: Tone.warning,
        footnote: lastExport == null
            ? 'No exports logged yet'
            : 'Last: ${lastExport.format.label} · ${formatDate(lastExport.exportedAt)}',
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 880 ? 4 : (width >= 340 ? 2 : 1);
        const gap = TabangSpace.md;
        // Lay the tiles out in explicit rows so every tile in a row shares the
        // tallest tile's height; the ragged second row is gone.
        final rows = <Widget>[];
        for (var i = 0; i < tiles.length; i += columns) {
          final end = i + columns > tiles.length ? tiles.length : i + columns;
          final chunk = tiles.sublist(i, end);
          if (rows.isNotEmpty) rows.add(const SizedBox(height: gap));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < columns; j++) ...[
                    if (j > 0) const SizedBox(width: gap),
                    Expanded(
                      child: j < chunk.length ? chunk[j] : const SizedBox(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(children: rows);
      },
    );
  }

  static const _monthNames = [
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

  String _monthName(int month) => _monthNames[month - 1];

  Widget _buildProgress(
    BuildContext context,
    List<DonationRegisterEntry> all,
    DateTime now,
  ) {
    final months = <({String label, int count})>[];
    for (var offset = 5; offset >= 0; offset--) {
      final month = DateTime(now.year, now.month - offset);
      final count = all
          .where(
            (entry) =>
                entry.donatedAt.year == month.year &&
                entry.donatedAt.month == month.month,
          )
          .length;
      final showYear = month.month == 1 || offset == 5;
      months.add((
        label: showYear
            ? '${_monthName(month.month)} ${month.year % 100}'
            : _monthName(month.month),
        count: count,
      ));
    }
    final classCounts = <({String label, int count, Color color})>[
      (
        label: 'NEW',
        count: all.where((e) => e.donorClass == 'NEW').length,
        color: TabangColors.success,
      ),
      (
        label: 'REGULAR',
        count: all.where((e) => e.donorClass == 'REGULAR').length,
        color: TabangColors.info,
      ),
      (
        label: 'NON-REGULAR',
        count: all.where((e) => e.donorClass == 'NON-REGULAR').length,
        color: TabangColors.warning,
      ),
    ];
    // Stock on the shelf, read from the same inventory records as Blood Bank
    // and the staff Inventory tab, so the three screens always agree.
    final typeCounts = [
      for (final type in BloodType.values)
        (type: type, count: _repo.unitsOfType(type)),
    ];
    final usableUnits = _repo.availableUnits.length;
    final unitRecords = _repo.units.length;

    // Bar scales: the busiest month is the full bar for the monthly panel;
    // every row on the register is the full bar for the class mix.
    final monthMax = months
        .map((m) => m.count)
        .fold<int>(0, (a, b) => a > b ? a : b);
    Widget monthPanel = _ProgressPanel(
      title: 'Last 6 months',
      subtitle: 'Recorded donations by month',
      scale: monthMax == 0
          ? 'No donations recorded in these months yet'
          : 'Full bar = busiest month ($monthMax '
                '${monthMax == 1 ? 'donation' : 'donations'})',
      scaleKey: const ValueKey('registerMonthScale'),
      children: [
        for (final month in months)
          _ProgressRow(
            label: month.label,
            value: month.count,
            max: monthMax < 1 ? 1 : monthMax,
            color: TabangColors.crimson,
          ),
      ],
    );
    Widget classPanel = _ProgressPanel(
      title: 'Donor classes',
      subtitle: 'Repeat-donation mix across the register',
      scale: all.isEmpty
          ? 'No rows on the register yet'
          : 'Full bar = all ${all.length} rows on the register',
      scaleKey: const ValueKey('registerClassScale'),
      children: [
        for (final cls in classCounts)
          _ProgressRow(
            label: cls.label,
            value: cls.count,
            max: all.length,
            color: cls.color,
          ),
      ],
    );

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Register progress'),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 640) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: monthPanel),
                    const SizedBox(width: TabangSpace.xl),
                    Expanded(child: classPanel),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  monthPanel,
                  const SizedBox(height: TabangSpace.lg),
                  classPanel,
                ],
              );
            },
          ),
          const SizedBox(height: TabangSpace.lg),
          Divider(height: 1, color: context.border),
          const SizedBox(height: TabangSpace.md),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Usable units by blood type',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                'Bags on hand, same as Blood Bank and staff Inventory. '
                '$usableUnits usable of $unitRecords unit records.',
                style: TextStyle(fontSize: 13, color: context.textMuted),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.md),
          LayoutBuilder(
            builder: (context, constraints) {
              // Keep each +/- pair together, including at large text scales.
              final space =
                  constraints.maxWidth /
                  MediaQuery.textScalerOf(context).scale(14);
              final columns = space >= 48 ? 8 : (space >= 18 ? 4 : 2);
              return Table(
                border: TableBorder.symmetric(
                  inside: BorderSide(color: context.border),
                ),
                children: [
                  for (var i = 0; i < typeCounts.length; i += columns)
                    TableRow(
                      children: [
                        for (final item in typeCounts.skip(i).take(columns))
                          Semantics(
                            label:
                                '${item.type.label}: ${item.count} usable units',
                            excludeSemantics: true,
                            child: Padding(
                              key: ValueKey(
                                'registerUnitCount-${item.type.label}',
                              ),
                              padding: const EdgeInsets.symmetric(
                                vertical: TabangSpace.sm,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    item.type.label,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: context.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${item.count}',
                                    style: TextStyle(
                                      fontSize: 17,
                                      height: 1.3,
                                      fontWeight: FontWeight.w600,
                                      color: context.textColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerCard(
    BuildContext context,
    List<DonationRegisterEntry> all,
    List<DonationRegisterEntry> rows,
    List<DonationRegisterEntry> selected,
    List<DonationRegisterEntry> exportRows,
    String scope,
  ) {
    final pageCount = rows.isEmpty
        ? 1
        : (rows.length + _pageSize - 1) ~/ _pageSize;
    final page = _page.clamp(0, pageCount - 1);
    final start = page * _pageSize;
    final pageRows = rows.skip(start).take(_pageSize).toList(growable: false);
    final pageIds = pageRows.map((entry) => entry.id).toList(growable: false);
    final pageSelected = pageIds.where(_selectedIds.contains).length;
    final allOnPage = pageIds.isNotEmpty && pageSelected == pageIds.length;
    final someOnPage = pageSelected > 0 && !allOnPage;
    final filters = _activeFilters();
    final status = selected.isNotEmpty
        ? '${selected.length} of ${rows.length} rows selected'
        : '${rows.length} ${rows.length == 1 ? 'row' : 'rows'}';
    final sortColumn = _sortColumn;
    final activeColumns = _activeColumns;
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(
        TabangSpace.lg,
        TabangSpace.lg,
        TabangSpace.lg,
        TabangSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Group 1 — the log's identity and its two tools: the search box and
          // the print preview button, all on one line on wide
          // screens.
          _buildLedgerHeader(context, exportRows, scope),
          const SizedBox(height: TabangSpace.md),
          Divider(height: 1, color: context.border),
          const SizedBox(height: TabangSpace.md),
          // Group 2 — what the table shows (views, row count, sort) and which
          // rows are ticked for export.
          _buildLedgerControls(
            context,
            filters: filters,
            pageIds: pageIds,
            rows: rows,
            selected: selected,
            status: status,
            sortColumn: sortColumn,
            allOnPage: allOnPage,
            someOnPage: someOnPage,
            pageCount: pageCount,
          ),
          const SizedBox(height: TabangSpace.md),
          // Group 3 — the table itself; its tinted heading row marks where the
          // data starts. The heading row stays put even when a search or filter
          // leaves no rows, so the columns never vanish mid-query.
          _RegisterTable(
            columns: activeColumns,
            enabledColumns: {
              for (final c in activeColumns)
                // Eligibility reads as a live status sentence, not a lookup
                // key, so it stays a plain heading instead of a menu.
                if (c != RegisterColumn.eligibility &&
                    (_filteredColumns.contains(c) ||
                        c == _sortColumn ||
                        (c.kind != RegisterFilter.choice &&
                            c != RegisterColumn.suspensionReason) ||
                        all.map(c.text).toSet().length > 1 ||
                        (c == RegisterColumn.suspensionReason &&
                            all.any((e) => c.text(e).isNotEmpty))))
                  c,
            },
            entries: pageRows,
            rowOffset: start,
            selectedIds: _selectedIds,
            onToggle: (id) => setState(() {
              if (!_selectedIds.remove(id)) _selectedIds.add(id);
            }),
            onHeaderTap: (col) => _openColumnMenu(col, all),
            filteredColumns: _filteredColumns,
            sortColumn: sortColumn,
            sortAscending: _sortAscending,
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: TabangSpace.md),
              child: Row(
                children: [
                  Icon(
                    Icons.inbox_outlined,
                    size: 18,
                    color: context.textMuted,
                  ),
                  const SizedBox(width: TabangSpace.sm),
                  Expanded(
                    child: Text(
                      'No donations match your search or filters.',
                      style: TextStyle(fontSize: 13, color: context.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          if (rows.length > _pageSize) ...[
            const SizedBox(height: TabangSpace.xs),
            Divider(height: 1, color: context.border),
            const SizedBox(height: TabangSpace.xs),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  key: const ValueKey('registerPrevPage'),
                  tooltip: 'Previous page',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  onPressed: page > 0
                      ? () => setState(() => _page = page - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    'Page ${page + 1} of $pageCount',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: context.textColor,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('registerNextPage'),
                  tooltip: 'Next page',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  onPressed: page < pageCount - 1
                      ? () => setState(() => _page = page + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text(
                    'Rows ${start + 1}–${start + pageRows.length} of '
                    '${rows.length}',
                    style: TextStyle(fontSize: 12, color: context.textMuted),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Title and helper on the left; on wide screens the search box and the two
  /// icon-only export buttons sit on the same line to its right. Narrow
  /// screens put the search and its buttons on one line under the helper.
  Widget _buildLedgerHeader(
    BuildContext context,
    List<DonationRegisterEntry> rows,
    String scope,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final inline = width >= 760;
        final title = Text(
          'Donation log',
          style: TextStyle(
            fontSize: 15,
            height: 1.3,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
            color: context.textColor,
          ),
        );
        final helper = Text(
          'Tap a marked heading to filter or sort.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: context.textMuted,
          ),
        );
        final search = TextField(
          key: const ValueKey('registerSearch'),
          controller: _searchController,
          onChanged: _setSearch,
          style: const TextStyle(fontSize: 15),
          decoration: InputDecoration(
            hintText: 'Search donor records',
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: _search.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey('registerSearchClear'),
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _searchController.clear();
                      _setSearch('');
                    },
                  ),
          ),
        );
        final actions = _buildExportActions(rows, scope);
        if (inline) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 2), helper],
                ),
              ),
              const SizedBox(width: TabangSpace.lg),
              SizedBox(width: width >= 1000 ? 380 : 300, child: search),
              const SizedBox(width: TabangSpace.sm),
              actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            const SizedBox(height: 2),
            helper,
            const SizedBox(height: TabangSpace.md),
            Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: TabangSpace.sm),
                actions,
              ],
            ),
          ],
        );
      },
    );
  }

  /// The strip between the header divider and the table.
  ///
  /// On one line: view chips on the left; how many rows there are, the sort
  /// pill and the selection pill on the right; the "Select this page" toggle
  /// and its Select all / Clear selection actions between them. Each group
  /// wraps as a whole when the line runs out of room, so no lone control is
  /// left floating on a half-empty row.
  Widget _buildLedgerControls(
    BuildContext context, {
    required List<_ActiveRegisterFilter> filters,
    required List<String> pageIds,
    required List<DonationRegisterEntry> rows,
    required List<DonationRegisterEntry> selected,
    required String status,
    required RegisterColumn? sortColumn,
    required bool allOnPage,
    required bool someOnPage,
    required int pageCount,
  }) {
    final smallButton = TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      minimumSize: const Size(0, 34),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        height: 1.3,
      ),
    );
    final customColumns = _customOrDefault;
    // Wrap owns the gaps so Columns also lines up when it starts a new row.
    final views = Wrap(
      spacing: TabangSpace.md,
      runSpacing: TabangSpace.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final v in RegisterView.values)
          ChoiceChip(
            key: ValueKey('registerView-${v.name}'),
            label: Text(v.label),
            selected: v == _view,
            onSelected: (_) => setState(() => _view = v),
          ),
        if (customColumns != null)
          ChoiceChip(
            key: const ValueKey('registerView-custom'),
            label: Text(
              _customColumns != null ? 'Custom columns' : 'Chapter default',
            ),
            selected: _view == null,
            onSelected: (_) => setState(() => _view = null),
          ),
        _buildColumnsButton(context),
      ],
    );
    final selection = pageIds.isEmpty
        ? null
        : Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: TabangSpace.xs,
            runSpacing: 2,
            children: [
              SelectionToggle(
                checkboxKey: const ValueKey('registerSelectPage'),
                label: 'Select this page (${pageIds.length})',
                value: allOnPage ? true : (someOnPage ? null : false),
                onToggle: () => setState(() {
                  if (allOnPage) {
                    _selectedIds.removeAll(pageIds);
                  } else {
                    _selectedIds.addAll(pageIds);
                  }
                }),
              ),
              if (selected.isNotEmpty &&
                  selected.length < rows.length &&
                  pageCount > 1)
                TextButton(
                  key: const ValueKey('registerSelectAll'),
                  onPressed: () => setState(
                    () => _selectedIds.addAll(rows.map((entry) => entry.id)),
                  ),
                  style: smallButton,
                  child: Text('Select all ${rows.length}'),
                ),
              if (selected.isNotEmpty)
                TextButton(
                  key: const ValueKey('registerClearSelection'),
                  onPressed: () => setState(_selectedIds.clear),
                  style: smallButton,
                  child: const Text('Clear selection'),
                ),
            ],
          );
    final meta = Wrap(
      spacing: TabangSpace.sm,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (sortColumn != null)
          StatusPill(
            'Sorted by ${sortColumn.label}: '
            '${_sortAscending ? sortColumn.ascLabel : sortColumn.descLabel}',
            dense: true,
            tone: Tone.neutral,
            icon: _sortAscending
                ? Icons.arrow_upward_rounded
                : Icons.arrow_downward_rounded,
          ),
        if (selected.isNotEmpty)
          StatusPill(
            'Selected rows (${selected.length})',
            dense: true,
            tone: Tone.brand,
            icon: Icons.check_box_outlined,
          ),
        if (selected.isEmpty)
          // Row counter: always visible while the table is on screen so the
          // number of rows in view is never a guess.
          StatusPill(
            status,
            key: const ValueKey('registerRowCounter'),
            dense: true,
            tone: Tone.neutral,
            icon: Icons.table_rows_outlined,
          )
        else
          Text(
            status,
            key: const ValueKey('registerSelectionCount'),
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: context.textMuted,
            ),
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (filters.isNotEmpty) ...[
          // Active filters: each pill removes its own filter when tapped.
          Wrap(
            spacing: TabangSpace.sm,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final filter in filters)
                _removableFilterChip(context, filter),
              TextButton.icon(
                key: const ValueKey('registerClearFilters'),
                onPressed: _clearFilters,
                icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                label: const Text('Clear filters'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
        ],
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: TabangSpace.md,
          runSpacing: TabangSpace.sm,
          children: [views, if (selection != null) selection, meta],
        ),
      ],
    );
  }

  String _historyDayLabel(DateTime day, DateTime now) {
    final today = DateTime.utc(now.year, now.month, now.day);
    final target = DateTime.utc(day.year, day.month, day.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Today · ${formatDate(day)}';
    if (diff == 1) return 'Yesterday · ${formatDate(day)}';
    return formatDate(day);
  }

  Widget _buildHistoryCard(
    BuildContext context,
    List<RegisterExportRecord> staffExports,
    DateTime now,
  ) {
    final exports = _myExports
        ? staffExports
              .where((e) => e.exportedById == _repo.currentUser?.id)
              .toList()
        : staffExports;
    const collapsedLimit = 8;
    final format = _historyFormat;
    final formatCounts = <RegisterExportFormat, int>{
      for (final item in RegisterExportFormat.values)
        item: exports.where((record) => record.format == item).length,
    };
    final matched = format == null
        ? exports
        : exports.where((record) => record.format == format).toList();
    final shown = _showAllHistory
        ? matched
        : matched.take(collapsedLimit).toList();

    // Group the visible records by calendar day (records are newest first).
    final groups = <({DateTime day, List<RegisterExportRecord> records})>[];
    for (final record in shown) {
      final day = _day(record.exportedAt);
      if (groups.isNotEmpty && groups.last.day == day) {
        groups.last.records.add(record);
      } else {
        groups.add((day: day, records: [record]));
      }
    }
    final grouped = <Widget>[];
    for (var g = 0; g < groups.length; g++) {
      final group = groups[g];
      if (g > 0) grouped.add(const SizedBox(height: TabangSpace.md));
      grouped.add(
        Padding(
          key: ValueKey(
            'registerExportDay-${group.day.year}-${group.day.month}-'
            '${group.day.day}',
          ),
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(
            children: [
              Icon(Icons.event_outlined, size: 13, color: context.textMuted),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  _historyDayLabel(group.day, now),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    color: context.textMuted,
                  ),
                ),
              ),
              Text(
                '${group.records.length} '
                '${group.records.length == 1 ? 'output' : 'outputs'}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: context.textMuted,
                ),
              ),
            ],
          ),
        ),
      );
      for (var i = 0; i < group.records.length; i++) {
        if (i > 0) grouped.add(Divider(height: 1, color: context.border));
        final record = group.records[i];
        grouped.add(
          ExportHistoryTile(
            record: record,
            onTap: record.source == ExportSource.register
                ? () => _openExport(record)
                : reportForExport(record.source) != null
                ? () => previewHistoryReport(context, record)
                : null,
          ),
        );
      }
    }

    Widget formatChip(
      String keyName,
      String label,
      RegisterExportFormat? value,
    ) {
      return ChoiceChip(
        key: ValueKey('registerHistoryFilter-$keyName'),
        label: Text(label),
        selected: _historyFormat == value,
        onSelected: (_) => setState(() {
          _historyFormat = value;
          _showAllHistory = false;
        }),
        visualDensity: VisualDensity.compact,
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      );
    }

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(
            'Export history',
            trailing: StatusPill(
              '${exports.length} tracked',
              dense: true,
              tone: exports.isEmpty ? Tone.neutral : Tone.success,
              icon: Icons.cloud_done_outlined,
            ),
          ),
          Text(
            'Open a register file or report to preview it. Other entries record activity only.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: context.textMuted,
            ),
          ),
          const SizedBox(height: TabangSpace.md),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final mine in [false, true])
                ChoiceChip(
                  label: Text(mine ? 'My exports' : 'All staff'),
                  selected: _myExports == mine,
                  onSelected: (_) => setState(() {
                    _myExports = mine;
                    _showAllHistory = false;
                  }),
                ),
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          if (exports.isEmpty)
            Container(
              padding: const EdgeInsets.all(TabangSpace.md),
              decoration: BoxDecoration(
                color: context.surfaceAlt,
                borderRadius: BorderRadius.circular(TabangRadius.sm),
                border: Border.all(color: context.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.history_outlined,
                    size: 18,
                    color: context.textMuted,
                  ),
                  const SizedBox(width: TabangSpace.sm),
                  Expanded(
                    child: Text(
                      _myExports
                          ? 'No exports from your staff account yet.'
                          : 'No exports yet. Print the register or download it as '
                                'PDF, Excel or CSV and each output will be listed here.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: context.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Wrap(
              spacing: TabangSpace.xs,
              runSpacing: TabangSpace.xs,
              children: [
                formatChip('all', 'All ${exports.length}', null),
                for (final item in RegisterExportFormat.values)
                  formatChip(
                    item.name,
                    '${item.label} ${formatCounts[item]}',
                    item,
                  ),
              ],
            ),
            const SizedBox(height: TabangSpace.sm),
            if (matched.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: TabangSpace.md),
                child: Text(
                  'No ${format!.label} exports logged yet.',
                  style: TextStyle(fontSize: 12.5, color: context.textMuted),
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: grouped,
              ),
            if (matched.length > collapsedLimit) ...[
              const SizedBox(height: TabangSpace.sm),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _showAllHistory
                          ? 'Showing all ${matched.length} tracked outputs.'
                          : 'Showing the latest $collapsedLimit of '
                                '${matched.length} tracked outputs.',
                      style: TextStyle(fontSize: 12, color: context.textMuted),
                    ),
                  ),
                  const SizedBox(width: TabangSpace.xs),
                  TextButton.icon(
                    key: const ValueKey('registerHistoryToggle'),
                    onPressed: () =>
                        setState(() => _showAllHistory = !_showAllHistory),
                    icon: Icon(
                      _showAllHistory
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                    ),
                    label: Text(_showAllHistory ? 'Show latest' : 'Show all'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _ProgressPanel extends StatelessWidget {
  const _ProgressPanel({
    required this.title,
    required this.subtitle,
    required this.scale,
    required this.scaleKey,
    required this.children,
  });

  final String title;
  final String subtitle;

  /// What a full bar means in this panel, so the bars are readable numbers
  /// instead of unlabelled lengths.
  final String scale;
  final Key scaleKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: TextStyle(fontSize: 12, color: context.textMuted),
        ),
        const SizedBox(height: 2),
        Text(
          scale,
          key: scaleKey,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: context.textMuted,
          ),
        ),
        const SizedBox(height: TabangSpace.md),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: TabangSpace.sm),
          children[i],
        ],
      ],
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    required this.value,
    required this.max,
    required this.color,
  });

  final String label;
  final int value;
  final int max;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          // Wide enough for the longest class label ("NON-REGULAR") at 14 px.
          width: 116,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: context.textColor,
            ),
          ),
        ),
        Expanded(
          child: ProportionBar(
            value: value.toDouble(),
            max: max <= 0 ? 1 : max.toDouble(),
            color: color,
            height: 8,
            trackColor: context.border.withValues(alpha: 0.35),
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(
            value.toString(),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
        ),
      ],
    );
  }
}

/// Horizontally scrollable A–M preview of the register rows.
///
/// When [onToggle] is supplied a leading checkbox column is added to every
/// row. Page selection stays above the horizontal scroller. When [onHeaderTap] is
/// supplied every column heading becomes a button that opens its sort/filter
/// menu. The history preview dialog reuses the same table without selection
/// ([selectedIds] null) or header menus ([onHeaderTap] null).
class _RegisterTable extends StatelessWidget {
  const _RegisterTable({
    required this.entries,
    required this.columns,
    this.enabledColumns = const {},
    this.rowOffset = 0,
    this.selectedIds,
    this.onToggle,
    this.onHeaderTap,
    this.filteredColumns = const <RegisterColumn>{},
    this.sortColumn,
    this.sortAscending = true,
  });

  final List<DonationRegisterEntry> entries;
  final List<RegisterColumn> columns;
  final Set<RegisterColumn> enabledColumns;
  final int rowOffset;
  final Set<String>? selectedIds;
  final ValueChanged<String>? onToggle;

  /// Opens the sort/filter menu for the tapped column heading.
  final ValueChanged<RegisterColumn>? onHeaderTap;

  /// Columns with an active filter, marked on their headings.
  final Set<RegisterColumn> filteredColumns;
  final RegisterColumn? sortColumn;
  final bool sortAscending;

  static const double _selectWidth = 44;

  @override
  Widget build(BuildContext context) {
    final selectable = selectedIds != null && onToggle != null;
    final scale = MediaQuery.textScalerOf(context).scale(12.5) / 12.5;
    final headerStyle = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.2,
      color: context.textMuted,
    );
    final bodyStyle = TextStyle(fontSize: 12.5, color: context.textColor);
    // Display position in the filtered, sorted list, not a donor ID or export field.
    final numberWidth = 32 * scale;
    final numberStyle = bodyStyle.copyWith(
      color: context.textMuted,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final header = Container(
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.xs),
      ),
      child: Row(
        children: [
          if (selectable) ...[
            const SizedBox(width: _selectWidth),
            SizedBox(
              width: numberWidth,
              child: Text(
                '#',
                semanticsLabel: 'Row number',
                textAlign: TextAlign.center,
                style: headerStyle,
              ),
            ),
          ],
          for (final col in columns)
            SizedBox(
              width: col.width * scale,
              child: onHeaderTap == null || !enabledColumns.contains(col)
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: TabangSpace.md,
                        vertical: 10,
                      ),
                      child: Text(
                        col.label,
                        key: ValueKey('registerLabel-${col.name}'),
                        style: headerStyle,
                      ),
                    )
                  : _ColumnHeader(
                      column: col,
                      filtered: filteredColumns.contains(col),
                      sorted: sortColumn == col,
                      ascending: sortAscending,
                      onTap: () => onHeaderTap!(col),
                    ),
            ),
        ],
      ),
    );

    final rows = <Widget>[];
    for (var r = 0; r < entries.length; r++) {
      final entry = entries[r];
      final isSelected = selectable && selectedIds!.contains(entry.id);
      final zebra = r.isOdd
          ? context.surfaceAlt.withValues(alpha: context.isDark ? 0.32 : 0.5)
          : null;
      final selectedBg = context.isDark
          ? const Color(0xFF3A1917)
          : TabangColors.crimsonSoft;
      Widget cell(RegisterColumn col, Widget child, {bool center = false}) =>
          SizedBox(
            width: col.width * scale,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TabangSpace.md,
                vertical: 9,
              ),
              child: Align(
                alignment: center ? Alignment.center : Alignment.centerLeft,
                child: child,
              ),
            ),
          );
      Text text(String value, {bool bold = false}) => Text(
        value,
        style: bodyStyle.copyWith(
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        ),
      );
      rows.add(
        Container(
          key: ValueKey('registerRow-${entry.id}'),
          decoration: BoxDecoration(
            color: isSelected ? selectedBg : zebra,
            border: Border(
              bottom: BorderSide(color: context.border.withValues(alpha: 0.55)),
            ),
          ),
          child: Row(
            children: [
              if (selectable) ...[
                SizedBox(
                  width: _selectWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Checkbox(
                        key: ValueKey('registerSelect-${entry.id}'),
                        value: isSelected,
                        onChanged: (_) => onToggle!(entry.id),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        semanticLabel: 'Select ${entry.donorName}',
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: numberWidth,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${rowOffset + r + 1}',
                      key: ValueKey('registerNumber-${entry.id}'),
                      semanticsLabel: 'Row ${rowOffset + r + 1}',
                      style: numberStyle,
                    ),
                  ),
                ),
              ],
              for (final col in columns)
                cell(
                  col,
                  switch (col) {
                    RegisterColumn.site => _SiteTag(
                      site: entry.site,
                      kind: entry.siteKind,
                    ),
                    RegisterColumn.count => StatusPill(
                      entry.statusCode,
                      dense: true,
                      tone: switch (entry.statusCode) {
                        '1ST' => Tone.success,
                        'MULTIPLE' => Tone.brand,
                        _ => Tone.neutral,
                      },
                    ),
                    RegisterColumn.donorClass => StatusPill(
                      entry.donorClass,
                      dense: true,
                      tone: switch (entry.donorClass) {
                        'NEW' => Tone.success,
                        'REGULAR' => Tone.info,
                        _ => Tone.warning,
                      },
                    ),
                    RegisterColumn.donorName
                        when selectable && entry.account != null =>
                      Tooltip(
                        message: 'Open donor record',
                        child: InkWell(
                          onTap: () =>
                              showUserRecordDialog(context, entry.account!),
                          child: text(entry.donorName, bold: true),
                        ),
                      ),
                    _ => text(
                      col.text(entry).isEmpty ? '–' : col.text(entry),
                      bold:
                          col == RegisterColumn.bloodType ||
                          col == RegisterColumn.donations,
                    ),
                  },
                  center: const {
                    RegisterColumn.date,
                    RegisterColumn.age,
                    RegisterColumn.sex,
                    RegisterColumn.bloodType,
                    RegisterColumn.component,
                    RegisterColumn.remarks,
                    RegisterColumn.count,
                    RegisterColumn.donorClass,
                  }.contains(col),
                ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [header, ...rows],
      ),
    );
  }
}

/// Clickable column heading: shows the column name plus a hint of its state —
/// a chevron when idle, a sort arrow when sorted, a funnel when filtered.
class _ColumnHeader extends StatelessWidget {
  const _ColumnHeader({
    required this.column,
    required this.filtered,
    required this.sorted,
    required this.ascending,
    required this.onTap,
  });

  final RegisterColumn column;
  final bool filtered;
  final bool sorted;
  final bool ascending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final active = filtered || sorted;
    final IconData icon;
    final Color iconColor;
    if (sorted) {
      icon = ascending
          ? Icons.arrow_upward_rounded
          : Icons.arrow_downward_rounded;
      iconColor = accent;
    } else if (filtered) {
      icon = Icons.filter_alt_rounded;
      iconColor = accent;
    } else {
      icon = Icons.expand_more_rounded;
      iconColor = context.textMuted;
    }
    return Semantics(
      button: true,
      label:
          '${column.label} column: ${column.order == RegisterOrder.none ? 'filter' : 'sort or filter'}',
      child: ExcludeSemantics(
        child: InkWell(
          key: ValueKey('registerCol-${column.name}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(TabangRadius.xs),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    column.label,
                    key: ValueKey('registerLabel-${column.name}'),
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                      color: active ? accent : context.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(icon, size: 13, color: iconColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bottom-sheet menu opened from a register column heading.
///
/// Every column uses the same layout: a heading with a close button, a Sort
/// section (tap the active direction again to clear the sort) and a Filter
/// section — MM / DD / YYYY boxes for the date column, a search box for the
/// other free-text columns, or a checklist with live counts for the
/// categorical ones. Active selections are highlighted, changes apply as they
/// are made, and the content keeps a readable width on wide screens.
class _ColumnMenuSheet extends StatefulWidget {
  const _ColumnMenuSheet({
    required this.column,
    required this.options,
    required this.initialText,
    required this.initialDate,
    required this.initialSelected,
    required this.isSorted,
    required this.isAscending,
    required this.onTextChanged,
    required this.onDateChanged,
    required this.onSelectionChanged,
    required this.onClearFilter,
    required this.onSort,
  });

  final RegisterColumn column;
  final List<_ColumnOption> options;
  final String initialText;
  final _DateFilterParts initialDate;
  final Set<String> initialSelected;
  final bool isSorted;
  final bool isAscending;
  final ValueChanged<String> onTextChanged;
  final ValueChanged<_DateFilterParts> onDateChanged;
  final ValueChanged<Set<String>> onSelectionChanged;
  final VoidCallback onClearFilter;

  /// Called with the chosen direction, or null to clear the sort.
  final ValueChanged<bool?> onSort;

  @override
  State<_ColumnMenuSheet> createState() => _ColumnMenuSheetState();
}

class _ColumnMenuSheetState extends State<_ColumnMenuSheet> {
  /// Keeps the menu a comfortable reading width on tablets and desktops.

  late final TextEditingController _textController = TextEditingController(
    text: widget.initialText,
  );
  late final TextEditingController _monthController = TextEditingController(
    text: widget.initialDate.month,
  );
  late final TextEditingController _dayController = TextEditingController(
    text: widget.initialDate.day,
  );
  late final TextEditingController _yearController = TextEditingController(
    text: widget.initialDate.year,
  );
  late final TextEditingController _optionController = TextEditingController();
  String _optionQuery = '';
  late Set<String> _selected = {...widget.initialSelected};
  late bool _isSorted = widget.isSorted;
  late bool _isAscending = widget.isAscending;

  @override
  void dispose() {
    _textController.dispose();
    _monthController.dispose();
    _dayController.dispose();
    _yearController.dispose();
    _optionController.dispose();
    super.dispose();
  }

  _DateFilterParts get _dateParts => (
    month: _monthController.text,
    day: _dayController.text,
    year: _yearController.text,
  );

  void _toggleSort(bool ascending) {
    setState(() {
      if (_isSorted && _isAscending == ascending) {
        _isSorted = false;
        _isAscending = true;
        widget.onSort(null);
      } else {
        _isSorted = true;
        _isAscending = ascending;
        widget.onSort(ascending);
      }
    });
  }

  void _toggleOption(String value) {
    setState(() {
      if (!_selected.remove(value)) _selected.add(value);
    });
    widget.onSelectionChanged({..._selected});
  }

  void _applyDate() {
    setState(() {});
    widget.onDateChanged(_dateParts);
  }

  void _clear() {
    setState(() {
      _textController.clear();
      _monthController.clear();
      _dayController.clear();
      _yearController.clear();
      _optionController.clear();
      _selected = <String>{};
      _optionQuery = '';
    });
    widget.onClearFilter();
  }

  static String _textHint(RegisterColumn col) => switch (col) {
    RegisterColumn.donorName => 'Search donor name',
    RegisterColumn.age => 'Search age',
    RegisterColumn.donorNumber => 'Search donor no.',
    RegisterColumn.address => 'Search barangay or address',
    RegisterColumn.contact => 'Search phone number',
    _ => 'Search ${col.label.toLowerCase()}',
  };

  static String _optionLabel(RegisterColumn col, String value) {
    if (col == RegisterColumn.component) {
      for (final item in BloodComponent.values) {
        if (item.code == value) return '${item.code} · ${item.label}';
      }
    }
    return value;
  }

  /// One of the three date boxes: MM, DD or YYYY. Digits only, capped at the
  /// width of the part, and tinted while it holds a value.
  Widget _dateBox({
    required String keyName,
    required TextEditingController controller,
    required String label,
    required int maxLength,
    required Color accent,
    required Color tint,
  }) {
    final filled = controller.text.isNotEmpty;
    final radius = BorderRadius.circular(TabangRadius.sm);
    return TextField(
      key: ValueKey(keyName),
      controller: controller,
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(maxLength),
      ],
      onChanged: (_) => _applyDate(),
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: filled ? accent : null,
      ),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        filled: filled,
        fillColor: tint,
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(
            color: filled
                ? accent.withValues(alpha: 0.6)
                : const Color(0x00000000),
          ),
        ),
      ),
    );
  }

  Widget _sortChip({
    required String label,
    required bool ascending,
    required Color accent,
    required Color tint,
    required bool dark,
  }) {
    final selected = _isSorted && _isAscending == ascending;
    return ChoiceChip(
      key: ValueKey(ascending ? 'registerSortAsc' : 'registerSortDesc'),
      label: Text(label),
      selected: selected,
      onSelected: (_) => _toggleSort(ascending),
      showCheckmark: true,
      checkmarkColor: accent,
      selectedColor: tint,
      backgroundColor: Colors.transparent,
      side: BorderSide(
        color: selected ? accent.withValues(alpha: 0.6) : context.border,
      ),
      visualDensity: VisualDensity.compact,
      labelStyle: TextStyle(
        fontSize: 12.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
        color: selected ? accent : context.textColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final col = widget.column;
    final kind = col.kind;
    final hasFilter = switch (kind) {
      RegisterFilter.dateParts =>
        _monthController.text.isNotEmpty ||
            _dayController.text.isNotEmpty ||
            _yearController.text.isNotEmpty,
      RegisterFilter.text => _textController.text.trim().isNotEmpty,
      RegisterFilter.choice || RegisterFilter.barangay => _selected.isNotEmpty,
    };
    final showOptionSearch = widget.options.length > 8;
    final query = _optionQuery.trim().toLowerCase();
    final options = query.isEmpty
        ? widget.options
        : widget.options
              .where((option) => option.value.toLowerCase().contains(query))
              .toList(growable: false);
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    final tint = accent.withValues(alpha: dark ? 0.24 : 0.11);
    final sectionStyle = TextStyle(
      fontSize: 12,
      height: 1.3,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.2,
      color: context.textMuted,
    );
    final helpStyle = TextStyle(
      fontSize: 12,
      height: 1.45,
      color: context.textMuted,
    );
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TabangSpace.lg,
          0,
          TabangSpace.lg,
          TabangSpace.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        // Shrink-wrap short menus and scroll the whole form when the keyboard
        // or a large text scale leaves too little room for the controls.
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        col.label,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('registerColumnMenuClose'),
                      tooltip: 'Done',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: TabangSpace.xs),
                if (col.order != RegisterOrder.none) ...[
                  Text('Sort', style: sectionStyle),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: TabangSpace.sm,
                    runSpacing: 6,
                    children: [
                      _sortChip(
                        label: col.ascLabel,
                        ascending: true,
                        accent: accent,
                        tint: tint,
                        dark: dark,
                      ),
                      _sortChip(
                        label: col.descLabel,
                        ascending: false,
                        accent: accent,
                        tint: tint,
                        dark: dark,
                      ),
                    ],
                  ),
                  const SizedBox(height: TabangSpace.md),
                  Divider(height: 1, color: context.border),
                  const SizedBox(height: TabangSpace.sm),
                ],
                // Filter section heading, with Clear once anything is set.
                Row(
                  children: [
                    Expanded(child: Text('Filter', style: sectionStyle)),
                    if (hasFilter)
                      TextButton(
                        key: const ValueKey('registerColumnFilterClear'),
                        onPressed: _clear,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        child: const Text('Clear'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (kind == RegisterFilter.dateParts) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 2,
                        child: _dateBox(
                          keyName: 'registerDateMonth',
                          controller: _monthController,
                          label: 'MM',
                          maxLength: 2,
                          accent: accent,
                          tint: tint,
                        ),
                      ),
                      const SizedBox(width: TabangSpace.sm),
                      Expanded(
                        flex: 2,
                        child: _dateBox(
                          keyName: 'registerDateDay',
                          controller: _dayController,
                          label: 'DD',
                          maxLength: 2,
                          accent: accent,
                          tint: tint,
                        ),
                      ),
                      const SizedBox(width: TabangSpace.sm),
                      Expanded(
                        flex: 3,
                        child: _dateBox(
                          keyName: 'registerDateYear',
                          controller: _yearController,
                          label: 'YYYY',
                          maxLength: 4,
                          accent: accent,
                          tint: tint,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: TabangSpace.sm),
                  Text(
                    'Use any part of the date. Enter just the year for a full year.',
                    style: helpStyle,
                  ),
                ] else if (kind == RegisterFilter.text) ...[
                  TextField(
                    key: const ValueKey('registerColumnSearch'),
                    controller: _textController,
                    keyboardType: col == RegisterColumn.contact
                        ? TextInputType.phone
                        : TextInputType.text,
                    onChanged: (value) {
                      setState(() {});
                      widget.onTextChanged(value);
                    },
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: _textHint(col),
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 17),
                    ),
                  ),
                  if (col == RegisterColumn.donorName) ...[
                    const SizedBox(height: TabangSpace.sm),
                    Text(
                      'Enter any part of the name, in any order.',
                      style: helpStyle,
                    ),
                  ],
                ] else ...[
                  if (showOptionSearch)
                    Padding(
                      padding: const EdgeInsets.only(bottom: TabangSpace.sm),
                      child: TextField(
                        key: const ValueKey('registerColumnOptionSearch'),
                        controller: _optionController,
                        onChanged: (value) =>
                            setState(() => _optionQuery = value),
                        style: const TextStyle(fontSize: 14),
                        decoration: const InputDecoration(
                          hintText: 'Search values',
                          isDense: true,
                          prefixIcon: Icon(Icons.search, size: 17),
                        ),
                      ),
                    ),
                  if (options.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: TabangSpace.md,
                      ),
                      child: Text(
                        'No values match.',
                        style: TextStyle(
                          fontSize: 14,
                          color: context.textMuted,
                        ),
                      ),
                    )
                  else
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: context.border),
                        borderRadius: BorderRadius.circular(TabangRadius.md),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          TabangRadius.md - 1,
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          primary: false,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: EdgeInsets.zero,
                          itemCount: options.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            color: context.border.withValues(alpha: 0.6),
                          ),
                          itemBuilder: (context, index) {
                            final option = options[index];
                            final checked = _selected.contains(option.value);
                            return Material(
                              color: checked ? tint : Colors.transparent,
                              child: InkWell(
                                key: ValueKey(
                                  'registerColOption-${col.name}-${option.value}',
                                ),
                                onTap: () => _toggleOption(option.value),
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      left: BorderSide(
                                        width: 3,
                                        color: checked
                                            ? accent
                                            : Colors.transparent,
                                      ),
                                    ),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Checkbox(
                                        value: checked,
                                        onChanged: (_) =>
                                            _toggleOption(option.value),
                                        visualDensity: VisualDensity.compact,
                                        materialTapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          _optionLabel(col, option.value),
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: checked
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: checked
                                                ? accent
                                                : context.textColor,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: TabangSpace.sm),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: checked
                                              ? accent.withValues(
                                                  alpha: dark ? 0.24 : 0.14,
                                                )
                                              : context.surfaceAlt,
                                          borderRadius: BorderRadius.circular(
                                            TabangRadius.pill,
                                          ),
                                        ),
                                        child: Text(
                                          '${option.count}',
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: checked
                                                ? accent
                                                : context.textMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SiteTag extends StatelessWidget {
  const _SiteTag({required this.site, required this.kind});

  final String site;
  final DonationSiteKind kind;

  @override
  Widget build(BuildContext context) {
    final drive = kind == DonationSiteKind.drive;
    final fg = drive
        ? (context.isDark
              ? TabangColors.successOnDark
              : const Color(0xFF0B6B33))
        : (context.isDark ? TabangColors.infoOnDark : TabangColors.info);
    final bg = drive ? context.successBg : context.infoBg;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(TabangRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            drive ? Icons.event_outlined : Icons.storefront_outlined,
            size: 12,
            color: fg,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              site,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.2,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Read-only preview of a logged Excel or CSV output: the captured rows and a
/// "Download again" action that regenerates the file and logs a new output.
class _ExportPreviewDialog extends StatelessWidget {
  const _ExportPreviewDialog({
    required this.record,
    required this.entries,
    required this.missing,
  });

  final RegisterExportRecord record;
  final List<DonationRegisterEntry> entries;

  /// Captured rows that are no longer on the register.
  final int missing;

  @override
  Widget build(BuildContext context) {
    final legacy = record.rowIds.isEmpty;
    final (IconData icon, Tone tone) = switch (record.format) {
      RegisterExportFormat.pdf => (Icons.picture_as_pdf_outlined, Tone.danger),
      RegisterExportFormat.excel => (Icons.table_chart_outlined, Tone.success),
      RegisterExportFormat.csv => (Icons.description_outlined, Tone.info),
    };
    final toneFg = switch (tone) {
      Tone.danger =>
        context.isDark ? TabangColors.dangerOnDark : TabangColors.danger,
      Tone.success =>
        context.isDark ? TabangColors.successOnDark : TabangColors.success,
      _ => context.isDark ? TabangColors.infoOnDark : TabangColors.info,
    };
    final toneBg = switch (tone) {
      Tone.danger => context.dangerBg,
      Tone.success => context.successBg,
      _ => context.infoBg,
    };
    final canDownload = !legacy && entries.isNotEmpty;

    Widget notice(IconData noticeIcon, String text, {Tone? noticeTone}) {
      final danger = noticeTone == Tone.danger;
      return Container(
        padding: const EdgeInsets.all(TabangSpace.md),
        decoration: BoxDecoration(
          color: danger ? context.dangerBg : context.surfaceAlt,
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          border: Border.all(color: context.border),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              noticeIcon,
              size: 18,
              color: danger ? TabangColors.danger : context.textMuted,
            ),
            const SizedBox(width: TabangSpace.sm),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: context.textColor,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return TabangDialog(
      title: record.fileName,
      subtitle: 'Export preview',
      icon: icon,
      iconBackground: toneBg,
      iconColor: toneFg,
      maxWidth: 1040,
      actions: TabangDialogActions(
        leading: [
          OutlinedButton(
            key: const ValueKey('registerExportPreviewClose'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Close'),
          ),
        ],
        trailing: [
          if (canDownload)
            FilledButton.icon(
              key: const ValueKey('registerExportAgain'),
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Download again'),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(record.format.label, dense: true, tone: tone),
              StatusPill(
                '${record.rowCount} ${record.rowCount == 1 ? 'row' : 'rows'}',
                dense: true,
                tone: Tone.brand,
                icon: Icons.table_rows_outlined,
              ),
              StatusPill(record.scope, dense: true, tone: Tone.brand),
              StatusPill(
                '${formatDateTime(record.exportedAt)} · ${record.exportedByAlias}',
                dense: true,
                tone: Tone.neutral,
                icon: Icons.history_outlined,
              ),
              StatusPill(record.id, dense: true, tone: Tone.neutral),
            ],
          ),
          const SizedBox(height: TabangSpace.md),
          if (legacy)
            notice(
              Icons.info_outline,
              'This output was logged before row snapshots were kept, so the '
              'rows it contained were not saved and cannot be previewed. '
              'Export the register again to keep a previewable copy.',
            )
          else if (entries.isEmpty)
            notice(
              Icons.report_outlined,
              'None of the rows captured in this output are on the register '
              'any more.',
              noticeTone: Tone.danger,
            )
          else ...[
            if (missing > 0) ...[
              notice(
                Icons.info_outline,
                '$missing of ${record.rowIds.length} captured rows are no '
                'longer on the register and are left out of this preview.',
              ),
              const SizedBox(height: TabangSpace.md),
            ],
            Text(
              'Captured visits · current account details',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.textMuted,
              ),
            ),
            const SizedBox(height: TabangSpace.sm),
            _RegisterTable(entries: entries, columns: RegisterColumn.values),
          ],
        ],
      ),
    );
  }
}

/// What the column dialog returned: a new column set, or a request to reset
/// to the default.
class _ColumnChoice {
  const _ColumnChoice({required this.columns, required this.asDefault})
    : reset = false;

  const _ColumnChoice.reset() : columns = null, asDefault = false, reset = true;

  final List<RegisterColumn>? columns;
  final bool asDefault;
  final bool reset;
}

/// Column picker for the donor register table.
///
/// Every chapter staff member can tick the columns of their own table; an
/// admin also gets the option to save the same choice as the chapter default
/// for staff who have not picked their own.
class _RegisterColumnsDialog extends StatefulWidget {
  const _RegisterColumnsDialog({
    required this.initial,
    required this.isAdmin,
    required this.personalised,
    required this.hasDefault,
  });

  final Set<RegisterColumn> initial;
  final bool isAdmin;
  final bool personalised;
  final bool hasDefault;

  @override
  State<_RegisterColumnsDialog> createState() => _RegisterColumnsDialogState();
}

class _RegisterColumnsDialogState extends State<_RegisterColumnsDialog> {
  late final Set<RegisterColumn> _picked = {...widget.initial};
  bool _asDefault = false;

  List<RegisterColumn> get _ordered => [
    for (final column in RegisterColumn.values)
      if (_picked.contains(column)) column,
  ];

  @override
  Widget build(BuildContext context) {
    final canReset =
        widget.personalised || (widget.isAdmin && widget.hasDefault);
    return AlertDialog(
      title: const Text('Table columns'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Choose which columns to show. This only affects your table.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: context.textMuted,
              ),
            ),
            const SizedBox(height: TabangSpace.sm),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final column in RegisterColumn.values)
                      _ColumnPickRow(
                        column: column,
                        selected: _picked.contains(column),
                        onChanged: (value) => setState(() {
                          if (value) {
                            _picked.add(column);
                          } else {
                            _picked.remove(column);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.isAdmin) ...[
              Divider(height: TabangSpace.lg, color: context.border),
              CheckboxListTile(
                key: const ValueKey('registerColumnsSetDefault'),
                value: _asDefault,
                onChanged: (value) =>
                    setState(() => _asDefault = value ?? false),
                title: const Text(
                  'Set as the default for all staff',
                  style: TextStyle(fontSize: 13.5),
                ),
                subtitle: const Text(
                  'Staff who have not picked their own columns see this table.',
                  style: TextStyle(fontSize: 12, height: 1.35),
                ),
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
            const SizedBox(height: TabangSpace.xs),
            Text(
              '${_picked.length} of ${RegisterColumn.values.length} columns '
              'selected',
              key: const ValueKey('registerColumnCount'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.textMuted,
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (canReset)
          TextButton(
            key: const ValueKey('registerColumnsReset'),
            onPressed: () =>
                Navigator.pop(context, const _ColumnChoice.reset()),
            child: const Text('Reset to default'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('registerColumnsApply'),
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  _ColumnChoice(columns: _ordered, asDefault: _asDefault),
                ),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

/// One column choice in the column picker.
///
/// Ticked rows carry the same crimson tint, bold label and drawn tick as the
/// selected rows in every other TABANG list, so "what is selected" reads at a
/// glance instead of relying on the checkbox glyph alone.
class _ColumnPickRow extends StatelessWidget {
  const _ColumnPickRow({
    required this.column,
    required this.selected,
    required this.onChanged,
  });

  final RegisterColumn column;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected
            ? accent.withValues(alpha: dark ? 0.20 : 0.09)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          side: BorderSide(
            color: selected
                ? accent.withValues(alpha: 0.30)
                : Colors.transparent,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('registerColumnOption-${column.name}'),
          onTap: () => onChanged(!selected),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: selected ? accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: selected ? accent : context.textMuted,
                      width: 1.6,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          Icons.check_rounded,
                          size: 15,
                          color: dark ? TabangColors.donorRedInk : Colors.white,
                        )
                      : null,
                ),
                const SizedBox(width: TabangSpace.sm + 2),
                Expanded(
                  child: Text(
                    column.label,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? accent : context.textColor,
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
}
