import 'package:flutter/material.dart';

import '../../core/eligibility.dart';
import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/animated_background.dart';
import '../../widgets/common.dart';
import '../../widgets/donor_registration_dialog.dart';
import '../../widgets/layout.dart';
import '../../widgets/photo.dart';

/// A dedicated home for the donor role.
///
/// Donors are also community members, so this page deliberately keeps blood
/// requests and messages one tap away. The previous navigation merged donors
/// into the recipient experience and lost the "donor tab" the checklist asks
/// for; this surface separates donor status without locking donors out of the
/// request side of the app.
class DonorHubPage extends StatefulWidget {
  const DonorHubPage({
    super.key,
    required this.user,
    this.onOpenRequests,
    this.onOpenMessages,
  });

  final AppUser user;
  final VoidCallback? onOpenRequests;
  final VoidCallback? onOpenMessages;

  @override
  State<DonorHubPage> createState() => _DonorHubPageState();
}

class _DonorHubPageState extends State<DonorHubPage> {
  final TabangRepository _repo = TabangRepository.instance;

  /// Eligibility is component-specific (whole blood/RBC 84 days, platelets
  /// 14 days, plasma 28 days). The donor can select several components at once
  /// and see each interval side by side; packed RBC is selected first because
  /// it is the most common donation.
  final Set<BloodComponent> _eligibilityComponents = {BloodComponent.packedRbc};

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _registerAsDonor() async {
    final submitted = await showDonorRegistrationDialog(context, widget.user);
    if (!mounted || !submitted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Registration submitted'),
        content: Text(
          'Chapter staff now sees your form. Bring your ID: the interview, '
          'physical examination, blood typing and screening happen at the '
          'chapter. Until staff verifies you, your profile stays out of the '
          'donor directory — you can still request blood or message donors as '
          'a community member, and you can find the donor registration guide '
          'in Donor Hub at any time.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.55,
            color: context.textMuted,
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _repo.userById(widget.user.id) ?? widget.user;
    if (user.role == UserRole.donor) return _buildDonor(context, user);
    return _buildJoin(context, user);
  }

  Widget _buildJoin(BuildContext context, AppUser user) {
    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PageHeader(
            title: 'Donor hub',
            subtitle:
                'Give blood on your own terms. Your nickname stays public.',
          ),
          const SizedBox(height: TabangSpace.lg),
          ..._instructionSections(
            context,
            activeDonor: false,
            onRegister: _registerAsDonor,
          ),
        ],
      ),
    );
  }

  Future<void> _openInstructions(AppUser user) =>
      _openDonorInstructions(context, user);

  /// What stands between the applicant and a verified donor card.
  Widget _buildVerificationCard(
    BuildContext context,
    AppUser user,
    DonorApplication? application,
  ) {
    final status = application?.status ?? DonorApplicationStatus.pending;
    final tone = switch (status) {
      DonorApplicationStatus.verified => Tone.success,
      DonorApplicationStatus.rejected => Tone.danger,
      DonorApplicationStatus.documentsRequested => Tone.info,
      DonorApplicationStatus.pending => Tone.warning,
    };
    final documents = application?.requestedDocuments ?? const <String>[];

    return SurfaceCard(
      highlighted: status == DonorApplicationStatus.documentsRequested,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.verified_user_outlined,
                size: 18,
                color: TabangColors.crimson,
              ),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Text(
                  'Donor verification',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: context.textColor,
                  ),
                ),
              ),
              StatusPill(status.label, tone: tone, dense: true),
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          Text(
            application == null
                ? 'No registration form is on file yet. Fill it up so chapter '
                      'staff can review your details before your first donation.'
                : 'Form ${application.id} submitted '
                      '${formatRelative(application.submittedAt)}. Chapter staff '
                      'verify your blood card in person. Your profile joins the '
                      'directory only after that.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: context.textMuted,
            ),
          ),
          if (application != null) ...[
            const SizedBox(height: TabangSpace.md),
            Wrap(
              spacing: TabangSpace.sm,
              runSpacing: 6,
              children: [
                StatusPill(
                  application.hasExistingCard
                      ? 'Has a PRC donor card'
                      : 'Needs a new donor card',
                  tone: application.hasExistingCard
                      ? Tone.success
                      : Tone.neutral,
                  dense: true,
                ),
                if (application.cardNumber != null)
                  StatusPill(
                    'Card ${application.cardNumber}',
                    tone: Tone.info,
                    dense: true,
                  ),
                if (application.preferredVisit != null)
                  StatusPill(
                    'Visiting ${formatDate(application.preferredVisit!)}',
                    tone: Tone.brand,
                    dense: true,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'The medical interview, examination, blood typing and screening '
              'are done by chapter staff on the day you visit — nothing '
              'medical is answered in the app.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: context.textMuted,
              ),
            ),
          ],
          if (documents.isNotEmpty) ...[
            const SizedBox(height: TabangSpace.md),
            Text(
              'Requested through chapter staff',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
            const SizedBox(height: 6),
            for (final document in documents)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.pending_actions_outlined,
                      size: 16,
                      color: TabangColors.warning,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        document,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    Text(
                      'To present',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (application?.staffNote != null) ...[
            const SizedBox(height: TabangSpace.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(TabangSpace.md),
              decoration: BoxDecoration(
                color: context.surfaceAlt,
                borderRadius: BorderRadius.circular(TabangRadius.sm),
              ),
              child: Text(
                'Chapter note: ${application!.staffNote}',
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: context.textColor,
                ),
              ),
            ),
          ],
          const SizedBox(height: TabangSpace.md),
          SizedBox(
            width: double.infinity,
            child: application == null
                ? FilledButton.icon(
                    onPressed: _registerAsDonor,
                    icon: const Icon(Icons.how_to_reg_outlined, size: 17),
                    label: const Text('Start donor registration'),
                  )
                : OutlinedButton.icon(
                    onPressed: _registerAsDonor,
                    icon: const Icon(Icons.refresh_outlined, size: 17),
                    label: const Text('Update my registration'),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDonor(BuildContext context, AppUser user) {
    final eligibility = EligibilityEngine.evaluate(user);

    final application = _repo.donorApplicationFor(user.id);
    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PageHeader(
            title: 'Donor hub',
            subtitle: 'Your availability, impact and next donation window.',
            inlineActions: true,
            actions: [
              if (widget.onOpenRequests != null)
                OutlinedButton.icon(
                  onPressed: widget.onOpenRequests,
                  icon: const Icon(Icons.assignment_outlined, size: 17),
                  label: const Text('Requests'),
                ),
            ],
          ),
          const SizedBox(height: TabangSpace.lg),
          if (!user.bloodCardVerified) ...[
            _buildVerificationCard(context, user, application),
            const SizedBox(height: TabangSpace.lg),
          ],
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(TabangSpace.lg),
            decoration: BoxDecoration(
              gradient: TabangGradients.donorHero,
              borderRadius: BorderRadius.circular(TabangRadius.lg),
              border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.11),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 700;
                final identity = Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: ClipOval(
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: TabangPhoto(
                            user.photoAsset,
                            semanticLabel: '${user.alias} profile illustration',
                            creditLabel: user.alias,
                            fallbackIcon: Icons.person_outline,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            user.alias,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${user.barangay} · ${user.bloodType?.label ?? "—"}',
                            style: TextStyle(
                              fontSize: 13.5,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: compact ? constraints.maxWidth * .35 : 160,
                      ),
                      child: StatusPill(
                        user.bloodCardVerified
                            ? (eligibility.isEligible
                                  ? 'Eligible'
                                  : eligibility.blocker.label)
                            : 'Pending verification',
                        tone: !user.bloodCardVerified
                            ? Tone.warning
                            : eligibility.isEligible
                            ? Tone.success
                            : Tone.warning,
                        onImage: true,
                      ),
                    ),
                  ],
                );
                final stats = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _HeroStat(
                        value: '${user.totalDonations}',
                        label: 'Donations',
                      ),
                    ),
                    Expanded(
                      child: Tooltip(
                        message: 'Estimate only. Each donation may help up to three people.',
                        child: _HeroStat(
                          value: '${(user.totalDonations * 3).clamp(0, 999)}',
                          label: 'Potential reach',
                        ),
                      ),
                    ),
                  ],
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (compact) ...[
                      identity,
                      const Divider(height: 28, color: Colors.white24),
                      stats,
                    ] else
                      Row(
                        children: [
                          Expanded(child: identity),
                          const SizedBox(width: 20),
                          SizedBox(width: 300, child: stats),
                        ],
                      ),
                    PhotoCredit(
                      user.photoAsset,
                      label: user.alias,
                      onImage: true,
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: TabangSpace.lg),
          _InstructionsEntryCard(onTap: () => _openInstructions(user)),
          const SizedBox(height: TabangSpace.lg),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final availability = _buildAvailability(context, user);
              final next = _buildNextWindow(context, user, eligibility);
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: availability),
                    const SizedBox(width: TabangSpace.lg),
                    Expanded(child: next),
                  ],
                );
              }
              return Column(
                children: [
                  availability,
                  const SizedBox(height: TabangSpace.lg),
                  next,
                ],
              );
            },
          ),
          const SizedBox(height: TabangSpace.lg),
          _buildEligibilityCard(context, user),
          const SizedBox(height: TabangSpace.lg),
          _buildHistory(context, user),
        ],
      ),
    );
  }

  Widget _buildEligibilityCard(BuildContext context, AppUser user) {
    final results = <BloodComponent, EligibilityResult>{
      for (final component in BloodComponent.values)
        component: EligibilityEngine.evaluate(user, component: component),
    };
    final allowed = user.allowedComponents;
    bool offered(BloodComponent component) =>
        allowed == null || allowed.contains(component);
    // A staff limit removes those types from the comparison: a donor can never
    // tick a type the chapter has closed. Keep at least one selection so the
    // card still has something to show.
    final selected = _eligibilityComponents.where(offered).toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    if (selected.isEmpty) {
      selected.add(
        allowed != null && allowed.isNotEmpty
            ? allowed.first
            : BloodComponent.packedRbc,
      );
    }
    final eligibleCount = selected.where((c) => results[c]!.isEligible).length;
    final allEligible = eligibleCount == selected.length;
    final tone = allEligible
        ? Tone.success
        : eligibleCount == 0
        ? Tone.warning
        : Tone.info;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(
            'Donation eligibility',
            trailing: selected.length > 1
                ? StatusPill(
                    '$eligibleCount of ${selected.length} eligible',
                    tone: tone,
                    dense: true,
                  )
                : null,
          ),
          Text(
            'Select donation types to compare cooldowns.',
            style: TextStyle(fontSize: 13, color: context.textMuted),
          ),
          const SizedBox(height: TabangSpace.sm),
          LayoutBuilder(
            builder: (context, box) {
              const gap = TabangSpace.sm;
              final minWidth = MediaQuery.textScalerOf(context).scale(196);
              final columns = box.maxWidth >= minWidth * 4 + gap * 3
                  ? 4
                  : box.maxWidth >= minWidth * 2 + gap
                  ? 2
                  : 1;
              const types = BloodComponent.values;
              return Column(
                children: [
                  for (var i = 0; i < types.length; i += columns) ...[
                    if (i > 0) const SizedBox(height: gap),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final component
                              in types.skip(i).take(columns)) ...[
                            if (component != types[i])
                              const SizedBox(width: gap),
                            Expanded(
                              child: _DonationChoice(
                                component: component,
                                selected: selected.contains(component),
                                onPressed: !offered(component)
                                    ? null
                                    : () => setState(() {
                                        _eligibilityComponents
                                          ..clear()
                                          ..addAll(selected);
                                        if (!selected.contains(component)) {
                                          _eligibilityComponents.add(component);
                                        } else if (selected.length > 1) {
                                          _eligibilityComponents.remove(
                                            component,
                                          );
                                        }
                                      }),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          if (allowed != null &&
              allowed.length < BloodComponent.values.length) ...[
            const SizedBox(height: TabangSpace.sm),
            Text(
              'Chapter staff have limited this account. Contact the chapter about locked types.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: context.textMuted,
              ),
            ),
          ],
          if (user.lastDonationDate != null) ...[
            const SizedBox(height: TabangSpace.sm),
            Text(
              'Last donation: ${formatDate(user.lastDonationDate!)}'
              '${user.lastDonationComponent == null ? '' : ' · '
                        '${user.lastDonationComponent!.label}'}',
              style: TextStyle(fontSize: 13.5, color: context.textMuted),
            ),
          ],
          const SizedBox(height: TabangSpace.md),
          for (final component in selected) ...[
            _buildEligibilityRow(context, component, results[component]!),
            if (component != selected.last) const SizedBox(height: 6),
          ],
        ],
      ),
    );
  }

  Widget _buildEligibilityRow(
    BuildContext context,
    BloodComponent component,
    EligibilityResult result,
  ) {
    final tone = toneForEligibility(result);
    final color = tone == Tone.success
        ? TabangColors.success
        : tone == Tone.warning
        ? TabangColors.warning
        : tone == Tone.neutral
        ? context.textMuted
        : TabangColors.danger;

    return Container(
      padding: const EdgeInsets.all(TabangSpace.sm),
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.xs),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            result.isEligible
                ? Icons.check_circle_outline
                : result.blocker == EligibilityBlocker.restricted
                ? Icons.lock_outline
                : Icons.schedule,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Wrap: at Extra large text the eligibility pill moves to its
                // own line under the component name instead of overflowing.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: TabangSpace.sm,
                  runSpacing: 4,
                  children: [
                    Text(
                      component.label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: context.textColor,
                      ),
                    ),
                    StatusPill(result.summary, tone: tone, dense: true),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  result.blocker == EligibilityBlocker.restricted
                      ? 'Chapter staff have limited this account to other '
                            'donation types.'
                      : result.eligibleFrom != null
                      ? 'Eligible again '
                            '${formatDate(result.eligibleFrom!)} · '
                            '${result.daysRemaining} '
                            'day${result.daysRemaining == 1 ? '' : 's'} left'
                      : result.isEligible
                      ? 'Meets every rule for this donation type.'
                      : 'Not available for matching right now.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: context.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvailability(BuildContext context, AppUser user) {
    final away = EligibilityEngine.isAway(user);
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Directory availability',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              Switch(
                value: user.isAvailable,
                onChanged: (value) =>
                    _repo.setDonorAvailability(user.id, value),
              ),
            ],
          ),
          Text(
            away
                ? 'Away — you are hidden from the donor directory.'
                : user.isAvailable
                ? 'You are visible to compatible recipients.'
                : 'You are hidden from the donor directory.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: context.textColor,
            ),
          ),
          if (away) ...[
            const SizedBox(height: TabangSpace.sm),
            Container(
              padding: const EdgeInsets.fromLTRB(TabangSpace.sm, 4, 4, 4),
              decoration: BoxDecoration(
                color: context.warningBg,
                borderRadius: BorderRadius.circular(TabangRadius.xs),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.hourglass_bottom,
                    size: 17,
                    color: TabangColors.warning,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'TABANG marks donors away after 30 days without activity, '
                      'even while the switch above is on.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: TabangColors.warning,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _repo.markActive(user.id),
                    child: const Text("I'm active"),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: TabangSpace.sm),
          Text(
            'Hidden during cooldown. Your exact address stays private.',
            style: TextStyle(
              fontSize: 13,
              height: 1.45,
              color: context.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNextWindow(
    BuildContext context,
    AppUser user,
    EligibilityResult eligibility,
  ) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Next donation window'),
          Row(
            children: [
              BloodTypeChip(user.bloodType ?? BloodType.oPos, size: 38),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eligibility.isEligible
                          ? 'Eligible now'
                          : eligibility.eligibleFrom != null
                          ? 'Eligible from ${formatDate(eligibility.eligibleFrom!)}'
                          : eligibility.blocker.label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      eligibility.isEligible
                          ? 'Standard donation interval satisfied'
                          : eligibility.daysRemaining > 0
                          ? '${eligibility.daysRemaining} days remaining · '
                                '${eligibility.blocker.label}'
                          : eligibility.blocker.label,
                      style: TextStyle(fontSize: 14, color: context.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHistory(BuildContext context, AppUser user) {
    final entries = <DateTime>[];
    var cursor = user.lastDonationDate;
    for (var i = 0; i < user.totalDonations.clamp(0, 4); i++) {
      if (cursor == null) break;
      entries.add(cursor);
      cursor = cursor.subtract(const Duration(days: 84));
    }
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Donation history'),
          if (entries.isEmpty)
            Text(
              'No recorded donations yet. Your first verified donation will '
              'appear here.',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: context.textMuted,
              ),
            )
          else
            ...entries.map(
              (date) => Padding(
                padding: const EdgeInsets.only(bottom: TabangSpace.md),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: TabangColors.crimson,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(
                      child: Text(
                        date == user.lastDonationDate &&
                                user.lastDonationComponent != null
                            ? user.lastDonationComponent!.label
                            : 'Donation',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    Text(
                      formatDate(date),
                      style: TextStyle(fontSize: 12, color: context.textMuted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the donor registration guide as a pushed page so a donor can
/// read back how registration and donation work whenever they want.
Future<void> _openDonorInstructions(BuildContext context, AppUser user) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => DonorInstructionsPage(user: user)),
  );
}

/// The donor registration guide, revisitable after registration.
///
/// Community users read it on Donor Hub before signing up; donors open the
/// same guide from their hub so the encouragement, the visit steps and the
/// safety notes stay one tap away.
class DonorInstructionsPage extends StatelessWidget {
  const DonorInstructionsPage({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    final repo = TabangRepository.instance;
    final live = repo.userById(user.id) ?? user;
    final application = repo.donorApplicationFor(live.id);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Donor registration'),
        leading: const BackButton(),
      ),
      body: TabangAnimatedBackground(
        intensity: 0.85,
        child: SingleChildScrollView(
          padding: context.pagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DonorPositionBanner(user: live, application: application),
              const SizedBox(height: TabangSpace.lg),
              ..._instructionSections(
                context,
                activeDonor: true,
                verifiedDonor: live.bloodCardVerified,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The shared registration guide: encouragement first, then four short
/// drop-down sections (why, safety, eligibility, first visit), what
/// registering adds to the account, and the registration action for
/// community users.
List<Widget> _instructionSections(
  BuildContext context, {
  required bool activeDonor,
  bool verifiedDonor = false,
  VoidCallback? onRegister,
}) {
  return [
    if (!activeDonor) ...[
      const _JoinHero(),
      const SizedBox(height: TabangSpace.lg),
    ],
    const _WhyDonateCard(),
    const SizedBox(height: TabangSpace.md),
    const _SafetyCard(),
    const SizedBox(height: TabangSpace.md),
    const _EligibilityCard(),
    const SizedBox(height: TabangSpace.md),
    const _FirstVisitCard(),
    const SizedBox(height: TabangSpace.lg),
    _CapabilityComparison(
      activeDonor: activeDonor,
      verifiedDonor: verifiedDonor,
    ),
    if (!activeDonor && onRegister != null) ...[
      const SizedBox(height: TabangSpace.lg),
      _RegisterCta(onRegister: onRegister),
    ],
  ];
}

class _JoinHero extends StatelessWidget {
  const _JoinHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(TabangSpace.xl),
      decoration: BoxDecoration(
        // A gradient on its own read as an unfinished block; the border
        // and shadow give it the same card structure as every panel.
        color: context.surface,
        gradient: TabangGradients.forContext(context),
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        border: Border.all(
          color: TabangColors.crimson.withValues(
            alpha: context.isDark ? 0.35 : 0.28,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.3 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.volunteer_activism_outlined,
                color: TabangColors.crimson,
                size: 26,
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Text(
                  'Become a volunteer donor',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: context.textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          Text(
            'You do not need to be a hero to save a life — just about 45 '
            'minutes, a light meal and a willing arm. Registering adds your '
            'blood type and availability to the verified directory while '
            'keeping your real name private.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.55,
              color: context.textMuted,
            ),
          ),
          const SizedBox(height: TabangSpace.lg),
          // A tidy two-by-two grid of equal tiles reads cleaner than
          // mixed-width pills, and every reassurance gets the same weight.
          const Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Benefit(
                        icon: Icons.verified_user_outlined,
                        label: 'Staff-verified',
                      ),
                    ),
                    SizedBox(width: TabangSpace.sm),
                    Expanded(
                      child: _Benefit(
                        icon: Icons.lock_outline,
                        label: 'Nickname only',
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: TabangSpace.sm),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Benefit(
                        icon: Icons.toggle_on_outlined,
                        label: 'You control availability',
                      ),
                    ),
                    SizedBox(width: TabangSpace.sm),
                    Expanded(
                      child: _Benefit(
                        icon: Icons.health_and_safety_outlined,
                        label: 'Clinical screening',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WhyDonateCard extends StatelessWidget {
  const _WhyDonateCard();

  @override
  Widget build(BuildContext context) {
    return const _GuideSection(
      key: ValueKey('donorWhyCard'),
      toggleKey: ValueKey('donorWhyToggle'),
      icon: Icons.favorite_outline,
      title: 'Why your donation matters',
      teaser: 'Four reasons your arm matters.',
      children: [
        _GuidePoint(
          icon: Icons.favorite_outline,
          title: 'One donation, up to three lives',
          body:
              'One bag can be split into red cells, plasma and platelets for '
              'up to three patients.',
        ),
        _GuidePoint(
          icon: Icons.science_outlined,
          title: 'Blood cannot be made in a factory',
          body: 'Every unit in Digos City hospitals comes from a volunteer.',
        ),
        _GuidePoint(
          icon: Icons.schedule_rounded,
          title: 'About 45 minutes, start to finish',
          body:
              'Most of it is screening and rest. The donation itself takes '
              'about 10 minutes.',
        ),
        _GuidePoint(
          icon: Icons.tune_rounded,
          title: 'You stay in control',
          body:
              'Choose when you are available, take a break, or leave the '
              'donor list at any time.',
        ),
      ],
    );
  }
}

class _SafetyCard extends StatelessWidget {
  const _SafetyCard();

  @override
  Widget build(BuildContext context) {
    return const _GuideSection(
      key: ValueKey('donorSafetyCard'),
      toggleKey: ValueKey('donorSafetyToggle'),
      icon: Icons.health_and_safety_outlined,
      title: 'Your safety comes first',
      teaser: 'Trained staff, sterile equipment and no pressure.',
      children: [
        _GuidePoint(
          icon: Icons.medical_services_outlined,
          title: 'Trained staff, sterile equipment',
          body:
              'New, sealed, single-use needles and blood bags for every '
              'donation.',
        ),
        _GuidePoint(
          icon: Icons.monitor_heart_outlined,
          title: 'A health check before every donation',
          body:
              'Donors are 18 to 65 and at least 50 kg. Staff check your '
              'blood pressure, haemoglobin and general health first.',
        ),
        _GuidePoint(
          icon: Icons.restaurant_outlined,
          title: 'Eat and rest',
          body:
              'Have a light meal and water before you come. Rest a few '
              'minutes with a snack after.',
        ),
        _GuidePoint(
          icon: Icons.front_hand_outlined,
          title: 'No pressure, ever',
          body:
              'Feeling uneasy? Tell staff straight away. Donations are '
              'voluntary and unpaid under RA 7719 — you can change your mind '
              'before the needle is inserted.',
        ),
        _GuidePoint(
          icon: Icons.lock_outline_rounded,
          title: 'Your privacy is protected',
          body:
              'Only your nickname, blood type and availability appear in the '
              'directory — never your real name, email or phone.',
        ),
      ],
    );
  }
}

/// Reassurance for people who assume they cannot donate because of a
/// condition, medicine or recent event. The health check decides, not a
/// self-screen — so the tone stays warm and never lists reasons to give up.
class _EligibilityCard extends StatelessWidget {
  const _EligibilityCard();

  @override
  Widget build(BuildContext context) {
    return const _GuideSection(
      key: ValueKey('donorEligibilityCard'),
      toggleKey: ValueKey('donorEligibilityToggle'),
      icon: Icons.fact_check_outlined,
      title: 'Unsure if you can donate?',
      teaser: 'Many what-ifs only mean a short wait.',
      children: [
        _GuidePoint(
          icon: Icons.medical_information_outlined,
          title: 'Having "this or that" is common',
          body:
              'A cold, low iron, a new tattoo or piercing, some medicines, '
              'pregnancy or recent travel often only mean waiting a while '
              'before you give blood.',
        ),
        _GuidePoint(
          icon: Icons.fact_check_outlined,
          title: 'The quick health check decides',
          body:
              'Staff talk through your health history privately and check '
              'your haemoglobin and blood pressure on the day.',
        ),
        _GuidePoint(
          icon: Icons.volunteer_activism_outlined,
          title: 'Not your day? You can try again',
          body:
              'If it is safer to wait, staff will kindly explain why and when '
              'to come back. You are always welcome to try again.',
        ),
      ],
    );
  }
}

class _FirstVisitCard extends StatelessWidget {
  const _FirstVisitCard();

  @override
  Widget build(BuildContext context) {
    return _GuideSection(
      key: const ValueKey('donorVisitCard'),
      toggleKey: const ValueKey('donorVisitToggle'),
      icon: Icons.event_available_outlined,
      title: 'Your first visit, step by step',
      teaser: 'Five simple steps at the chapter, and what to bring.',
      children: [
        const _GuidePoint(
          step: '1',
          title: 'Send your interest from this page',
          body:
              'Fill in the short form with your preferred visit day. It takes '
              'about a minute, and you can still change your mind.',
        ),
        const _GuidePoint(
          step: '2',
          title: 'Visit the PRC chapter in Digos with your ID',
          body: 'Come on your preferred day, or drop in during office hours.',
        ),
        const _GuidePoint(
          step: '3',
          title: 'Interview and quick health check',
          body:
              'A private talk about your health and recent travel, plus a '
              'short physical examination.',
        ),
        const _GuidePoint(
          step: '4',
          title: 'Blood typing and screening',
          body:
              'A small sample tells us your blood type and checks you are safe '
              'to donate today.',
        ),
        const _GuidePoint(
          step: '5',
          title: 'Receive or renew your donor card',
          body:
              'Once you are cleared, staff verify you here and your profile '
              'joins the donor directory.',
        ),
        const SizedBox(height: TabangSpace.xs),
        const SectionLabel('What to bring'),
        for (final requirement in kDonorRequirements)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 17,
                  color: TabangColors.crimson.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    requirement,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: context.textColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: TabangSpace.sm),
        Text(
          'TABANG follows RA 7719: donors are voluntary and unpaid. You may '
          'withdraw at any time before the needle is inserted.',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: context.textMuted,
          ),
        ),
      ],
    );
  }
}

/// A drop-down card used for the long reading on the registration guide.
///
/// Only the icon, title and one-line teaser show at rest, so the page reads
/// as a short outline instead of a wall of text. Tapping the header opens
/// the details.
class _GuideSection extends StatefulWidget {
  const _GuideSection({
    super.key,
    required this.toggleKey,
    required this.icon,
    required this.title,
    required this.teaser,
    required this.children,
  });

  final Key toggleKey;
  final IconData icon;
  final String title;
  final String teaser;
  final List<Widget> children;

  @override
  State<_GuideSection> createState() => _GuideSectionState();
}

class _GuideSectionState extends State<_GuideSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final soft = TabangColors.crimson.withValues(
      alpha: context.isDark ? 0.22 : 0.08,
    );
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _open,
            child: InkWell(
              key: widget.toggleKey,
              borderRadius: BorderRadius.circular(TabangRadius.md),
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                padding: const EdgeInsets.all(TabangSpace.lg),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: soft,
                        borderRadius: BorderRadius.circular(TabangRadius.sm),
                      ),
                      child: Icon(widget.icon, size: 19, color: accent),
                    ),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: FontWeight.w800,
                              color: context.textColor,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.teaser,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                              color: context.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: TabangSpace.sm),
                    AnimatedRotation(
                      turns: _open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: Icon(
                        Icons.expand_more_rounded,
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _open
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      TabangSpace.lg,
                      0,
                      TabangSpace.lg,
                      TabangSpace.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1, color: context.border),
                        const SizedBox(height: TabangSpace.md),
                        ...widget.children,
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _RegisterCta extends StatelessWidget {
  const _RegisterCta({required this.onRegister});

  final VoidCallback onRegister;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          key: const ValueKey('startDonorRegistration'),
          onPressed: onRegister,
          icon: const Icon(Icons.how_to_reg_outlined, size: 18),
          label: const Text('Start donor registration'),
        ),
        const SizedBox(height: TabangSpace.sm),
        Text(
          'Sending your interest takes about a minute. You can still change '
          'your mind at the chapter.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.45,
            color: context.textMuted,
          ),
        ),
      ],
    );
  }
}

/// What a community account can do now, and what staff verification adds.
///
/// Registration only ever adds donor capabilities: a verified donor still
/// requests blood and messages people as a community member. Showing the two
/// sides together answers "what do I get from this?" without making the
/// visitor read the visit steps first.
class _CapabilityComparison extends StatelessWidget {
  const _CapabilityComparison({
    required this.activeDonor,
    this.verifiedDonor = false,
  });

  final bool activeDonor;
  final bool verifiedDonor;

  @override
  Widget build(BuildContext context) {
    const before = _CapabilityPanel(
      icon: Icons.person_outline,
      title: 'Community User',
      caption: 'Available now',
      lines: [
        'Request blood for yourself or a patient',
        'Message donors and chapter staff',
        'Browse facilities, drives and open requests',
        'Apply to become a donor from this page',
      ],
    );
    final after = _CapabilityPanel(
      icon: Icons.verified_user_outlined,
      title: 'Voluntary Donor',
      caption: activeDonor ? 'Your position now' : 'Unlocks after verification',
      highlighted: true,
      active: activeDonor,
      lines: const [
        'Appear in the donor directory by blood type',
        'Receive compatible donor-network requests',
        'Set availability or take a break',
        'Track eligibility, donations and patients helped',
      ],
    );
    return SurfaceCard(
      key: const ValueKey('donorCapabilities'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('Your capabilities'),
          Text(
            activeDonor
                ? 'You are now a Voluntary Donor. Everything you could do as '
                      'a community member is still yours — donor tools are '
                      'added on top.'
                : 'Donating and needing blood are not mutually exclusive. '
                      'Verification adds donor tools on top of the community '
                      'ones you already have.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: context.textMuted,
            ),
          ),
          const SizedBox(height: TabangSpace.md),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 620) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: activeDonor
                          ? _CapabilityPanel(
                              icon: Icons.person_outline,
                              title: 'Community User',
                              caption: 'Still available',
                              lines: before.lines,
                            )
                          : before,
                    ),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(child: after),
                  ],
                );
              }
              return Column(
                children: [
                  if (activeDonor)
                    _CapabilityPanel(
                      icon: Icons.person_outline,
                      title: 'Community User',
                      caption: 'Still available',
                      lines: before.lines,
                    )
                  else
                    before,
                  const SizedBox(height: TabangSpace.md),
                  after,
                ],
              );
            },
          ),
          const SizedBox(height: TabangSpace.sm),
          Text(
            activeDonor
                ? (verifiedDonor
                      ? 'You are a Voluntary Donor. Your community tools and '
                            'donor tools are both active.'
                      : 'You are a Voluntary Donor. Your directory listing '
                            'appears once chapter staff verify your donor '
                            'card.')
                : 'The position on your profile stays "Community User" until '
                      'staff verify your donor card. It then changes to '
                      '"Voluntary Donor".',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: context.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _GuidePoint extends StatelessWidget {
  const _GuidePoint({
    required this.title,
    required this.body,
    this.icon,
    this.step,
  });

  final IconData? icon;
  final String? step;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final soft = TabangColors.crimson.withValues(
      alpha: context.isDark ? 0.22 : 0.08,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: TabangSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(TabangRadius.sm),
            ),
            child: step != null
                ? Text(
                    step!,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  )
                : Icon(icon, size: 17, color: accent),
          ),
          const SizedBox(width: TabangSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                    color: context.textMuted,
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

/// Shown at the top of the instructions for someone who is already a donor.
class _DonorPositionBanner extends StatelessWidget {
  const _DonorPositionBanner({required this.user, this.application});

  final AppUser user;
  final DonorApplication? application;

  @override
  Widget build(BuildContext context) {
    final verified = user.bloodCardVerified;
    final status =
        application?.status ??
        (verified
            ? DonorApplicationStatus.verified
            : DonorApplicationStatus.pending);
    return SurfaceCard(
      key: const ValueKey('donorPositionBanner'),
      highlighted: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: TabangColors.crimson.withValues(
                    alpha: context.isDark ? 0.22 : 0.08,
                  ),
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(
                  Icons.volunteer_activism_outlined,
                  size: 19,
                  color: context.isDark
                      ? TabangColors.brandOnDark
                      : TabangColors.crimson,
                ),
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'You are a Voluntary Donor',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      verified ? 'Verified donor' : status.label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          Text(
            verified
                ? 'Thank you for giving your time to save lives. Everything '
                      'below is here whenever you want a refresher — how a '
                      'visit works, what to bring, and how chapter staff keep '
                      'you safe.'
                : 'Thank you for signing up. Chapter staff verify your donor '
                      'card in person: bring a valid ID and any documents '
                      'listed in Donor Hub. Until then, read back below what '
                      'your first visit will involve.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: context.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// A single tappable row on the donor hub that reopens the instructions.
class _InstructionsEntryCard extends StatelessWidget {
  const _InstructionsEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    return SurfaceCard(
      key: const ValueKey('donorHubInstructions'),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: TabangColors.crimson.withValues(
                alpha: context.isDark ? 0.22 : 0.08,
              ),
              borderRadius: BorderRadius.circular(TabangRadius.sm),
            ),
            child: Icon(Icons.menu_book_outlined, size: 19, color: accent),
          ),
          const SizedBox(width: TabangSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Donor registration',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'How registration works, what to bring and how we keep '
                  'you safe.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: context.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: TabangSpace.sm),
          Icon(Icons.chevron_right_rounded, color: context.textMuted),
        ],
      ),
    );
  }
}

class _Benefit extends StatelessWidget {
  const _Benefit({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(
        horizontal: TabangSpace.md,
        vertical: TabangSpace.sm,
      ),
      decoration: BoxDecoration(
        color: context.surface.withValues(alpha: context.isDark ? 0.6 : 0.78),
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(color: context.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: TabangColors.crimson),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.25,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CapabilityPanel extends StatelessWidget {
  const _CapabilityPanel({
    required this.icon,
    required this.title,
    required this.caption,
    required this.lines,
    this.highlighted = false,
    this.active = false,
  });

  final IconData icon;
  final String title;
  final String caption;
  final List<String> lines;
  final bool highlighted;

  /// True for the position the reader already holds (a Voluntary Donor
  /// reading the instructions back), so its lines read as unlocked.
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(
          color: highlighted
              ? TabangColors.crimson.withValues(alpha: 0.45)
              : context.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                icon,
                size: 16,
                color: highlighted ? TabangColors.crimson : context.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          StatusPill(
            caption,
            tone: highlighted ? Tone.brand : Tone.neutral,
            dense: true,
          ),
          const SizedBox(height: 6),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    active
                        ? Icons.check_circle
                        : highlighted
                        ? Icons.add_circle_outline
                        : Icons.check,
                    size: 14,
                    color: highlighted || active
                        ? TabangColors.crimson
                        : TabangColors.success,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: context.textMuted,
                      ),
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

/// Fill the entire column, including the outline and the hit target. A fixed
/// icon slot keeps every label aligned across locked and selectable types.
class _DonationChoice extends StatelessWidget {
  const _DonationChoice({
    required this.component,
    required this.selected,
    required this.onPressed,
  });
  final BloodComponent component;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final locked = onPressed == null;
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      checked: selected,
      enabled: !locked,
      child: OutlinedButton(
        key: ValueKey(component),
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(TabangRadius.sm),
          ),
          side: BorderSide(color: selected ? accent : context.border),
          backgroundColor: selected
              ? accent.withValues(alpha: .08)
              : context.surface,
          disabledBackgroundColor: context.surfaceAlt,
          foregroundColor: selected ? accent : context.textColor,
          disabledForegroundColor: context.textMuted,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        child: Row(
          children: [
            Icon(
              locked
                  ? Icons.lock_outline
                  : selected
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 18,
              semanticLabel: locked ? 'Locked' : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                component.label,
                textAlign: TextAlign.start,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: -0.6,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
      ],
    );
  }
}
