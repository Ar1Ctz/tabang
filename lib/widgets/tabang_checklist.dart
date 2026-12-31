import 'package:flutter/material.dart';

import '../theme.dart';

/// One tickable option in a [TabangChecklist].
class TabangChecklistOption<T> {
  const TabangChecklistOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// A multi-select filter that reads as a checklist of what to show.
///
/// It keeps [TabangDropdown]'s field look — a caption above a bordered box
/// that carries the current summary, a result count and a chevron that flips
/// while the sheet is open — but tapping it opens a sheet of checkboxes
/// instead of a single-choice list. A single-choice dropdown could only ever
/// say "one urgency" or "one state"; requesters and donors usually want to see
/// a few states together ("Open and Matched"), so every option can be ticked
/// at once.
///
/// Ticking a row applies straight away and the sheet stays open, so several
/// boxes can be ticked in one visit to the sheet. Leaving every box unticked
/// means "no filter": show everything, which the field summarises with
/// [allLabel].
class TabangChecklist<T> extends StatefulWidget {
  const TabangChecklist({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.label,
    this.title,
    this.allLabel = 'All',
    this.countFor,
    this.resultCount,
    this.style,
    this.enabled = true,
  });

  final List<TabangChecklistOption<T>> options;

  /// The values currently ticked. Empty means no filter: show everything.
  final Set<T> selected;

  /// Called with the complete new selection after every tick or untick.
  final ValueChanged<Set<T>> onChanged;

  /// Caption shown above the field ("Urgency").
  final String? label;

  /// Heading of the checklist sheet; falls back to [label].
  final String? title;

  /// Summary shown in the field while nothing is ticked ("All urgencies").
  final String allLabel;

  /// How many results carry each option, given the other active filters.
  /// Returning null hides the badge for that option.
  ///
  /// Like the dropdown's facet count, the page should ignore this checklist's
  /// own selection while counting, so each row shows the size of its slice of
  /// the board rather than only what the current ticks leave over.
  final int? Function(T value)? countFor;

  /// How many results the current selection leaves, shown in the field.
  final int? resultCount;

  /// Field text style; the colour is still chosen from the selection state.
  final TextStyle? style;

  final bool enabled;

  @override
  State<TabangChecklist<T>> createState() => _TabangChecklistState<T>();
}

class _TabangChecklistState<T> extends State<TabangChecklist<T>> {
  bool _open = false;

  List<String> get _selectedLabels => [
    for (final option in widget.options)
      if (widget.selected.contains(option.value)) option.label,
  ];

  /// One ticked option is named outright; several collapse to the first label
  /// plus a "+N" so the field stays one line even in a half-width cell.
  String get _summary {
    final labels = _selectedLabels;
    if (labels.isEmpty) return widget.allLabel;
    if (labels.length == 1) return labels.first;
    return '${labels.first} +${labels.length - 1}';
  }

  Future<void> _openSheet() async {
    if (!widget.enabled) return;
    setState(() => _open = true);
    // The sheet owns its ticks while it is open. Read the page's latest live
    // values (through the widget captured here) rather than pushing copies
    // into it, so a rebuild never replaces the sheet with a stale snapshot.
    final live = widget;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.surface,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(TabangRadius.lg),
        ),
      ),
      builder: (sheetContext) => _ChecklistSheet<T>(
        options: live.options,
        initial: live.selected,
        title: live.title ?? live.label ?? 'Show',
        allLabel: live.allLabel,
        countFor: live.countFor,
        onChanged: live.onChanged,
      ),
    );
    if (!mounted) return;
    setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.selected.isNotEmpty;
    final labels = _selectedLabels;
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final caption = widget.label;

    // The tooltip spells out the whole selection for pointer users: the field
    // itself only has room for "Critical +1".
    final field = InkWell(
      onTap: widget.enabled ? _openSheet : null,
      borderRadius: BorderRadius.circular(TabangRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: TabangSpace.md,
          vertical: 11,
        ),
        decoration: BoxDecoration(
          color: widget.enabled ? context.surface : context.surfaceAlt,
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          border: Border.all(
            color: active ? accent.withValues(alpha: 0.55) : context.border,
            width: active ? 1.3 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _summary,
                      // One line, always: a summary that wraps makes its
                      // field taller than its neighbours in the filter grid,
                      // and the centred Row then drops the shorter column's
                      // caption out of line with the rest.
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: (widget.style ?? const TextStyle(fontSize: 14))
                          .copyWith(
                            color: active
                                ? context.textColor
                                : context.textMuted,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                    ),
                  ),
                  if (widget.resultCount != null) ...[
                    const SizedBox(width: 6),
                    _CountPill(widget.resultCount!, selected: active),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: const Duration(milliseconds: 160),
              child: Icon(
                Icons.keyboard_arrow_down,
                size: 19,
                color: context.textMuted,
              ),
            ),
          ],
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (caption != null && caption.isNotEmpty) ...[
          Text(
            caption,
            style: TextStyle(fontSize: 12.5, color: context.textMuted),
          ),
          const SizedBox(height: 4),
        ],
        if (active && labels.length > 1)
          Tooltip(message: labels.join(', '), child: field)
        else
          field,
      ],
    );
  }
}

/// The checklist itself: one checkbox row per option, live counts, a "Show all"
/// reset and a Done button that closes the sheet.
class _ChecklistSheet<T> extends StatefulWidget {
  const _ChecklistSheet({
    required this.options,
    required this.initial,
    required this.title,
    required this.allLabel,
    required this.onChanged,
    this.countFor,
  });

  final List<TabangChecklistOption<T>> options;
  final Set<T> initial;
  final String title;
  final String allLabel;
  final int? Function(T value)? countFor;
  final ValueChanged<Set<T>> onChanged;

  @override
  State<_ChecklistSheet<T>> createState() => _ChecklistSheetState<T>();
}

class _ChecklistSheetState<T> extends State<_ChecklistSheet<T>> {
  late final Set<T> _selected = {...widget.initial};

  void _toggle(T value) {
    setState(() {
      if (!_selected.remove(value)) _selected.add(value);
    });
    // Hand the page a copy: it keeps the set as its own state, and the sheet
    // keeps ticking against its local copy.
    widget.onChanged(Set<T>.of(_selected));
  }

  void _showAll() {
    if (_selected.isEmpty) return;
    setState(_selected.clear);
    widget.onChanged(<T>{});
  }

  @override
  Widget build(BuildContext context) {
    final hasSelection = _selected.isNotEmpty;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          TabangSpace.md,
          0,
          TabangSpace.md,
          TabangSpace.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('checklistShowAll'),
                    onPressed: hasSelection ? _showAll : null,
                    child: const Text('Show all'),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: TabangSpace.xs),
                child: Text(
                  'Select one or more options. Clear all selections to see every result.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: context.textMuted,
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.options.length,
                  itemBuilder: (context, index) {
                    final option = widget.options[index];
                    final checked = _selected.contains(option.value);
                    final count = widget.countFor?.call(option.value);
                    return _ChecklistRow(
                      label: option.label,
                      checked: checked,
                      count: count,
                      onTap: () => _toggle(option.value),
                    );
                  },
                ),
              ),
              const SizedBox(height: TabangSpace.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('checklistDone'),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChecklistRow extends StatelessWidget {
  const _ChecklistRow({
    required this.label,
    required this.checked,
    required this.onTap,
    this.count,
  });

  final String label;
  final bool checked;
  final VoidCallback onTap;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    return Semantics(
      checked: checked,
      child: InkWell(
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: TabangSpace.xs,
            vertical: 6,
          ),
          decoration: BoxDecoration(
            color: checked
                ? accent.withValues(alpha: 0.08)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(TabangRadius.sm),
          ),
          child: Row(
            children: [
              // A hand-drawn box rather than the stock Checkbox: the stock one
              // brings its own 48 px hit target and pink palette, which made
              // the rows taller than the dropdown rows they replace.
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: checked ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: checked ? accent : context.textMuted,
                    width: 1.6,
                  ),
                ),
                child: checked
                    ? Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: context.isDark
                            ? TabangColors.donorRedInk
                            : Colors.white,
                      )
                    : null,
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: checked ? FontWeight.w700 : FontWeight.w500,
                      color: checked ? accent : context.textColor,
                    ),
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: TabangSpace.sm),
                _CountPill(count!, selected: checked),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The result estimate beside a checklist option or in the field.
///
/// Deliberately quiet — a small pill in the muted palette — so the labels stay
/// the thing being scanned, and announced to screen readers with the unit
/// ("3 results") the bare number would lose.
class _CountPill extends StatelessWidget {
  const _CountPill(this.count, {this.selected = false});

  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final fg = selected ? accent : context.textMuted;
    return Semantics(
      label: '$count result${count == 1 ? '' : 's'}',
      child: Container(
        constraints: const BoxConstraints(minWidth: 24),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.10) : context.surfaceAlt,
          borderRadius: BorderRadius.circular(TabangRadius.pill),
          border: Border.all(
            color: selected ? accent.withValues(alpha: 0.28) : context.border,
          ),
        ),
        child: ExcludeSemantics(
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}
