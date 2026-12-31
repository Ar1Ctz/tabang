import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme.dart';
import 'common.dart';

/// Per-blood-type stock cards: blood type chip, usable unit count, a status
/// dot and label, and a bar scaled to the fullest type.
///
/// Shared by the Donor Blood Bank ("Usable units by blood type") and the staff
/// Inventory "Blood units" tab so both surfaces read the same way.
class BloodTypeStockStrip extends StatelessWidget {
  const BloodTypeStockStrip({
    super.key,
    required this.title,
    required this.subtitle,
    required this.counts,
    this.selected,
    this.onSelect,
    this.cardKeyPrefix,
  });

  final String title;
  final String subtitle;

  /// Usable units on the shelf for each blood type.
  final Map<BloodType, int> counts;

  /// Card drawn as selected, if any.
  final BloodType? selected;

  /// Called with the tapped type, or null when the selected card is tapped
  /// again to clear the filter. Cards are static when this is null.
  final ValueChanged<BloodType?>? onSelect;

  /// When set, each card is keyed `'$cardKeyPrefix-<type label>'`.
  final String? cardKeyPrefix;

  static String statusLabelFor(int count) => count == 0
      ? 'Out of stock'
      : count <= 1
      ? 'Low stock'
      : 'Available';

  static Tone statusToneFor(int count) => count == 0
      ? Tone.danger
      : count <= 1
      ? Tone.warning
      : Tone.success;

  static Color _toneColor(Tone tone) => tone == Tone.success
      ? TabangColors.success
      : tone == Tone.warning
      ? TabangColors.warning
      : TabangColors.danger;

  @override
  Widget build(BuildContext context) {
    final maxCount = counts.values.fold<int>(1, (a, b) => a > b ? a : b);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Tiles get narrower on phones; four fixed columns squeezed the count
        // labels to one character per line.
        final available =
            constraints.maxWidth /
            MediaQuery.textScalerOf(context).scale(14) *
            14;
        final columns = available < 285
            ? 1
            : available < 420
            ? 2
            : available < 720
            ? 3
            : available < 1100
            ? 4
            : 8;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(fontSize: 13, color: context.textMuted),
            ),
            const SizedBox(height: TabangSpace.md),
            Wrap(
              spacing: TabangSpace.md,
              runSpacing: TabangSpace.md,
              children: [
                for (final type in BloodType.values)
                  SizedBox(
                    width:
                        (constraints.maxWidth -
                            TabangSpace.md * (columns - 1)) /
                        columns,
                    child: _card(context, type, maxCount),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context, BloodType type, int maxCount) {
    final count = counts[type] ?? 0;
    final tone = statusToneFor(count);
    final toneColor = _toneColor(tone);
    final isSelected = selected == type;
    final selectable = onSelect != null;
    final toggle = selectable
        ? () => onSelect!(isSelected ? null : type)
        : null;
    final card = SurfaceCard(
      key: cardKeyPrefix == null
          ? null
          : ValueKey('$cardKeyPrefix-${type.label}'),
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(TabangRadius.md),
        onTap: toggle,
        child: Container(
          padding: const EdgeInsets.all(TabangSpace.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(TabangRadius.md),
            border: Border.all(
              color: isSelected ? TabangColors.crimson : Colors.transparent,
              width: isSelected ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  BloodTypeChip(type, size: 30),
                  const SizedBox(width: TabangSpace.sm),
                  Expanded(
                    child: Text(
                      '$count unit${count == 1 ? '' : 's'}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: toneColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                statusLabelFor(count),
                style: TextStyle(fontSize: 12.5, color: context.textMuted),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(TabangRadius.pill),
                child: LinearProgressIndicator(
                  minHeight: 4,
                  value: maxCount == 0 ? 0 : count / maxCount,
                  color: toneColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Give screen readers the full reading of the card in one phrase.
    return Semantics(
      button: selectable,
      onTap: toggle,
      selected: selectable ? isSelected : null,
      label:
          '${type.label}: $count usable unit${count == 1 ? '' : 's'}, '
          '${statusLabelFor(count)}',
      excludeSemantics: true,
      child: card,
    );
  }
}
