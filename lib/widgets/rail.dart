import 'package:flutter/material.dart';

import '../theme.dart';

/// Shared geometry and reveal behavior for the desktop navigation rail.
///
/// The rail keeps one layout in both states. As its width changes, labels are
/// revealed inside a growing clip at their final size, so nothing shrinks,
/// re-wraps or jumps when the rail finishes opening.
class RailMetrics {
  /// Horizontal padding around rail rows, shared with the profile card and
  /// notification bell so every row lines up on one column.
  static const double listPadding = TabangSpace.sm;

  const RailMetrics({
    required this.collapsedWidth,
    required this.expandedWidth,
    required this.iconSize,
    required this.rowVerticalPadding,
    required this.labelGap,
    this.trailingPadding = TabangSpace.md,
  });

  final double collapsedWidth;
  final double expandedWidth;
  final double iconSize;
  final double rowVerticalPadding;
  final double labelGap;
  final double trailingPadding;

  /// Left inset inside a row so its icon centres on the collapsed rail.
  double get leading => collapsedWidth / 2 - iconSize / 2 - listPadding;

  /// Fixed width reserved for a label at full expansion.
  double get contentWidth =>
      expandedWidth -
      listPadding * 2 -
      leading -
      iconSize -
      labelGap -
      trailingPadding;

  /// Height of a navigation or notification row.
  double get rowHeight => iconSize + rowVerticalPadding * 2;
}

double railLabelOpacity(double progress) {
  final p = progress.clamp(0.0, 1.0);
  return ((p - 0.28) / 0.72).clamp(0.0, 1.0);
}

/// Clips [child] to the part of its fixed [width] that fits at [progress].
///
/// The child is always laid out at [width], so text never reflows while the
/// rail slides. At rest collapsed ([progress] <= 0) the child is not mounted,
/// which keeps the slim rail free of hidden labels for accessibility and tests.
Widget railReveal({
  Key? key,
  required double progress,
  required double width,
  required double height,
  AlignmentGeometry alignment = Alignment.centerLeft,
  required Widget child,
}) {
  final p = progress.clamp(0.0, 1.0);
  if (p <= 0) {
    return SizedBox(key: key, width: 0, height: height);
  }
  return SizedBox(
    key: key,
    width: width * p,
    height: height,
    child: ClipRect(
      child: OverflowBox(
        alignment: alignment,
        minWidth: width,
        maxWidth: width,
        child: Opacity(opacity: railLabelOpacity(p), child: child),
      ),
    ),
  );
}

/// One destination in the rail. Its icon stays on the same centre line and at
/// the same size in both states; only the label area grows to the right.
class RailNavItem extends StatelessWidget {
  const RailNavItem({
    super.key,
    required this.anchorKey,
    required this.metrics,
    required this.progress,
    required this.label,
    required this.icon,
    required this.selected,
    required this.selectedFill,
    required this.selectedForeground,
    required this.foreground,
    required this.labelColor,
    required this.accent,
    required this.labelStyle,
    required this.selectedLabelStyle,
    required this.onTap,
    this.decorateIcon,
  });

  final GlobalKey anchorKey;
  final RailMetrics metrics;
  final double progress;
  final String label;
  final IconData icon;
  final bool selected;
  final Color selectedFill;
  final Color selectedForeground;
  final Color foreground;
  final Color labelColor;
  final Color accent;
  final TextStyle labelStyle;
  final TextStyle selectedLabelStyle;
  final VoidCallback onTap;
  final Widget Function(Widget icon)? decorateIcon;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final plainIcon = Icon(
      icon,
      size: metrics.iconSize,
      color: selected ? selectedForeground : foreground,
    );
    final iconWidget = decorateIcon?.call(plainIcon) ?? plainIcon;
    final textStyle = (selected ? selectedLabelStyle : labelStyle).copyWith(
      color: labelColor,
    );
    final item = Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? selectedFill : Colors.transparent,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        child: InkWell(
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          onTap: onTap,
          child: SizedBox(
            height: metrics.rowHeight,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                if (selected)
                  Positioned(
                    left: TabangSpace.xs,
                    top: (metrics.rowHeight - 20) / 2,
                    child: Opacity(
                      opacity: p,
                      child: Container(
                        width: 3,
                        height: 20,
                        decoration: BoxDecoration(
                          color: accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.only(left: metrics.leading),
                  child: Row(
                    children: [
                      iconWidget,
                      SizedBox(width: metrics.labelGap),
                      railReveal(
                        progress: p,
                        width: metrics.contentWidth,
                        height: metrics.iconSize,
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: textStyle,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    // The slim rail has no visible labels, so it keeps the hover/focus names.
    final content = p <= 0 ? Tooltip(message: label, child: item) : item;
    return KeyedSubtree(key: anchorKey, child: content);
  }
}

/// Identity card body shared by both rails. The avatar stays on the rail's
/// centre line and the card keeps the same height in both states.
class RailProfileBody extends StatelessWidget {
  const RailProfileBody({
    super.key,
    required this.metrics,
    required this.progress,
    required this.avatarSize,
    required this.avatar,
    required this.title,
    required this.subtitle,
    required this.titleStyle,
    required this.subtitleStyle,
  });

  final RailMetrics metrics;
  final double progress;
  final double avatarSize;
  final Widget avatar;
  final String title;
  final String subtitle;
  final TextStyle titleStyle;
  final TextStyle subtitleStyle;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final leading =
        metrics.collapsedWidth / 2 - avatarSize / 2 - RailMetrics.listPadding;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        leading,
        TabangSpace.sm,
        TabangSpace.sm,
        TabangSpace.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 38),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: avatarSize, height: avatarSize, child: avatar),
            if (p > 0) ...[
              const SizedBox(width: TabangSpace.sm),
              // The label area takes whatever width the card leaves, measured
              // here so the popup's own padding can never make it overflow.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) => railReveal(
                    progress: p,
                    width: constraints.maxWidth,
                    height: 38,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subtitleStyle,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
