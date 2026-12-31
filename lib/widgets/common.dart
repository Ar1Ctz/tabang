import 'package:flutter/material.dart';

import '../core/eligibility.dart';
import '../core/models.dart';
import '../theme.dart';
import 'illustrations.dart';
import 'layout.dart';
import 'photo.dart';

/// Small, reusable building blocks shared by both dashboards.
///
/// The previous build re-implemented a stat card, a status pill and a section
/// header in nearly every page with slightly different padding and colours.
/// These are the single versions.

/// Quiet context for a decision, distinct from warnings and errors.
class TabangNote extends StatelessWidget {
  const TabangNote({
    super.key,
    required this.icon,
    required this.message,
    this.title,
  });

  final IconData icon;
  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final ink = context.isDark
        ? const Color(0xFFE0E2E6)
        : const Color(0xFF41464D);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.isDark
            ? const Color(0xFF303236)
            : const Color(0xFFF0F1F3),
        borderRadius: BorderRadius.circular(TabangRadius.md),
        border: Border.all(color: ink.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.24 : 0.08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: ink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The TABANG mark used by every shell header.
///
/// One widget so the phone bar, the donor rail and the staff rail cannot drift
/// apart again. The artwork is transparent, so it is drawn directly on the
/// surface with no plate and no frame — the app headers no longer draw a white
/// circle in dark mode. Only surfaces that the red-and-blue mark would vanish
/// into, such as the crimson About & Help panel, pass [plate] for the white
/// circular backdrop.
class TabangLogo extends StatelessWidget {
  const TabangLogo({super.key, this.size = 44, this.plate = false});

  static const String asset = 'assets/branding/app_icon.png';

  /// Width and height of the mark.
  final double size;

  /// Draws a white circular plate behind the mark. The artwork is red and blue
  /// on transparency, so it disappears against a crimson panel and reads muddy
  /// on a dark surface; the plate keeps it legible in both.
  final bool plate;

  @override
  Widget build(BuildContext context) {
    final art = SizedBox(
      width: size,
      height: size,
      child: TabangPhoto(
        asset,
        semanticLabel: 'TABANG',
        creditLabel: 'TABANG logo',
        fallbackIcon: Icons.water_drop,
        fallbackIconSize: size * 0.7,
      ),
    );
    if (!plate) return art;
    // The source PNG is square, but the visible drop-and-hand mark only fills
    // about 89% of its height and 74% of its width, so a padded plate would
    // frame a mostly empty transparent square. Clip the artwork to a circle the
    // same size as the requested mark instead. The art is not scaled up past
    // 1.0: the mark's tall drop tip and the hand's right edge would be cut by
    // the circular clip, which read as a chipped logo on the dark surface.
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
      ),
      child: art,
    );
  }
}

/// Gap between the TABANG mark and its wordmark across the app lockup.
///
/// The login screen and both shell headers share it so the same header reads
/// identically on every entry point instead of drifting a couple of pixels.
const double kTabangWordmarkGap = 6;

/// Every snackbar in the app, so behaviour is uniform: it clears itself after
/// three seconds instead of four, and it can be swiped away in either
/// direction instead of only downward — a message that lingers under a thumb
/// is in the way.
class TabangSnackBar extends SnackBar {
  const TabangSnackBar({
    super.key,
    required super.content,
    super.action,
    super.duration = const Duration(seconds: 3),
    super.dismissDirection = DismissDirection.horizontal,
  });
}

/// Branded confirmation for actions that are hard to undo: signing out,
/// leaving a blood drive's chapter list, or closing the app from a phone.
///
/// Returns true only when the user picks [confirmLabel]; dismissing the dialog
/// counts as "no", so callers can always `if (!await confirmAction(...)) return;`.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => TabangDialog(
      title: title,
      icon: destructive ? Icons.warning_amber_rounded : null,
      maxWidth: 440,
      // Destructive confirmations read best with both choices together at the
      // trailing edge: Cancel then the filled action, as in every other dialog.
      actions: Align(
        alignment: Alignment.centerRight,
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(cancelLabel),
            ),
            FilledButton(
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: TabangColors.crimson,
                      foregroundColor: Colors.white,
                    )
                  : null,
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
      child: Text(
        message,
        style: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: dialogContext.textMuted,
        ),
      ),
    ),
  );
  return confirmed ?? false;
}

/// The TABANG dialog shell: rounded card, optional icon tile, bold title,
/// scrollable body and a pinned action area.
///
/// Used for every custom popup so headers, padding and corner radius match.
/// Plain [AlertDialog]s stay for simple confirmations; both share the same
/// theme surface, radius and title weight.
class TabangDialog extends StatelessWidget {
  const TabangDialog({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconBackground,
    this.iconColor,
    required this.child,
    required this.actions,
    this.maxWidth = 460,
    this.onClose,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconBackground;
  final Color? iconColor;
  final Widget child;
  final Widget actions;
  final double maxWidth;

  /// Optional close button in the top-right corner of the header. Dialogs
  /// that need every action-row pixel for two side-by-side buttons (such as
  /// the blood drive details) put their dismiss control here instead of
  /// spending a leading footer slot on "Close".
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(TabangRadius.lg);
    final accent = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Material(
          color: context.surface,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: context.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (icon != null) ...[
                        Container(
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color:
                                iconBackground ??
                                accent.withValues(
                                  alpha: context.isDark ? 0.2 : 0.1,
                                ),
                            borderRadius: BorderRadius.circular(
                              TabangRadius.sm,
                            ),
                          ),
                          child: Icon(
                            icon,
                            size: 22,
                            color: iconColor ?? accent,
                          ),
                        ),
                        const SizedBox(width: TabangSpace.md),
                      ],
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: icon != null ? 2 : 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: TextStyle(
                                  fontSize: 18.5,
                                  height: 1.25,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.2,
                                  color: context.textColor,
                                ),
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  subtitle!,
                                  style: TextStyle(
                                    fontSize: 14,
                                    height: 1.4,
                                    fontWeight: FontWeight.w500,
                                    color: context.textMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (onClose != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: IconButton(
                            tooltip: 'Close',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: context.textMuted,
                            ),
                            onPressed: onClose,
                          ),
                        ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
                    child: child,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: actions,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog action row that pushes [leading] buttons (Cancel, Close, Back) to
/// the left edge and [trailing] buttons (the primary action) to the right, so
/// the two groups never sit shoulder to shoulder.
///
/// On narrow phones the trailing group's buttons wrap onto extra lines at
/// the right edge while the leading button stays at the left edge, so the two
/// groups never crowd each other.
class TabangDialogActions extends StatelessWidget {
  const TabangDialogActions({
    super.key,
    this.leading = const <Widget>[],
    this.trailing = const <Widget>[],
    this.spacing = 14,
  });

  final List<Widget> leading;
  final List<Widget> trailing;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final leadWrap = Wrap(
      spacing: spacing,
      runSpacing: spacing,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: leading,
    );
    final trailWrap = Wrap(
      alignment: WrapAlignment.end,
      spacing: spacing,
      runSpacing: spacing,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: trailing,
    );
    if (leading.isEmpty) {
      return Align(alignment: Alignment.centerRight, child: trailWrap);
    }
    if (trailing.isEmpty) {
      return Align(alignment: Alignment.centerLeft, child: leadWrap);
    }
    // No LayoutBuilder here on purpose: AlertDialog sizes its content with
    // IntrinsicWidth, and a LayoutBuilder cannot report intrinsic dimensions.
    // The trailing group lives in an Expanded Wrap, so on narrow phones its
    // buttons wrap onto a second line at the right edge while the leading
    // button stays at the left edge, always clearly apart.
    return Row(
      children: [
        leadWrap,
        const SizedBox(width: TabangSpace.lg),
        Expanded(child: trailWrap),
      ],
    );
  }
}

/// A bordered surface used for every panel in the app.
///
/// When [onTap] is supplied the card behaves like a button: the pointer becomes
/// a hand, hovering warms the surface and border, and pressing adds a crimson
/// ripple. Previously the [InkWell] sat behind the opaque card decoration, so
/// clickable cards gave no feedback and looked inert.
/// Two-state layer chip used on the community map and the staff Operations
/// map. Donors are always red and requests are always orange, matching the
/// heat swatches they switch on: the selected chip fills solid with its layer
/// colour (and a check mark) so the active layer is obvious at a glance.
class HeatLayerToggle extends StatelessWidget {
  const HeatLayerToggle({
    super.key,
    required this.donor,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  /// True for the donor-density layer (red), false for requests (orange).
  final bool donor;
  final bool selected;
  final VoidCallback onTap;

  /// Compact chips sit inside the map legend on small screens.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final fill = donor
        ? (dark ? TabangColors.donorRedOnDark : TabangColors.donorRed)
        : (dark
              ? TabangColors.requestOrangeOnDark
              : TabangColors.requestOrange);
    final onFill = donor
        ? (dark ? TabangColors.donorRedInk : Colors.white)
        : (dark ? TabangColors.requestOrangeInk : Colors.white);
    final outline = donor
        ? TabangColors.donorRed.withValues(alpha: dark ? 0.55 : 0.4)
        : TabangColors.requestOrange.withValues(alpha: dark ? 0.6 : 0.45);
    final radius = BorderRadius.circular(TabangRadius.pill);
    final label = donor ? (compact ? 'Donors' : 'Donor density') : 'Requests';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? fill : context.surface,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? fill : outline,
            width: selected ? 1.5 : 1.2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 9 : 11,
              vertical: compact ? 4 : 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  Icon(
                    Icons.check_rounded,
                    size: compact ? 13 : 15,
                    color: onFill,
                  ),
                  const SizedBox(width: 2),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: compact ? 12 : 12.5,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    color: selected ? onFill : context.textColor,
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

class SurfaceCard extends StatefulWidget {
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(TabangSpace.lg),
    this.onTap,
    this.highlighted = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  State<SurfaceCard> createState() => _SurfaceCardState();
}

class _SurfaceCardState extends State<SurfaceCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(TabangRadius.md);
    final interactive = widget.onTap != null;
    final hovered = interactive && _hovered;
    final pressed = interactive && _pressed;

    // The card itself owns the hover/press wash, so it is visible above the
    // opaque surface; the InkWell below paints only the ripple.
    final background = pressed
        ? Color.alphaBlend(
            TabangColors.crimson.withValues(alpha: 0.06),
            context.surfaceAlt,
          )
        : hovered
        ? context.surfaceAlt
        : context.surface;
    final borderColor = widget.highlighted
        ? TabangColors.crimson
        : pressed
        ? TabangColors.crimson.withValues(alpha: 0.55)
        : hovered
        ? TabangColors.crimson.withValues(alpha: 0.35)
        : context.border;
    final borderWidth = widget.highlighted
        ? 1.6
        : (pressed || hovered)
        ? 1.2
        : 1.0;

    final content = Padding(padding: widget.padding, child: widget.child);
    final decoration = BoxDecoration(
      color: background,
      borderRadius: radius,
      border: Border.all(color: borderColor, width: borderWidth),
    );

    // Plain display cards never change colour, so they skip the implicit
    // animation controller entirely. Only tappable cards pay for hover and
    // press transitions.
    if (!interactive) {
      return DecoratedBox(decoration: decoration, child: content);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      decoration: decoration,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: widget.onTap,
          onHover: (value) {
            if (_hovered != value) setState(() => _hovered = value);
          },
          onHighlightChanged: (value) {
            if (_pressed != value) setState(() => _pressed = value);
          },
          hoverColor: Colors.transparent,
          focusColor: TabangColors.crimson.withValues(
            alpha: context.isDark ? 0.16 : 0.08,
          ),
          splashColor: TabangColors.crimson.withValues(
            alpha: context.isDark ? 0.16 : 0.08,
          ),
          highlightColor: Colors.transparent,
          mouseCursor: SystemMouseCursors.click,
          child: content,
        ),
      ),
    );
  }
}

/// Small contextual help affordance: a "?" that opens a short explanation.
///
/// Used beside settings sections and guide titles so help lives next to the
/// control it explains instead of being buried in a separate manual.
class HelpTip extends StatelessWidget {
  const HelpTip({
    super.key,
    required this.title,
    required this.message,
    this.size = 17,
  });

  final String title;
  final String message;
  final double size;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'What is this?',
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      icon: Icon(Icons.help_outline, size: size, color: context.textMuted),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialogContext) =>
            _HelpTipDialog(title: title, message: message),
      ),
    );
  }
}

/// Rich help dialog shown by every "?" [HelpTip].
///
/// Call sites pass plain strings with blank-line paragraphs, short section
/// headings ("Urgency", "Request states") and "Label — description" entries
/// ("Critical — …", "Available - …"). Headings and the entries under them are
/// laid out as separate bordered groups so related labels stay together; a
/// group without a heading (for example the unit status legend) still gets
/// its own box. Each entry label is drawn as the same colour-coded [StatusPill]
/// used on cards, so "Critical" reads as the red pill and "Awaiting
/// verification" as the amber pill. The description stays plain body text and
/// hairline dividers separate entries inside a group. Plain sentences keep
/// their complete text in one [Text] widget so search and existing
/// `textContaining` checks still match them.
class _HelpTipDialog extends StatelessWidget {
  const _HelpTipDialog({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final blocks = _parseHelpBlocks(message);
    final children = <Widget>[];
    var index = 0;
    while (index < blocks.length) {
      final block = blocks[index];
      if (block.kind == _HelpBlockKind.paragraph) {
        if (children.isNotEmpty) {
          children.add(const SizedBox(height: TabangSpace.md));
        }
        children.add(_buildParagraph(context, block));
        index++;
        continue;
      }
      // Collect one group: an optional heading plus every entry directly
      // under it, or a run of entries that has no heading at all.
      String? heading;
      if (block.kind == _HelpBlockKind.heading) {
        heading = block.text;
        index++;
      }
      final entries = <_HelpBlock>[];
      while (index < blocks.length &&
          blocks[index].kind == _HelpBlockKind.entry) {
        entries.add(blocks[index]);
        index++;
      }
      if (children.isNotEmpty) {
        children.add(const SizedBox(height: TabangSpace.md));
      }
      children.add(_buildGroup(context, heading, entries));
    }
    return TabangDialog(
      title: title,
      icon: Icons.help_outline_rounded,
      maxWidth: 540,
      actions: TabangDialogActions(
        trailing: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _buildParagraph(BuildContext context, _HelpBlock block) {
    return Text(
      block.text,
      style: TextStyle(
        fontSize: 13.8,
        height: 1.55,
        fontWeight: FontWeight.w500,
        color: context.textColor,
      ),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    String? heading,
    List<_HelpBlock> entries,
  ) {
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    final headerBg = dark ? const Color(0xFF3A1917) : TabangColors.crimsonSoft;
    return Container(
      key: ValueKey('helpTipGroup-${heading ?? 'entries'}'),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(TabangRadius.md),
        border: Border.all(color: context.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(
                  bottom: BorderSide(
                    color: dark ? Colors.transparent : context.border,
                  ),
                ),
              ),
              child: Text(
                heading,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: accent,
                ),
              ),
            ),
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: context.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusPill(
                    entries[i].label!,
                    tone: _helpEntryTone(entries[i].label!),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    entries[i].text,
                    style: TextStyle(
                      fontSize: 13.8,
                      height: 1.45,
                      fontWeight: FontWeight.w500,
                      color: context.textColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Semantic tone for a help entry pill, matching the pills cards already use:
/// "Critical" is red, "Urgent" and "Awaiting verification" are amber, "Open"
/// and "Routine" are blue, "Matched" is brand crimson, "Available" and
/// "Fulfilled" are green, and "Cancelled" is neutral.
Tone _helpEntryTone(String label) {
  final lower = label.toLowerCase();
  if (RegExp(r'cancel').hasMatch(lower)) return Tone.neutral;
  if (RegExp(r'critical|reject|expired').hasMatch(lower)) return Tone.danger;
  if (RegExp(r'urgent|await|quarantin|reserved|warning|hold').hasMatch(lower)) {
    return Tone.warning;
  }
  if (RegExp(r'\bmatched\b').hasMatch(lower)) return Tone.brand;
  if (RegExp(r'open|routine|info').hasMatch(lower)) return Tone.info;
  if (RegExp(r'available|fulfilled|verified|success').hasMatch(lower)) {
    return Tone.success;
  }
  return Tone.brand;
}

enum _HelpBlockKind { heading, entry, paragraph }

class _HelpBlock {
  const _HelpBlock.heading(this.text)
    : kind = _HelpBlockKind.heading,
      label = null;
  const _HelpBlock.entry(this.label, this.text) : kind = _HelpBlockKind.entry;
  const _HelpBlock.paragraph(this.text)
    : kind = _HelpBlockKind.paragraph,
      label = null;

  final _HelpBlockKind kind;
  final String? label;
  final String text;
}

/// Splits a help message into headings, label/description entries and
/// paragraphs. Blank lines separate blocks; a one-line block without ending
/// punctuation is a heading; a short "Label — text" / "Label - text" prefix
/// becomes a highlighted entry label.
List<_HelpBlock> _parseHelpBlocks(String message) {
  final blocks = <_HelpBlock>[];
  final entryPattern = RegExp(r'^([^—–-]{2,42}?)\s+[—–-]\s+(.+)$');
  for (final raw in message.split(RegExp(r'\n\s*\n'))) {
    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final entry = entryPattern.firstMatch(line);
      if (entry != null) {
        blocks.add(
          _HelpBlock.entry(entry.group(1)!.trim(), entry.group(2)!.trim()),
        );
        continue;
      }
      final words = line.split(RegExp(r'\s+'));
      final looksLikeHeading =
          words.length <= 4 &&
          line.length <= 38 &&
          !RegExp(r'[.!?:;,]$').hasMatch(line);
      blocks.add(
        looksLikeHeading
            ? _HelpBlock.heading(line)
            : _HelpBlock.paragraph(line),
      );
    }
  }
  return blocks;
}

/// One-line page toolbar: title on the left, actions on the right.
///
/// The tab bar and sidebar already name every page, so the previous two-line
/// title + grey description block was redundant: it pushed real content below
/// the fold and made every tab open with the same-looking heading. The
/// description is still available on hover and to screen readers.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.inlineActions = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Keeps small actions (a single help "?" button) beside the title on phones
  /// instead of dropping them onto their own row underneath.
  final bool inlineActions;

  @override
  Widget build(BuildContext context) {
    final titleText = Text(
      title,
      style: TextStyle(
        fontSize: 21,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        color: context.textColor,
      ),
    );

    final heading = subtitle == null
        ? titleText
        : Tooltip(
            message: subtitle!,
            waitDuration: const Duration(milliseconds: 400),
            child: Semantics(
              header: true,
              label: '$title. ${subtitle!}',
              child: ExcludeSemantics(child: titleText),
            ),
          );

    if (actions.isEmpty) return heading;

    final actionWrap = Wrap(
      spacing: TabangSpace.md,
      runSpacing: TabangSpace.md,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: actions,
    );

    // On phones a fixed-width action (the Discover search box, for example)
    // would otherwise squeeze the title into a few characters. Stack the
    // actions under the title instead of shrinking it.
    if (context.isPhone && !inlineActions) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading,
          const SizedBox(height: TabangSpace.md),
          actionWrap,
        ],
      );
    }

    return Row(
      children: [
        Expanded(child: heading),
        const SizedBox(width: TabangSpace.lg),
        actionWrap,
      ],
    );
  }
}

/// Section label above a group of cards.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final title = Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        color: context.textColor,
      ),
    );
    // Wrap rather than Row: at larger text sizes a long trailing note (e.g.
    // "13 of 13 unit records") needs to drop under the title instead of
    // overflowing the row or squeezing the title into an ellipsis.
    return Padding(
      padding: const EdgeInsets.only(bottom: TabangSpace.md),
      child: trailing == null
          ? title
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: TabangSpace.sm,
              runSpacing: 4,
              children: [title, trailing!],
            ),
    );
  }
}

/// The label describes which rows the master checkbox actually affects.
class SelectionToggle extends StatelessWidget {
  const SelectionToggle({
    super.key,
    required this.checkboxKey,
    required this.label,
    required this.value,
    required this.onToggle,
  });

  final Key checkboxKey;
  final String label;
  final bool? value;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Checkbox(
            key: checkboxKey,
            value: value,
            tristate: true,
            onChanged: (_) => onToggle(),
            visualDensity: VisualDensity.compact,
          ),
          Flexible(
            child: GestureDetector(
              onTap: onToggle,
              excludeFromSemantics: true,
              child: Text(label, style: Theme.of(context).textTheme.labelLarge),
            ),
          ),
        ],
      ),
    );
  }
}

/// Semantic tone for pills and badges.
enum Tone { neutral, success, warning, danger, info, brand }

/// Foreground for a [Tone]. [onLight] keeps the light-theme values when the
/// pill paints its own white [`onImage`] chip, even if the app is in dark mode.
Color _toneFg(BuildContext context, Tone tone, {bool onLight = false}) {
  final dark = context.isDark && !onLight;
  switch (tone) {
    case Tone.success:
      return dark ? TabangColors.successOnDark : TabangColors.success;
    case Tone.warning:
      return dark ? TabangColors.warningOnDark : TabangColors.warning;
    case Tone.danger:
      return dark ? TabangColors.dangerOnDark : TabangColors.danger;
    case Tone.info:
      return dark ? TabangColors.infoOnDark : TabangColors.info;
    case Tone.brand:
      return dark ? TabangColors.brandOnDark : TabangColors.crimson;
    case Tone.neutral:
      return context.textMuted;
  }
}

Color _toneBg(BuildContext context, Tone tone) {
  switch (tone) {
    case Tone.success:
      return context.successBg;
    case Tone.warning:
      return context.warningBg;
    case Tone.danger:
      return context.dangerBg;
    case Tone.info:
      return context.infoBg;
    case Tone.brand:
      return context.isDark
          ? const Color(0xFF3A1917)
          : TabangColors.crimsonSoft;
    case Tone.neutral:
      return context.surfaceAlt;
  }
}

/// Compact status chip.
class StatusPill extends StatelessWidget {
  const StatusPill(
    this.label, {
    super.key,
    this.tone = Tone.neutral,
    this.icon,
    this.trailingIcon,
    this.dense = false,
    this.onImage = false,
    this.compact = false,
  });

  final String label;
  final Tone tone;
  final IconData? icon;

  /// Optional glyph after the label, e.g. a close mark on a removable chip.
  final IconData? trailingIcon;
  final bool dense;

  /// Paints a near-opaque light chip instead of the themed soft tint, so the
  /// label keeps its contrast over a photograph.
  final bool onImage;

  /// Keeps the type small enough for a fixed slot (the balance column beside a
  /// bar chart): the label stays whole by scaling down, never by an ellipsis.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fg = onImage
        ? (tone == Tone.neutral
              ? TabangColors.crimsonDark
              : _toneFg(context, tone, onLight: true))
        : _toneFg(context, tone);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 8 : 11,
        vertical: dense ? 3.5 : 5,
      ),
      decoration: BoxDecoration(
        color: onImage
            ? Colors.white.withValues(alpha: 0.94)
            : _toneBg(context, tone),
        borderRadius: BorderRadius.circular(TabangRadius.pill),
      ),
      child: _pillRow(fg),
    );
  }

  Widget _pillRow(Color fg) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: dense ? 12 : 14, color: fg),
          const SizedBox(width: 4),
        ],
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: dense ? 11 : 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
              height: 1.2,
              color: fg,
            ),
          ),
        ),
        if (trailingIcon != null) ...[
          const SizedBox(width: 4),
          Icon(trailingIcon, size: dense ? 12 : 14, color: fg),
        ],
      ],
    );
    if (!compact) return row;
    return FittedBox(fit: BoxFit.scaleDown, child: row);
  }
}

/// A compact, filled count marker for panel headers.
///
/// Counts are numbers, not statuses, so this deliberately uses the solid brand
/// fill instead of [StatusPill]'s soft tint: the tinted version blended into the
/// dark map panel and read as an unlabelled notification dot. The zero state
/// falls back to the quiet surface colour so an empty queue does not look like
/// an alert.
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key, this.semanticLabel});

  final int count;

  /// Spoken description, such as "14 available donors".
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final empty = count == 0;
    final dark = context.isDark;
    final background = empty
        ? context.surfaceAlt
        : (dark ? TabangColors.brandOnDark : TabangColors.crimson);
    final foreground = empty
        ? context.textMuted
        : (dark ? const Color(0xFF56100B) : Colors.white);
    return Semantics(
      label: semanticLabel ?? '$count',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 22),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(TabangRadius.pill),
          border: empty ? Border.all(color: context.border) : null,
        ),
        child: Text(
          count > 99 ? '99+' : '$count',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
            height: 1.1,
            color: foreground,
          ),
        ),
      ),
    );
  }
}

/// Blood type rendered as a compact token.
class BloodTypeChip extends StatelessWidget {
  const BloodTypeChip(this.type, {super.key, this.size = 34});

  final BloodType type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dimension =
        size *
        MediaQuery.textScalerOf(context).scale(size * 0.36) /
        (size * 0.36);
    return Container(
      width: dimension,
      height: dimension,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.isDark
            ? const Color(0xFF3A1917)
            : TabangColors.crimsonSoft,
        borderRadius: BorderRadius.circular(TabangRadius.xs),
      ),
      child: Text(
        type.label,
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w800,
          // The chip's own background is maroon in dark mode; the brand
          // crimson text nearly vanished into it.
          color: context.isDark
              ? TabangColors.brandOnDark
              : TabangColors.crimson,
        ),
      ),
    );
  }
}

/// A single metric with label and optional delta/sub-label.
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.tone = Tone.brand,
    this.footnote,
  });

  final String label;
  final String value;
  final IconData? icon;
  final Tone tone;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final fg = _toneFg(context, tone);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: _toneBg(context, tone),
                    borderRadius: BorderRadius.circular(TabangRadius.xs),
                  ),
                  child: Icon(icon, size: 14, color: fg),
                ),
                const SizedBox(width: TabangSpace.sm),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.md),
          Text(
            value,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              color: context.textColor,
            ),
          ),
          if (footnote != null) ...[
            const SizedBox(height: 2),
            Text(
              footnote!,
              style: TextStyle(fontSize: 11.5, color: context.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Empty-state block.
///
/// Prefer [art] for full illustrations; [icon] remains for compact, dense
/// surfaces such as admin tables. The artwork is drawn from theme colours so
/// it blends into the surrounding card in both light and dark mode.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.icon,
    this.art,
    required this.title,
    this.message,
    this.action,
  }) : assert(icon != null || art != null, 'Provide an icon or art.');

  final IconData? icon;
  final TabangArt? art;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // In a short pane (the donor list on a phone, a split chat column)
        // the full-size illustration overflows. Shrink it and let the whole
        // block scroll instead of pushing striped error bars.
        final boundedHeight = constraints.hasBoundedHeight;
        final compact = boundedHeight && constraints.maxHeight < 340;
        final padding = compact ? TabangSpace.lg : TabangSpace.xxxl;

        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: boundedHeight ? constraints.maxHeight : 0,
            ),
            child: Center(
              child: Container(
                margin: EdgeInsets.all(compact ? 0 : TabangSpace.md),
                padding: EdgeInsets.all(padding),
                constraints: const BoxConstraints(maxWidth: 560),
                decoration: BoxDecoration(
                  gradient: TabangGradients.empty(context),
                  borderRadius: BorderRadius.circular(TabangRadius.lg),
                  border: Border.all(
                    color: context.border.withValues(alpha: 0.55),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (art != null)
                      TabangIllustration(art!, size: compact ? 96 : 132)
                    else
                      Container(
                        width: compact ? 56 : 72,
                        height: compact ? 56 : 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              TabangColors.crimson.withValues(
                                alpha: context.isDark ? 0.22 : 0.12,
                              ),
                              TabangColors.crimson.withValues(alpha: 0),
                            ],
                          ),
                        ),
                        child: Icon(
                          icon,
                          size: compact ? 26 : 34,
                          color: context.textMuted,
                        ),
                      ),
                    const SizedBox(height: TabangSpace.md),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    if (message != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.textMuted,
                        ),
                      ),
                    ],
                    if (action != null) ...[
                      const SizedBox(height: TabangSpace.lg),
                      action!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Horizontal proportional bar used in analytics panels.
class ProportionBar extends StatelessWidget {
  const ProportionBar({
    super.key,
    required this.value,
    required this.max,
    this.color = TabangColors.crimson,
    this.height = 8,
    this.trackColor,
  });

  final double value;
  final double max;
  final Color color;
  final double height;
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final fraction = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(TabangRadius.pill),
      child: Stack(
        children: [
          Container(height: height, color: trackColor ?? context.surfaceAlt),
          FractionallySizedBox(
            widthFactor: fraction,
            child: Container(
              height: height,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(TabangRadius.pill),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Maps an eligibility result to a display tone.
Tone toneForEligibility(EligibilityResult result) {
  if (result.isEligible) return Tone.success;
  if (result.blocker == EligibilityBlocker.cooldown) return Tone.warning;
  // A staff limit is a deliberate decision, not a failure state.
  if (result.blocker == EligibilityBlocker.restricted) return Tone.neutral;
  return Tone.danger;
}

/// Maps an account status to a display tone.
Tone toneForAccount(AccountStatus status) {
  switch (status) {
    case AccountStatus.verified:
      return Tone.success;
    case AccountStatus.unverified:
      return Tone.info;
    case AccountStatus.warned:
      return Tone.warning;
    case AccountStatus.suspended:
      return Tone.danger;
  }
}

/// Maps request urgency to a display tone.
Tone toneForUrgency(RequestUrgency urgency) {
  switch (urgency) {
    case RequestUrgency.critical:
      return Tone.danger;
    case RequestUrgency.urgent:
      return Tone.warning;
    case RequestUrgency.routine:
      return Tone.info;
  }
}

/// Maps a request status to a display tone.
Tone toneForRequest(RequestStatus status) {
  switch (status) {
    case RequestStatus.pendingReview:
      return Tone.warning;
    case RequestStatus.open:
      return Tone.info;
    case RequestStatus.matched:
      return Tone.brand;
    case RequestStatus.fulfilled:
      return Tone.success;
    case RequestStatus.rejected:
      return Tone.danger;
    case RequestStatus.cancelled:
      return Tone.neutral;
  }
}

/// Maps unit status to a display tone.
Tone toneForUnit(UnitStatus status) {
  switch (status) {
    case UnitStatus.available:
      return Tone.success;
    case UnitStatus.reserved:
      return Tone.info;
    case UnitStatus.quarantined:
      return Tone.warning;
    case UnitStatus.dispatched:
      return Tone.neutral;
    case UnitStatus.expired:
      return Tone.danger;
  }
}

/// Formats a date as `12 Oct 2026`.
String formatDate(DateTime date) {
  const months = [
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
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

/// Formats a date and time as `12 Oct 2026 · 09:30`.
String formatDateTime(DateTime date) {
  final h = date.hour.toString().padLeft(2, '0');
  final m = date.minute.toString().padLeft(2, '0');
  return '${formatDate(date)} · $h:$m';
}

/// `12 Oct 2026 · 5 days ago` - a calendar date plus how long ago it was.
///
/// Used where the age of a record matters as much as the date itself (when a
/// unit was collected, when an account registered). Unlike [formatRelative] it
/// keeps counting past a month, so an old record still reads as an age instead
/// of repeating the date: days, then weeks, then months.
String formatDateWithAge(DateTime date, {DateTime? now}) {
  final delta = (now ?? DateTime.now()).difference(date);
  final days = delta.inDays;
  final String age;
  if (delta.inMinutes < 1) {
    age = 'just now';
  } else if (delta.inMinutes < 60) {
    age = '${delta.inMinutes} min ago';
  } else if (delta.inHours < 24) {
    age = '${delta.inHours}h ago';
  } else if (days < 14) {
    age = '$days ${days == 1 ? 'day' : 'days'} ago';
  } else if (days < 60) {
    final weeks = days ~/ 7;
    age = '$weeks ${weeks == 1 ? 'week' : 'weeks'} ago';
  } else {
    final months = days ~/ 30;
    age = '$months ${months == 1 ? 'month' : 'months'} ago';
  }
  return '${formatDate(date)} · $age';
}

/// Relative time such as `3h ago`, `2d ago`.
String formatRelative(DateTime date, {DateTime? now}) {
  final delta = (now ?? DateTime.now()).difference(date);
  if (delta.inMinutes < 1) return 'just now';
  if (delta.inMinutes < 60) return '${delta.inMinutes}m ago';
  if (delta.inHours < 24) return '${delta.inHours}h ago';
  if (delta.inDays < 30) return '${delta.inDays}d ago';
  return formatDate(date);
}
