import 'package:flutter/material.dart';

import '../theme.dart';

/// Visual weight of a [CardActionButton].
enum CardActionTone {
  /// Quiet secondary action: outlined, surface fill.
  outlined,

  /// Primary action on a card: tinted tonal fill in the brand colour.
  tonal,

  /// Strongest action: solid brand fill.
  primary,
}

/// A card action button that keeps the same shape, height and label behaviour
/// on phones and desktops.
///
/// The label sits in a [FittedBox] so a long caption (or a wide system font,
/// or the large test font) scales down inside its slot instead of wrapping to
/// two lines or overflowing a half-width button. Top-level [Row] actions are
/// therefore always the same height and never ragged.
class CardActionButton extends StatelessWidget {
  const CardActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.tone = CardActionTone.outlined,
    this.tooltip,
    this.expand = true,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final CardActionTone tone;

  /// Optional tooltip; defaults to none so the visible label speaks for itself.
  final String? tooltip;

  /// Whether the button fills the width it is given. Leave true inside a
  /// [CardActionBar]; a compact icon-only or trailing use can turn it off.
  final bool expand;

  static const double height = 38;

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 16),
        const SizedBox(width: 6),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, maxLines: 1, softWrap: false),
          ),
        ),
      ],
    );
    const padding = EdgeInsets.symmetric(horizontal: 10);
    const textStyle = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700);
    Widget button;
    switch (tone) {
      case CardActionTone.primary:
        button = FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, height),
            padding: padding,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: textStyle,
          ),
          child: content,
        );
      case CardActionTone.tonal:
        button = FilledButton.tonal(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, height),
            padding: padding,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: textStyle,
          ),
          child: content,
        );
      case CardActionTone.outlined:
        button = OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, height),
            padding: padding,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: textStyle,
          ),
          child: content,
        );
    }
    if (expand) {
      button = SizedBox(width: double.infinity, child: button);
    }
    final hint = tooltip;
    return hint == null ? button : Tooltip(message: hint, child: button);
  }
}

/// Lays out a card's footer actions so desktop and phone read the same:
///
///  * one action spans the card width;
///  * several actions share a single row of equal-width buttons whenever the
///    card is wide enough for them ([minRowWidth]);
///  * narrower cards stack the same buttons full-width instead of wrapping
///    one stretched button and one short orphan.
class CardActionBar extends StatelessWidget {
  const CardActionBar({
    super.key,
    required this.actions,
    this.minRowWidth = 250,
    this.spacing = TabangSpace.sm,
    this.runSpacing = TabangSpace.sm,
  });

  final List<Widget> actions;

  /// Card content width at or above which several actions sit side by side.
  /// Below it they stack so every button keeps a comfortable tap target.
  final double minRowWidth;
  final double spacing;
  final double runSpacing;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    if (actions.length == 1) {
      return SizedBox(width: double.infinity, child: actions.single);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth >= minRowWidth;
        if (sideBySide) {
          return Row(
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) SizedBox(width: spacing),
                Expanded(child: actions[i]),
              ],
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) SizedBox(height: runSpacing),
              actions[i],
            ],
          ],
        );
      },
    );
  }
}

/// Pin a pair to opposite edges without splitting the width into equal slots.
/// If accessibility text needs more room, move a whole action, not one word.
class SpacedCardActions extends StatelessWidget {
  const SpacedCardActions({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Wrap(
      alignment: children.length == 1
          ? WrapAlignment.end
          : WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: TabangSpace.md,
      runSpacing: TabangSpace.sm,
      children: children,
    ),
  );
}
