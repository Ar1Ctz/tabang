import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'common.dart';

/// Colour that stays legible on both themes.
Color warningInk(BuildContext context) =>
    context.isDark ? TabangColors.warningOnDark : TabangColors.warning;

/// The consequences of an active warning, shared by the reminder and Settings.
///
/// Keeping the wording in one place means the sign-in popup, profile banner and
/// settings history all explain the same ladder instead of drifting apart.
const List<String> warningConsequences = [
  'Every warning is saved on your account and visible to chapter staff.',
  'Three active warnings suspend the account automatically.',
  'While suspended you cannot sign in, request blood, or appear in the donor '
      'directory until staff reinstate the account.',
];

/// What the account holder should do after a warning.
const List<String> warningNextSteps = [
  'Read the staff message carefully and stop the behaviour it describes.',
  'Reply to the chapter in Messages if you need to explain or correct a '
      'detail.',
  'Open About & Help to review the community and donation rules.',
  'Cancel or reschedule a booked slot as early as possible instead of not '
      'showing up.',
];

/// Three-segment meter showing how many of the three warnings are in use.
///
/// A filled bar reads as "used" at a glance without the red-alert styling that
/// made the old notice feel like a penalty screen.
class WarningMeter extends StatelessWidget {
  const WarningMeter({super.key, required this.count, this.height = 6});

  final int count;
  final double height;

  @override
  Widget build(BuildContext context) {
    final used = count.clamp(0, 3);
    final ink = warningInk(context);
    return Semantics(
      label: '$used of 3 warnings used',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < 3; i++)
              Expanded(
                child: Container(
                  height: height,
                  margin: EdgeInsets.only(right: i == 2 ? 0 : 4),
                  decoration: BoxDecoration(
                    color: i < used
                        ? ink
                        : ink.withValues(alpha: context.isDark ? 0.24 : 0.16),
                    borderRadius: BorderRadius.circular(TabangRadius.pill),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact banner on the signed-in user's own profile.
///
/// Organised as a calm summary: a plain-language heading, a three-step meter,
/// and the latest staff message in its own quiet card. The full ladder and next
/// steps live in Account standing below, so the banner never dumps a wall of
/// warnings on the profile.
class AccountWarningNotice extends StatelessWidget {
  const AccountWarningNotice({
    super.key,
    required this.user,
    required this.warnings,
  });

  final AppUser user;
  final List<AccountWarning> warnings;

  @override
  Widget build(BuildContext context) {
    final latest = warnings.isEmpty ? null : warnings.first;
    final used = user.warningCount.clamp(0, 3);
    final ink = warningInk(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(TabangSpace.lg),
      decoration: BoxDecoration(
        color: context.warningBg,
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        border: Border.all(color: ink.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.surface.withValues(alpha: 0.7),
                  shape: BoxShape.circle,
                  border: Border.all(color: ink.withValues(alpha: 0.22)),
                ),
                child: Icon(Icons.campaign_outlined, size: 19, color: ink),
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Text(
                  used == 1
                      ? '1 of 3 warnings used on your account'
                      : '$used of 3 warnings used on your account',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                    color: context.textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.md),
          WarningMeter(count: used),
          const SizedBox(height: 7),
          Text(
            'Three active warnings suspend the account until staff reinstate '
            'it. Nothing changes today.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: context.textMuted,
            ),
          ),
          if (latest != null) ...[
            const SizedBox(height: TabangSpace.md),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.surface.withValues(
                  alpha: context.isDark ? 1 : 0.78,
                ),
                borderRadius: BorderRadius.circular(TabangRadius.sm),
                border: Border.all(
                  color: ink.withValues(alpha: context.isDark ? 0.25 : 0.14),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Latest message from ${latest.issuedByAlias}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    latest.message,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: context.textColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: TabangSpace.sm),
          Text(
            'Next steps and full history are in Account standing below.',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: context.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// One warning record with its level, issuer, date and exact staff message.
class AccountWarningTile extends StatelessWidget {
  const AccountWarningTile({super.key, required this.warning});

  final AccountWarning warning;

  @override
  Widget build(BuildContext context) {
    final ink = warningInk(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: TabangSpace.sm),
      padding: const EdgeInsets.all(TabangSpace.md),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: context.warningBg,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(color: ink.withValues(alpha: 0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(
                'Warning ${warning.level} of 3',
                tone: Tone.warning,
                dense: true,
                icon: Icons.flag_outlined,
              ),
              if (warning.isUnacknowledged)
                const StatusPill('New', tone: Tone.info, dense: true),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            warning.message,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${warning.issuedByAlias} · ${formatDateTime(warning.issuedAt)}',
            style: TextStyle(fontSize: 11.5, color: context.textMuted),
          ),
        ],
      ),
    );
  }
}

/// Bulleted explanation used by Settings and the reminder dialog.
class WarningGuidance extends StatelessWidget {
  const WarningGuidance({
    super.key,
    required this.title,
    required this.lines,
    this.icon = Icons.info_outline,
  });

  final String title;
  final List<String> lines;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 5),
        for (final line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 14, color: warningInk(context)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    line,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: context.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Sign-in reminder for any warnings the user has not confirmed yet.
///
/// The dialog is organised so it informs rather than alarms: a friendly
/// heading, the staff message in its own card, a three-step meter showing how
/// much room is left, and the longer explanations tucked into expandable
/// sections (collapsed by default) so the depth is optional. Closing it marks
/// those warnings as confirmed; the history stays in Profile and Settings.
Future<void> showSignInWarningReminder(
  BuildContext context, {
  required AppUser user,
}) async {
  final repo = TabangRepository.instance;
  final warnings = repo.unacknowledgedWarningsFor(user.id);
  if (warnings.isEmpty) return;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => _WarningReminderDialog(
      warningCount: user.warningCount,
      warnings: warnings,
      onAcknowledge: () {
        repo.acknowledgeWarnings(user.id);
        Navigator.pop(dialogContext);
      },
    ),
  );
}

class _WarningReminderDialog extends StatelessWidget {
  const _WarningReminderDialog({
    required this.warningCount,
    required this.warnings,
    required this.onAcknowledge,
  });

  final int warningCount;
  final List<AccountWarning> warnings;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final ink = warningInk(context);
    return Dialog(
      backgroundColor: context.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        side: BorderSide(color: context.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: context.warningBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: ink.withValues(alpha: 0.25)),
                    ),
                    child: Icon(Icons.campaign_outlined, size: 22, color: ink),
                  ),
                  const SizedBox(width: TabangSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'A note from chapter staff',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                            color: context.textColor,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'We reviewed your recent activity and left the '
                          'message below. Your account keeps working as normal '
                          'for now.',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: context.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final warning in warnings)
                      AccountWarningTile(warning: warning),
                    const SizedBox(height: 4),
                    _StandingSummary(count: warningCount),
                    const SizedBox(height: 12),
                    const _CalmExpander(
                      icon: Icons.check_circle_outline,
                      title: 'What should I do now?',
                      lines: warningNextSteps,
                    ),
                    const SizedBox(height: 8),
                    const _CalmExpander(
                      icon: Icons.shield_outlined,
                      title: 'What do warnings mean for my account?',
                      lines: warningConsequences,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: context.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: FilledButton.icon(
                key: const ValueKey('warningReminderAcknowledge'),
                onPressed: onAcknowledge,
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('I understand'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Calm three-step summary shown inside the sign-in reminder.
class _StandingSummary extends StatelessWidget {
  const _StandingSummary({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final used = count.clamp(0, 3);
    final ink = warningInk(context);
    final left = 3 - used;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.warningBg,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(color: ink.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$used of 3 warnings used',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
              ),
              Text(
                left == 1
                    ? '1 before a suspension'
                    : '$left before a suspension',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: context.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          WarningMeter(count: used),
          const SizedBox(height: 8),
          Text(
            'Three active warnings suspend the account until chapter staff '
            'reinstate it. Warnings are removed once staff see the issue is '
            'resolved.',
            style: TextStyle(
              fontSize: 12,
              height: 1.45,
              color: context.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsed-by-default explanation row: the short heading is always visible,
/// the bullet list opens only when the reader wants the depth.
class _CalmExpander extends StatelessWidget {
  const _CalmExpander({
    required this.icon,
    required this.title,
    required this.lines,
  });

  final IconData icon;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final ink = warningInk(context);
    return Container(
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(color: context.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          shape: const Border(),
          collapsedShape: const Border(),
          iconColor: ink,
          collapsedIconColor: context.textMuted,
          leading: Icon(icon, size: 18, color: ink),
          title: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: context.textColor,
            ),
          ),
          children: [
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: 0.7),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: context.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
