import '../../widgets/avatar_picker.dart';

import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/numeric_input.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/account_warning.dart';
import '../../widgets/chapter_identity.dart';
import '../../widgets/layout.dart';
import '../../widgets/common.dart';
import '../../widgets/photo.dart';
import '../../widgets/print_actions.dart';
import '../../widgets/export_history_tile.dart';
import '../../widgets/tabang_dropdown.dart';

/// Donor / recipient profile.
///
/// Shows the signed-in user's own record: donation history, eligibility
/// status with the live cooldown countdown, and editable contact details.
/// The previous build hardcoded one demo name for every user.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.user});

  final AppUser user;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final TabangRepository _repo = TabangRepository.instance;
  bool _showAllExports = false;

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

  AppUser get _user => _repo.userById(widget.user.id) ?? widget.user;

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final isDonor = user.role == UserRole.donor;
    final warnings = _repo.warningsFor(user.id);

    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PageHeader(
            title: 'Profile',
            subtitle: 'Your account, donation history and eligibility.',
            inlineActions: true,
            // A single "?" for the whole page: what is private, who can see
            // real names, and how the data is stored. The long privacy
            // paragraphs that used to sit inside the cards now live here.
            actions: [
              HelpTip(
                title: 'Profile & privacy',
                message:
                    'Your profile is your own TABANG record. Only you and '
                    'chapter staff can see the details on this page, such as '
                    'your contact number, barangay, birth date and donation '
                    'history.\n\n'
                    'Other users never see your real name, contact number or '
                    'exact address. They see your alias and profile picture. '
                    'In Messages, your real name and contact number are '
                    'shared only after both of you accept an identity reveal. '
                    'Staff see real names only to coordinate verified care.\n\n'
                    'TABANG stores simulated records on this device only, in '
                    'line with RA 10173 (Data Privacy Act). No real hospital, '
                    'Red Cross or EHR system is connected.',
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.xl),

          // Identity card. The avatar and edit actions live inside this card,
          // under the identity row, instead of floating in the page header
          // where they read as unrelated page-level actions.
          SurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Tooltip(
                      message: 'Change profile photo',
                      child: InkWell(
                        onTap: () => _showAvatarPicker(context, user),
                        borderRadius: BorderRadius.circular(34),
                        child: Stack(
                          children: [
                            ClipOval(
                              child: SizedBox(
                                width: 60,
                                height: 60,
                                child: TabangPhoto(
                                  user.photoAsset,
                                  semanticLabel: '${user.alias} profile photo',
                                  creditLabel: user.alias,
                                  fallbackIcon: Icons.person_outline,
                                  fallbackIconSize: 26,
                                ),
                              ),
                            ),
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: TabangColors.crimson,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: context.surface,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.edit,
                                  size: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (user.warningCount > 0)
                              Positioned(
                                right: 0,
                                top: 0,
                                child: Tooltip(
                                  message:
                                      '${user.warningCount} active account '
                                      'warning${user.warningCount == 1 ? '' : 's'}',
                                  child: Container(
                                    width: 18,
                                    height: 18,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: warningInk(context),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: context.surface,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.priority_high_rounded,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: TabangSpace.lg),
                    Expanded(
                      child: SelectionArea(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Wrap: at Extra large text on a narrow phone the
                            // status pill drops under the name instead of
                            // overflowing beside it.
                            Wrap(
                              spacing: TabangSpace.sm,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  user.fullName,
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: context.textColor,
                                  ),
                                ),
                                StatusPill(
                                  user.status.label,
                                  tone: toneForAccount(user.status),
                                  dense: true,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Alias "${user.alias}" · ${user.role.label}',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: context.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              user.email,
                              style: TextStyle(
                                fontSize: 13.5,
                                color: context.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isDonor && user.bloodType != null)
                      BloodTypeChip(user.bloodType!, size: 46),
                  ],
                ),
                const SizedBox(height: TabangSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _showAvatarPicker(context, user),
                        icon: const Icon(Icons.face_outlined, size: 17),
                        label: const Text('Change avatar'),
                      ),
                    ),
                    const SizedBox(width: TabangSpace.md),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _showEditDialog(context),
                        icon: const Icon(Icons.edit_outlined, size: 17),
                        label: const Text('Edit profile'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: TabangSpace.lg),

          _buildMemberPdfCard(context, user),
          if (!user.role.isAdminSide && user.id == _repo.currentUser?.id) ...[
            const SizedBox(height: TabangSpace.lg),
            _buildMyExports(),
          ],
          const SizedBox(height: TabangSpace.lg),

          if (user.warningCount > 0) ...[
            AccountWarningNotice(user: user, warnings: warnings),
            const SizedBox(height: TabangSpace.lg),
          ],

          _buildAccountStanding(context, user, warnings),
          const SizedBox(height: TabangSpace.lg),

          if (user.role.isAdminSide) ...[
            _buildChapterAffiliationCard(context, user),
            const SizedBox(height: TabangSpace.lg),
          ],

          if (isDonor) ...[
            _buildStatsRow(context, user),
            const SizedBox(height: TabangSpace.lg),
          ],

          _buildDetailsCard(context, user),
          const SizedBox(height: TabangSpace.lg),
          _buildPrivacyCard(context, user),
        ],
      ),
    );
  }

  Widget _buildMyExports() {
    final entries = _repo.personalExports;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionLabel('My export history'),
          Text(
            entries.isEmpty
                ? 'Your downloads and print requests will appear here.'
                : 'Only you can see this history.',
            style: TextStyle(color: context.textMuted, fontSize: 13),
          ),
          for (final entry in entries.take(
            _showAllExports ? entries.length : 3,
          )) ...[
            const Divider(),
            ExportHistoryTile(record: entry, personal: true),
          ],
          if (entries.length > 3)
            TextButton(
              onPressed: () =>
                  setState(() => _showAllExports = !_showAllExports),
              child: Text(
                _showAllExports ? 'Show less' : 'Show all (${entries.length})',
              ),
            ),
        ],
      ),
    );
  }

  /// The member's own confidential profile form.
  ///
  /// Mirrors the backend profile page's "Member PDF" card: the member previews
  /// the document first, and the preview page's print action unlocks once the
  /// required fields are present.
  Widget _buildMemberPdfCard(BuildContext context, AppUser user) {
    final ready = memberProfilePdfReady(user);
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    // Both actions share one height and padding so the pair reads as one
    // control group; the primary action stays in the app's crimson.
    const buttonStyle = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, 44)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: TabangSpace.lg, vertical: 10),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: context.dangerBg,
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(
                  Icons.picture_as_pdf_outlined,
                  size: 22,
                  color: accent,
                ),
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Member PDF',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Preview or print your profile summary. Not a medical '
                      'certificate.',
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
          const SizedBox(height: TabangSpace.md),
          Wrap(
            spacing: TabangSpace.sm,
            runSpacing: TabangSpace.sm,
            children: [
              FilledButton.icon(
                onPressed: () => openMemberProfilePdf(context, user),
                style: buttonStyle,
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                label: Text(ready ? 'Print or save PDF' : 'Preview PDF'),
              ),
            ],
          ),
          if (!ready) ...[
            const SizedBox(height: TabangSpace.sm),
            Text(
              'Complete every required field to unlock printing.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: context.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The account's moderation standing: status, active ladder and every
  /// warning message. This used to live in Settings, but it belongs on the page
  /// that already shows the account's own record and the warning banner.
  Widget _buildAccountStanding(
    BuildContext context,
    AppUser user,
    List<AccountWarning> warnings,
  ) {
    return SurfaceCard(
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel('Account standing'),
            Text(
              warnings.isEmpty
                  ? 'No moderation warnings are on this account.'
                  : 'The warnings on this account, why they were issued and '
                        'what happens next.',
              style: TextStyle(fontSize: 13, color: context.textMuted),
            ),
            const SizedBox(height: TabangSpace.md),
            _detailRow(context, 'Status', user.status.label),
            _detailRow(context, 'Active warnings', '${user.warningCount} of 3'),
            Padding(
              padding: const EdgeInsets.only(bottom: TabangSpace.md),
              child: WarningMeter(count: user.warningCount),
            ),
            if (warnings.isEmpty)
              Text(
                'No warning messages have been recorded. Keep your contact '
                'details current and cancel a booked slot if you cannot attend.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: context.textMuted,
                ),
              )
            else ...[
              const SizedBox(height: TabangSpace.xs),
              for (final warning in warnings)
                AccountWarningTile(warning: warning),
              if (user.warningCount > 0) ...[
                const SizedBox(height: TabangSpace.xs),
                const WarningGuidance(
                  title: 'What another warning would mean',
                  lines: warningConsequences,
                  icon: Icons.shield_outlined,
                ),
                const SizedBox(height: TabangSpace.sm),
                const WarningGuidance(
                  title: 'What you can do now',
                  lines: warningNextSteps,
                  icon: Icons.check_circle_outline,
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// Privacy & data moved here from Settings: this is the page that shows the
  /// account's own record, so the explanation of what other people can see
  /// belongs beside it.
  Widget _buildPrivacyCard(BuildContext context, AppUser user) {
    // The long privacy explanation now sits behind the "?" on this section's
    // heading, so the card only shows the facts that belong to the account
    // record plus a one-line footnote.
    return SurfaceCard(
      padding: const EdgeInsets.all(TabangSpace.lg),
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionLabel(
              'Privacy & data',
              trailing: HelpTip(
                title: 'Privacy & data',
                message:
                    'Your real name and exact address are never shown to other '
                    'users. Donors and recipients appear as aliases until both '
                    'sides agree to reveal their identity. Staff see real names '
                    'only for verified care coordination.\n\n'
                    'This follows RA 10173 (Data Privacy Act). TABANG stores '
                    'simulated records on this device only. No real hospital, '
                    'Red Cross or EHR system is connected.',
              ),
            ),
            _detailRow(context, 'Public identity', user.alias),
            _detailRow(context, 'Account type', user.role.label),
            _detailRow(
              context,
              'Visibility',
              user.isAvailable
                  ? 'Listed in the donor directory'
                  : 'Hidden from the donor directory',
            ),
            const SizedBox(height: TabangSpace.xs),
            Text(
              'Aligned with RA 10173 (Data Privacy Act) · simulated records only '
              'on this device.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: context.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Staff and admin are the people behind the chapter account. The card makes
  /// that official identity explicit: user-facing replies are posted as the
  /// organization, not as a personal alias.
  Widget _buildChapterAffiliationCard(BuildContext context, AppUser user) {
    return SurfaceCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const ChapterMark(size: 42),
          const SizedBox(width: TabangSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        TabangRepository.chapterName,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: context.textColor,
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    const VerifiedBadge(size: 15),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${user.role.label} · ${TabangRepository.chapterSubtitle}',
                  style: TextStyle(fontSize: 13, color: context.textMuted),
                ),
                const SizedBox(height: 4),
                Text(
                  'Replies you send in chapter threads are posted under this '
                  'organization identity. Your personal alias stays visible '
                  'only to the chapter console.',
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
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

  /// Donation summary tiles.
  ///
  /// Four tiles used to be forced into a single Row, which crushed each one to
  /// ~85 px on a phone and clipped the values. They now wrap two-up on
  /// narrow screens and four-up once there is room.
  Widget _buildStatsRow(BuildContext context, AppUser user) {
    final tiles = <Widget>[
      MetricTile(
        label: 'Total donations',
        value: '${user.totalDonations}',
        icon: Icons.favorite_outline,
        tone: Tone.brand,
      ),
      MetricTile(
        label: 'Last donated',
        value: user.lastDonationDate == null
            ? '—'
            : formatDate(user.lastDonationDate!),
        icon: Icons.event_outlined,
        tone: Tone.info,
      ),
      MetricTile(
        label: 'Warnings',
        value: '${user.warningCount}',
        icon: Icons.flag_outlined,
        tone: user.warningCount == 0 ? Tone.success : Tone.warning,
      ),
      MetricTile(
        label: 'Blood card',
        value: user.bloodCardVerified ? 'Verified' : 'Pending',
        icon: Icons.badge_outlined,
        tone: user.bloodCardVerified ? Tone.success : Tone.info,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = TabangSpace.md;
        final columns = constraints.maxWidth >= 720 ? 4 : 2;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tile in tiles) SizedBox(width: width, child: tile),
          ],
        );
      },
    );
  }

  Widget _buildDetailsCard(BuildContext context, AppUser user) {
    return SurfaceCard(
      child: SelectionArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Account details',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.textColor,
              ),
            ),
            const SizedBox(height: TabangSpace.md),
            if (user.role == UserRole.donor)
              _detailRow(context, 'Donor No.', _repo.donorNumberFor(user)),
            _detailRow(context, 'Contact number', user.phone),
            _detailRow(context, 'Barangay', user.barangay),
            if (user.bloodType != null)
              _detailRow(context, 'Blood type', user.bloodType!.label),
            if (user.role == UserRole.donor && user.weightKg != null)
              _detailRow(
                context,
                'Weight',
                '${user.weightKg!.toStringAsFixed(1)} kg',
              ),
            if (user.birthDate != null)
              _detailRow(
                context,
                'Birth date',
                '${formatDate(user.birthDate!)}'
                    '${user.age != null ? ' (${user.age} years)' : ''}',
              ),
            _detailRow(context, 'Registered', formatDate(user.registeredOn)),
            if (user.suspensionReason != null)
              _detailRow(context, 'Suspension reason', user.suspensionReason!),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: TabangSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: context.textMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: context.textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showAvatarPicker(BuildContext context, AppUser user) async {
    final photo = await pickAvatar(context, user);
    if (!mounted || photo == null || photo == _user.photoAsset) return;
    _repo.updateUser(_user.copyWith(photoAsset: photo));
    _repo.logProfileActivity(
      userId: user.id,
      kind: ActivityKind.avatar,
      summary: 'Updated profile picture',
    );
  }

  void _showEditDialog(BuildContext context) {
    final formKey = GlobalKey<FormState>();
    final user = _user;

    final firstNameController = TextEditingController(text: user.firstName);
    final middleNameController = TextEditingController(
      text: user.middleName ?? '',
    );
    final lastNameController = TextEditingController(text: user.lastName);
    final aliasController = TextEditingController(text: user.alias);
    final phoneController = TextEditingController(text: user.phone);
    final weightController = TextEditingController(
      text: user.weightKg?.toStringAsFixed(1) ?? '',
    );
    var barangay = user.barangay;
    var bloodType = user.bloodType;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Edit profile'),
          content: SizedBox(
            width: 420,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: firstNameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'First name',
                              helperText:
                                  'Shared only after a mutual identity reveal',
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Enter your first name'
                                : null,
                          ),
                        ),
                        const SizedBox(width: TabangSpace.md),
                        Expanded(
                          child: TextFormField(
                            controller: lastNameController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Last name',
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Enter your last name'
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TextFormField(
                      controller: middleNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Middle name (optional)',
                        helperText: 'Leave blank if you have none',
                      ),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TextFormField(
                      controller: aliasController,
                      decoration: const InputDecoration(
                        labelText: 'Alias',
                        helperText: 'Shown to other users instead of your name',
                      ),
                      validator: (v) => (v == null || v.trim().length < 2)
                          ? 'Choose an alias'
                          : null,
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TextFormField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Contact number',
                        helperText:
                            'Shared only after a mutual identity reveal',
                      ),
                      validator: (v) => (v == null || v.trim().length < 7)
                          ? 'Enter a contact number'
                          : null,
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TabangDropdown<String>(
                      initialValue: barangay,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Barangay'),
                      items: DigosBarangays.all
                          .map(
                            (b) => DropdownMenuItem(value: b, child: Text(b)),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => barangay = v ?? barangay),
                    ),
                    if (user.role == UserRole.donor) ...[
                      const SizedBox(height: TabangSpace.md),
                      TabangDropdown<BloodType>(
                        initialValue: bloodType,
                        decoration: const InputDecoration(
                          labelText: 'Blood type',
                        ),
                        items: BloodType.values
                            .map(
                              (t) => DropdownMenuItem(
                                value: t,
                                child: Text(t.label),
                              ),
                            )
                            .toList(),
                        onChanged: (v) =>
                            setDialogState(() => bloodType = v ?? bloodType),
                      ),
                      const SizedBox(height: TabangSpace.md),
                      TextFormField(
                        controller: weightController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [weightKgFormatter],
                        decoration: const InputDecoration(
                          labelText: 'Weight (kg)',
                          helperText: 'At least 50 kg is required to donate',
                        ),
                        validator: (v) {
                          if (user.role != UserRole.donor) return null;
                          final weight = double.tryParse(v?.trim() ?? '');
                          if (weight == null) return 'Enter your weight';
                          if (weight < 20 || weight > 300) {
                            return 'Enter a weight between 20 and 300 kg';
                          }
                          return null;
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                final newFirst = firstNameController.text.trim();
                final newMiddle = middleNameController.text.trim();
                final newLast = lastNameController.text.trim();
                final newAlias = aliasController.text.trim();
                final newPhone = phoneController.text.trim();
                final newWeight = user.role == UserRole.donor
                    ? double.tryParse(weightController.text.trim())
                    : null;
                final typeChanged =
                    user.role == UserRole.donor && bloodType != user.bloodType;

                // The audit entry names the fields, so the console can show
                // what changed instead of just "profile updated".
                final changed = <String>[
                  if (newFirst != user.firstName) 'first name',
                  if (newMiddle != (user.middleName ?? '')) 'middle name',
                  if (newLast != user.lastName) 'last name',
                  if (newAlias != user.alias) 'alias',
                  if (newPhone != user.phone) 'contact number',
                  if (barangay != user.barangay) 'barangay',
                  if (bloodType != user.bloodType) 'blood type',
                  if (user.role == UserRole.donor && newWeight != user.weightKg)
                    'weight',
                ];

                _repo.updateUser(
                  user.copyWith(
                    firstName: newFirst,
                    middleName: newMiddle.isEmpty ? null : newMiddle,
                    clearMiddleName: newMiddle.isEmpty,
                    lastName: newLast,
                    alias: newAlias,
                    phone: newPhone,
                    barangay: barangay,
                    bloodType: bloodType,
                    weightKg: newWeight,
                    status: typeChanged ? AccountStatus.unverified : null,
                    bloodCardVerified: typeChanged ? false : null,
                  ),
                );
                _repo.logProfileActivity(
                  userId: user.id,
                  kind: ActivityKind.profile,
                  summary: changed.isEmpty
                      ? 'Saved profile details'
                      : 'Updated ${changed.join(', ')}',
                );
                Navigator.pop(dialogContext);
                if (typeChanged) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const TabangSnackBar(
                      content: Text(
                        'Blood type changed. Your blood card must be '
                        're-verified by chapter staff before matching.',
                      ),
                    ),
                  );
                }
              },
              child: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );
  }
}
