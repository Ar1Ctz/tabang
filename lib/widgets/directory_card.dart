import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme.dart';
import 'card_actions.dart';
import 'common.dart';
import 'photo.dart';

/// Shared geometry: identity, a separate status line and a full-width footer.
class DirectoryCard extends StatelessWidget {
  const DirectoryCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.photoAsset,
    required this.credit,
    required this.bloodType,
    required this.status,
    this.secondary,
    this.trailing,
    this.facts,
    required this.actions,
    this.onTap,
    this.onTapHint,
    this.highlighted = false,
  });
  final String title, subtitle, credit;
  final String? photoAsset, onTapHint;
  final BloodType? bloodType;
  final Widget status;
  final Widget? secondary, trailing, facts;
  final List<Widget> actions;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final card = SurfaceCard(
      padding: const EdgeInsets.all(TabangSpace.md),
      onTap: onTap,
      highlighted: highlighted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox.square(
                  dimension: 42,
                  child: TabangPhoto(
                    photoAsset,
                    semanticLabel: '$title illustration',
                    creditLabel: credit,
                    fallbackIcon: Icons.person_outline,
                    fallbackIconSize: 20,
                  ),
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 13, color: context.textMuted),
                    ),
                  ],
                ),
              ),
              if (bloodType != null) ...[
                const SizedBox(width: TabangSpace.sm),
                BloodTypeChip(bloodType!, size: 30),
              ],
              if (trailing != null) ...[
                const SizedBox(width: TabangSpace.sm),
                trailing!,
              ],
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: status),
              if (secondary != null) ...[
                const SizedBox(width: TabangSpace.sm),
                Flexible(flex: 2, child: secondary!),
              ],
            ],
          ),
          if (facts != null) ...[
            const SizedBox(height: TabangSpace.sm),
            facts!,
          ],
          if (actions.isNotEmpty) ...[
            Divider(height: 22, color: context.border),
            SpacedCardActions(children: actions),
          ],
        ],
      ),
    );
    if (onTapHint == null || onTap == null) return card;
    return Tooltip(message: onTapHint!, child: card);
  }
}
