import '../../core/account_api.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/auth.dart';
import '../../core/eligibility.dart';
import '../../core/models.dart';
import '../../core/numeric_input.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/animated_background.dart';
import '../../widgets/card_actions.dart';
import '../../widgets/layout.dart';
import '../../widgets/common.dart';
import '../../widgets/filter_bar.dart';
import '../../widgets/photo.dart';
import '../../widgets/print_actions.dart';
import '../donor/chat_page.dart';
import 'chat_moderation_page.dart';
import '../../widgets/tabang_checklist.dart';
import '../../widgets/tabang_dropdown.dart';

/// User management for chapter staff.
///
/// Staff can verify blood cards, issue warnings, suspend and reinstate donor and
/// recipient accounts, and record donations. Role authorization is enforced
/// here as well as in the shell: staff cannot manage their own account or any
/// staff/admin account. Only an admin can manage another staff member. Actions
/// mutate the shared repository, so a suspension immediately removes that donor
/// from the directory and from eligibility.
class UserManagementPage extends StatefulWidget {
  const UserManagementPage({
    super.key,
    required this.currentUser,
    this.onOpenMessages,
  });

  final AppUser currentUser;

  /// Opens the shell's Messages tab on one conversation. When null (a hosted
  /// page in tests) the page falls back to pushing its own chat route.
  final ValueChanged<String>? onOpenMessages;

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  final TabangRepository _repo = TabangRepository.instance;
  final TextEditingController _search = TextEditingController();

  /// 0 = accounts, 1 = moderation.
  int _section = 0;

  // Multi-select filters shared with Inventory and Blood Bank. An empty set
  // means that filter is off (show every option).
  Set<AccountStatus> _statusFilter = <AccountStatus>{};
  Set<UserRole> _roleFilter = <UserRole>{};
  String _query = '';

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _search.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  bool _matchesUser(
    AppUser user, {
    Set<AccountStatus>? status,
    Set<UserRole>? role,
    String? query,
  }) {
    final statuses = status ?? _statusFilter;
    final roles = role ?? _roleFilter;
    if (statuses.isNotEmpty && !statuses.contains(user.status)) return false;
    if (roles.isNotEmpty && !roles.contains(user.role)) return false;
    final q = (query ?? _query).trim().toLowerCase();
    if (q.isNotEmpty) {
      final matches =
          user.fullName.toLowerCase().contains(q) ||
          user.alias.toLowerCase().contains(q) ||
          user.email.toLowerCase().contains(q) ||
          user.barangay.toLowerCase().contains(q) ||
          _repo.donorNumberFor(user).toLowerCase().contains(q);
      if (!matches) return false;
    }
    return true;
  }

  /// Faceted count for one option: the candidate replaces its own checklist
  /// (so every option in an open sheet stays selectable) while the other
  /// checklist and the search term stay applied.
  int _userCount({
    AccountStatus? status,
    UserRole? role,
    Iterable<AccountStatus>? statuses,
    Iterable<UserRole>? roles,
    String? query,
  }) {
    return _repo.users
        .where(
          (u) => _matchesUser(
            u,
            status: statuses?.toSet() ?? (status == null ? null : {status}),
            role: roles?.toSet() ?? (role == null ? null : {role}),
            query: query,
          ),
        )
        .length;
  }

  List<AppUser> get _users {
    return _repo.users.where((u) => _matchesUser(u)).toList();
  }

  bool get _hasUserFilters =>
      _query.trim().isNotEmpty ||
      _statusFilter.isNotEmpty ||
      _roleFilter.isNotEmpty;

  void _clearUserFilters() {
    _search.clear();
    setState(() {
      _query = '';
      _statusFilter = <AccountStatus>{};
      _roleFilter = <UserRole>{};
    });
  }

  /// Self-service and privilege escalation guard.
  ///
  /// A staff account must never be able to suspend, warn, verify or record a
  /// donation for itself, another staff account, or an admin. An admin can
  /// manage staff and community accounts but still cannot act on itself.
  bool _canManage(AppUser user) {
    if (user.id == widget.currentUser.id) return false;
    switch (widget.currentUser.role) {
      case UserRole.admin:
        return true;
      case UserRole.staff:
        return user.role == UserRole.user ||
            user.role == UserRole.donor ||
            user.role == UserRole.recipient;
      case UserRole.user:
      case UserRole.donor:
      case UserRole.recipient:
        return false;
    }
  }

  String? _protectedLabel(AppUser user) {
    if (user.id == widget.currentUser.id) return 'This is you';
    if (!_canManage(user)) return 'Protected';
    return null;
  }

  /// Walk-in account creation.
  ///
  /// Every field is a fixed choice or an obvious text box, matching the same
  /// registration data. Role options follow the privilege rules: staff may
  /// create community accounts, and only an admin sees the staff option.
  void _showCreateUserDialog(BuildContext context) {
    final actor = _repo.userById(widget.currentUser.id) ?? widget.currentUser;
    final formKey = GlobalKey<FormState>();
    final firstNameController = TextEditingController();
    final middleNameController = TextEditingController();
    final lastNameController = TextEditingController();
    final aliasController = TextEditingController();
    final emailController = TextEditingController();
    final phoneController = TextEditingController();
    final weightController = TextEditingController();

    var role = UserRole.donor;
    var barangay = DigosBarangays.all.first;
    BloodType? bloodType;
    DateTime? birthDate;
    String? error;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final isDonor = role == UserRole.donor;
          return AlertDialog(
            title: const Text('Create account'),
            content: SizedBox(
              width: 460,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'For walk-in donors and patient representatives. '
                        'TABANG generates a temporary password and shows it '
                        'once for you to hand over.',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.5,
                          color: context.textMuted,
                        ),
                      ),
                      const SizedBox(height: TabangSpace.lg),
                      TabangDropdown<UserRole>(
                        initialValue: role,
                        decoration: const InputDecoration(labelText: 'Role'),
                        items: [
                          const DropdownMenuItem(
                            value: UserRole.donor,
                            child: Text('Voluntary Donor'),
                          ),
                          const DropdownMenuItem(
                            value: UserRole.recipient,
                            child: Text('Recipient / Patient Representative'),
                          ),
                          if (actor.role == UserRole.admin)
                            const DropdownMenuItem(
                              value: UserRole.staff,
                              child: Text('Clinical Personnel'),
                            ),
                        ],
                        onChanged: (v) => setDialogState(() {
                          role = v ?? UserRole.donor;
                          error = null;
                        }),
                      ),
                      const SizedBox(height: TabangSpace.md),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: firstNameController,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'First name',
                              ),
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Enter the first name'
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
                                  ? 'Enter the last name'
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
                          helperText: 'Leave blank if none',
                        ),
                      ),
                      const SizedBox(height: TabangSpace.md),
                      TextFormField(
                        controller: aliasController,
                        decoration: const InputDecoration(
                          labelText: 'Nickname (public)',
                          helperText: 'Choose a unique name for others to see.',
                        ),
                        validator: (v) {
                          final alias = v?.trim() ?? '';
                          if (alias.length < 2) return 'Choose a nickname';
                          final middle = middleNameController.text.trim();
                          final fullName = [
                            firstNameController.text.trim(),
                            if (middle.isNotEmpty) middle,
                            lastNameController.text.trim(),
                          ].where((part) => part.isNotEmpty).join(' ');
                          if (alias.toLowerCase() == fullName.toLowerCase()) {
                            return 'Use a nickname, not the full name';
                          }
                          if (_repo.isAliasTaken(alias)) {
                            return 'That nickname is already taken';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: TabangSpace.md),
                      TextFormField(
                        controller: emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                        ),
                        validator: (v) =>
                            RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                                .hasMatch(v?.trim() ?? '')
                            ? null
                            : 'Enter a valid email',
                      ),
                      const SizedBox(height: TabangSpace.md),
                      TextFormField(
                        controller: phoneController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Contact number',
                        ),
                        validator: (v) => (v == null || v.trim().length < 7)
                            ? 'Enter a contact number'
                            : null,
                      ),
                      const SizedBox(height: TabangSpace.md),
                      TabangDropdown<String>(
                        initialValue: barangay,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Barangay',
                        ),
                        items: DigosBarangays.all
                            .map(
                              (b) => DropdownMenuItem(value: b, child: Text(b)),
                            )
                            .toList(),
                        onChanged: (v) =>
                            setDialogState(() => barangay = v ?? barangay),
                      ),
                      if (isDonor) ...[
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
                          onChanged: (v) => setDialogState(() => bloodType = v),
                          validator: (v) =>
                              v == null ? 'Select the blood type' : null,
                        ),
                        const SizedBox(height: TabangSpace.md),
                        TextFormField(
                          readOnly: true,
                          decoration: const InputDecoration(
                            labelText: 'Birth date',
                            suffixIcon: Icon(Icons.event_outlined, size: 18),
                          ),
                          controller: TextEditingController(
                            text: birthDate == null
                                ? ''
                                : formatDate(birthDate!),
                          ),
                          onTap: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: dialogContext,
                              initialDate: DateTime(
                                now.year - 25,
                                now.month,
                                now.day,
                              ),
                              firstDate: DateTime(now.year - 100),
                              lastDate: now,
                            );
                            if (picked != null) {
                              setDialogState(() => birthDate = picked);
                            }
                          },
                          validator: (_) => birthDate == null
                              ? 'Select the birth date'
                              : null,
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
                            final weight = double.tryParse(v?.trim() ?? '');
                            if (weight == null || weight < 20 || weight > 300) {
                              return 'Enter a weight between 20 and 300 kg';
                            }
                            return null;
                          },
                        ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: TabangSpace.md),
                        Text(
                          error!,
                          style: const TextStyle(
                            fontSize: 13,
                            color: TabangColors.danger,
                          ),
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
                onPressed: () async {
                  if (!formKey.currentState!.validate()) return;
                  final result = AccountApi.instance.connected
                      ? await AccountApi.instance.createManaged({
                          'firstName': firstNameController.text.trim(),
                          'middleName': middleNameController.text.trim(),
                          'lastName': lastNameController.text.trim(),
                          'alias': aliasController.text.trim(),
                          'email': emailController.text.trim(),
                          'phone': phoneController.text.trim(),
                          'barangay': barangay,
                          'role': role,
                          'bloodType': isDonor ? bloodType : null,
                          'birthDate': isDonor ? birthDate : null,
                          'weightKg': isDonor
                              ? double.tryParse(weightController.text.trim())
                              : null,
                        })
                      : AuthService.instance.adminCreateUser(
                          actorId: actor.id,
                          firstName: firstNameController.text.trim(),
                          middleName: middleNameController.text.trim(),
                          lastName: lastNameController.text.trim(),
                          alias: aliasController.text.trim(),
                          email: emailController.text.trim(),
                          phone: phoneController.text.trim(),
                          barangay: barangay,
                          role: role,
                          bloodType: isDonor ? bloodType : null,
                          birthDate: isDonor ? birthDate : null,
                          weightKg: isDonor
                              ? double.tryParse(weightController.text.trim())
                              : null,
                        );
                  if (!dialogContext.mounted || !context.mounted) return;
                  if (!result.ok) {
                    setDialogState(() => error = result.error);
                    return;
                  }
                  Navigator.pop(dialogContext);
                  _showCredentialsDialog(context, result);
                },
                child: const Text('Create account'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showCredentialsDialog(BuildContext context, ManagedUserResult result) {
    final user = result.user!;
    final credentials =
        'Email: ${user.email}\nTemporary password: ${result.password}';

    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Account created'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${user.fullName} · ${user.alias}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: TabangSpace.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(TabangSpace.md),
                decoration: BoxDecoration(
                  color: context.surfaceAlt,
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: SelectableText(
                  credentials,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.6,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(height: TabangSpace.sm),
              Text(
                'This password is shown once and is stored only as a hash. '
                'Ask the user to change it after signing in.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: context.textMuted,
                ),
              ),
            ],
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: credentials));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const TabangSnackBar(content: Text('Credentials copied.')),
                );
              }
            },
            icon: const Icon(Icons.copy_all_outlined, size: 16),
            label: const Text('Copy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    // Accounts and Moderation are two tabs of one destination: staff discipline
    // an account where they see it, so the moderation queue no longer needs its
    // own sidebar entry.
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            context.pagePadding.left,
            context.pagePadding.top,
            context.pagePadding.right,
            TabangSpace.sm,
          ),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.people_outline, size: 16),
                  label: Text('Accounts', softWrap: false),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.gavel_outlined, size: 16),
                  label: Text('Moderation', softWrap: false),
                ),
              ],
              selected: {_section},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  setState(() => _section = selection.first),
            ),
          ),
        ),
        Expanded(
          child: _section == 0
              ? _buildAccounts(context, users)
              : ChatModerationPage(
                  currentUser: widget.currentUser,
                  embedded: true,
                ),
        ),
      ],
    );
  }

  Widget _buildAccounts(BuildContext context, List<AppUser> users) {
    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              const heading = Row(
                children: [
                  Flexible(
                    child: PageHeader(
                      title: 'User management',
                      subtitle: 'Verify donors, issue warnings and manage account standing.',
                    ),
                  ),
                  SizedBox(width: TabangSpace.xs),
                  HelpTip(
                    title: 'User filters',
                    message:
                        'Search matches the account name, public alias, email, '
                        'barangay or donor number.\n\n'
                        'Status separates unverified, verified, warned and suspended '
                        'accounts. Role separates community users, donors, recipients, '
                        'staff and admins.\n\n'
                        'Choose one or more statuses or roles. Counts beside each '
                        'option show how many accounts match the other active '
                        'filters and the search.',
                  ),
                ],
              );
              final create = FilledButton.icon(
                onPressed: () => _showCreateUserDialog(context),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 16),
                label: const Text('Create user'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TabangSpace.lg,
                  ),
                ),
              );
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              if (constraints.maxWidth < 350 * scale) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading,
                    const SizedBox(height: TabangSpace.md),
                    create,
                  ],
                );
              }
              return Row(
                children: [
                  const Expanded(child: heading),
                  const SizedBox(width: TabangSpace.sm),
                  create,
                ],
              );
            },
          ),
          const SizedBox(height: TabangSpace.lg),

          // Donor registrations submitted from Donor Hub. They are a different
          // queue from account status: the applicant is already a user, staff
          // just has to verify the blood card before they can donate.
          if (_repo.openDonorApplications.isNotEmpty) ...[
            _buildApplicationsCard(context, _repo.openDonorApplications),
            const SizedBox(height: TabangSpace.lg),
          ],

          TabangFilterBar(
            search: TextField(
              key: const ValueKey('userSearch'),
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                hintText: 'Name, alias, email, barangay or donor no.',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 17),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          _search.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
            ),
            trailing: _hasUserFilters
                ? TextButton.icon(
                    key: const ValueKey('userClearFilters'),
                    onPressed: _clearUserFilters,
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                    label: const Text('Clear filters'),
                  )
                : null,
            minFilterWidth: 150,
            maxFilterWidth: context.isPhone ? double.infinity : 280,
            filters: [
              TabangChecklist<AccountStatus>(
                key: const ValueKey('userStatusFilter'),
                label: 'Status',
                title: 'Show by account status',
                allLabel: 'All statuses',
                style: TextStyle(fontSize: 13.5, color: context.textColor),
                options: [
                  for (final s in AccountStatus.values)
                    TabangChecklistOption(value: s, label: s.label),
                ],
                selected: _statusFilter,
                resultCount: _userCount(
                  statuses: _statusFilter,
                  roles: _roleFilter,
                ),
                countFor: (value) =>
                    _userCount(status: value, roles: _roleFilter),
                onChanged: (value) => setState(() {
                  _statusFilter = value;
                }),
              ),
              TabangChecklist<UserRole>(
                key: const ValueKey('userRoleFilter'),
                label: 'Role',
                title: 'Show by role',
                allLabel: 'All roles',
                style: TextStyle(fontSize: 13.5, color: context.textColor),
                options: [
                  for (final r in UserRole.values)
                    TabangChecklistOption(value: r, label: r.label),
                ],
                selected: _roleFilter,
                resultCount: _userCount(
                  statuses: _statusFilter,
                  roles: _roleFilter,
                ),
                countFor: (value) =>
                    _userCount(role: value, statuses: _statusFilter),
                onChanged: (value) => setState(() {
                  _roleFilter = value;
                }),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.lg),

          if (users.isEmpty)
            const EmptyState(
              icon: Icons.people_outline,
              title: 'No users match these filters',
            )
          else
            ...users.map(
              (u) => Padding(
                padding: const EdgeInsets.only(bottom: TabangSpace.md),
                child: _buildUserCard(context, u),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildApplicationsCard(
    BuildContext context,
    List<DonorApplication> applications,
  ) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.how_to_reg_outlined,
                size: 18,
                color: TabangColors.crimson,
              ),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Text(
                  'Donor registrations awaiting staff',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: context.textColor,
                  ),
                ),
              ),
              StatusPill(
                '${applications.length}',
                tone: Tone.warning,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'These users already have accounts. Verifying the blood card is '
            'what lets them donate and appear in the directory. Interview them '
            'and complete the screening before verifying.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: context.textMuted,
            ),
          ),
          const SizedBox(height: TabangSpace.md),
          for (final application in applications)
            _applicationRow(context, application),
        ],
      ),
    );
  }

  Widget _applicationRow(BuildContext context, DonorApplication application) {
    final user = _repo.userById(application.userId);

    return Container(
      margin: const EdgeInsets.only(bottom: TabangSpace.sm),
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BloodTypeChip(user?.bloodType ?? BloodType.oPos, size: 30),
              const SizedBox(width: TabangSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user?.fullName ?? application.userId,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    Text(
                      '${user?.alias ?? ''} · form ${application.id} · '
                      '${formatRelative(application.submittedAt)}',
                      style: TextStyle(fontSize: 13, color: context.textMuted),
                    ),
                  ],
                ),
              ),
              StatusPill(
                application.status.label,
                tone:
                    application.status ==
                        DonorApplicationStatus.documentsRequested
                    ? Tone.info
                    : Tone.warning,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            application.hasExistingCard
                ? 'Already has a PRC donor card'
                      '${application.cardNumber == null ? '' : ' · ${application.cardNumber}'}'
                      ' — verify the card on site'
                : 'Needs a new donor card — full first-time process on site',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: context.textMuted,
            ),
          ),
          if (application.preferredVisit != null)
            Text(
              'Plans to visit ${formatDate(application.preferredVisit!)}',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: context.textMuted,
              ),
            ),
          if (application.note != null && application.note!.isNotEmpty)
            Text(
              'Note: ${application.note}',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: context.textMuted,
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: TabangSpace.md,
            runSpacing: TabangSpace.md,
            children: [
              FilledButton.icon(
                onPressed: () => _decideApplication(
                  context,
                  application,
                  DonorApplicationStatus.verified,
                  note: 'Verified at the chapter.',
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(
                    horizontal: TabangSpace.md,
                  ),
                ),
                icon: const Icon(Icons.verified_outlined, size: 17),
                label: const Text('Verify donor'),
              ),
              OutlinedButton.icon(
                onPressed: () => _decideApplication(
                  context,
                  application,
                  DonorApplicationStatus.documentsRequested,
                  note: 'Please present your ID and complete the screening.',
                  requestedDocuments: kDonorRequirements,
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(
                    horizontal: TabangSpace.md,
                  ),
                ),
                icon: const Icon(Icons.request_page_outlined, size: 17),
                label: const Text('Request documents'),
              ),
              TextButton.icon(
                onPressed: () => _showApplicationDetails(context, application),
                icon: const Icon(Icons.article_outlined, size: 17),
                label: const Text('View form'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _decideApplication(
    BuildContext context,
    DonorApplication application,
    DonorApplicationStatus status, {
    String? note,
    List<String>? requestedDocuments,
  }) {
    _repo.setDonorApplicationStatus(
      application.userId,
      status,
      note: note,
      requestedDocuments: requestedDocuments,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          status == DonorApplicationStatus.verified
              ? 'Donor verified. They can donate from their next eligible date.'
              : 'Applicant notified: ${status.label.toLowerCase()}.',
        ),
      ),
    );
  }

  void _showApplicationDetails(
    BuildContext context,
    DonorApplication application,
  ) {
    final user = _repo.userById(application.userId);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Donor form ${application.id}'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _applicationDetail(
                  dialogContext,
                  'Applicant',
                  user?.fullName ?? application.userId,
                ),
                _applicationDetail(dialogContext, 'Alias', user?.alias ?? '—'),
                _applicationDetail(
                  dialogContext,
                  'Barangay',
                  user?.barangay ?? '—',
                ),
                _applicationDetail(
                  dialogContext,
                  'Blood type',
                  user?.bloodType?.label ?? 'Not known yet',
                ),
                _applicationDetail(
                  dialogContext,
                  'Donor card',
                  application.hasExistingCard
                      ? 'Has a card'
                            '${application.cardNumber == null ? '' : ' · ${application.cardNumber}'}'
                      : 'Needs a new card',
                ),
                _applicationDetail(
                  dialogContext,
                  'Planned visit',
                  application.preferredVisit == null
                      ? 'Not set'
                      : formatDate(application.preferredVisit!),
                ),
                if (application.note != null && application.note!.isNotEmpty)
                  _applicationDetail(
                    dialogContext,
                    'Applicant note',
                    application.note!,
                  ),
                _applicationDetail(
                  dialogContext,
                  'Submitted',
                  formatRelative(application.submittedAt),
                ),
                _applicationDetail(
                  dialogContext,
                  'Status',
                  application.status.label,
                ),
                const SizedBox(height: 8),
                Text(
                  'Medical data is collected on the PRC interview sheet at the '
                  'chapter — the app deliberately does not store it.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    color: dialogContext.textMuted,
                  ),
                ),
                if (application.requestedDocuments.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Requested documents',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: dialogContext.textColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final document in application.requestedDocuments)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '• $document',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: dialogContext.textMuted,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
        actionsAlignment: MainAxisAlignment.spaceBetween,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _decideApplication(
                context,
                application,
                DonorApplicationStatus.rejected,
                note: 'Not accepted at this time.',
              );
            },
            child: const Text(
              'Not accepted',
              style: TextStyle(color: TabangColors.danger),
            ),
          ),
        ],
      ),
    );
  }

  Widget _applicationDetail(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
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

  Widget _buildUserCard(BuildContext context, AppUser user) {
    final eligibility = EligibilityEngine.evaluate(user);
    final isDonor = user.role == UserRole.donor;
    final factsStyle = TextStyle(fontSize: 14, color: context.textMuted);

    // Mirrors RequestListCard and DonorListCard: a 42 px rounded illustration,
    // the name and role on the first line, the account state pill at the top
    // right, then the facts, then one tidy footer of actions. The old card
    // stacked name, role, alias, contact and donor facts as five loose lines
    // and ended in a row of oversized buttons that did not match the
    // community cards.
    return SurfaceCard(
      padding: EdgeInsets.zero,
      onTap: () => _showUserDetails(context, user),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TabangSpace.lg,
              TabangSpace.lg,
              TabangSpace.lg,
              0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: TabangPhoto(
                      user.photoAsset,
                      semanticLabel: '${user.alias} profile illustration',
                      creditLabel: user.alias,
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
                        user.fullName,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: context.textColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: TabangSpace.sm,
                        runSpacing: TabangSpace.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          StatusPill(user.role.label, dense: true),
                          Text(
                            user.alias,
                            style: TextStyle(
                              fontSize: 14,
                              color: context.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TabangSpace.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      StatusPill(
                        user.status.label,
                        tone: toneForAccount(user.status),
                        dense: true,
                      ),
                      if (user.warningCount > 0) ...[
                        const SizedBox(height: 4),
                        StatusPill(
                          '${user.warningCount} warning'
                          '${user.warningCount == 1 ? '' : 's'}',
                          tone: Tone.warning,
                          dense: true,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: TabangSpace.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TabangSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Icon(
                        Icons.mail_outline,
                        size: 15,
                        color: context.textMuted,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '${user.email} · ${user.barangay}',
                        style: factsStyle,
                      ),
                    ),
                  ],
                ),
                if (isDonor) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: TabangSpace.md,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Donor No. ${_repo.donorNumberFor(user)}',
                        key: ValueKey('userDonorNumber-${user.id}'),
                        style: factsStyle,
                      ),
                      if (user.bloodType != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.favorite_border,
                              size: 14,
                              color: TabangColors.crimson,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              user.bloodType!.label,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: TabangColors.crimson,
                              ),
                            ),
                          ],
                        ),
                      if (user.weightKg != null)
                        Text(
                          '${user.weightKg!.toStringAsFixed(user.weightKg! % 1 == 0 ? 0 : 1)} kg',
                          style: factsStyle,
                        ),
                      Text(
                        '${user.totalDonations} donations · '
                        'RBC: ${eligibility.summary}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: eligibility.isEligible
                              ? TabangColors.success
                              : context.textMuted,
                        ),
                      ),
                      if (user.lastDonationComponent != null)
                        Text(
                          'last: ${user.lastDonationComponent!.label}',
                          style: factsStyle,
                        ),
                    ],
                  ),
                ],
                if (user.suspensionReason != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Reason: ${user.suspensionReason}',
                    style: const TextStyle(
                      fontSize: 14,
                      color: TabangColors.danger,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: TabangSpace.md),
          Divider(height: 1, thickness: 1, color: context.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TabangSpace.lg,
              TabangSpace.md,
              TabangSpace.lg,
              TabangSpace.lg,
            ),
            child: _buildActions(context, user),
          ),
        ],
      ),
    );
  }

  Widget _buildActions(BuildContext context, AppUser user) {
    if (user.id == widget.currentUser.id) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: StatusPill('This is you', tone: Tone.neutral, dense: true),
      );
    }

    final protected = _protectedLabel(user);
    final isDonor = user.role == UserRole.donor;
    final canRecord =
        isDonor &&
        user.status != AccountStatus.suspended &&
        user.status != AccountStatus.unverified;

    final message = _messageButton(context, user);
    if (protected != null) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: TabangSpace.sm,
        runSpacing: TabangSpace.sm,
        children: [
          CardActionButton(
            label: 'Message',
            icon: Icons.chat_bubble_outline,
            expand: false,
            tooltip: 'Message ${user.alias}',
            onPressed: () => _openConversation(context, user),
          ),
          StatusPill(protected, dense: true),
        ],
      );
    }

    Widget? primary;
    if (canRecord) {
      primary = CardActionButton(
        label: 'Record donation',
        icon: Icons.bloodtype_outlined,
        onPressed: () => _recordDonation(context, user),
      );
    } else if (user.status == AccountStatus.unverified) {
      primary = CardActionButton(
        label: 'Verify',
        icon: Icons.verified_outlined,
        tone: CardActionTone.primary,
        onPressed: () => _repo.verifyUser(user.id),
      );
    }

    // One set of permissions drives both the desktop buttons and phone menu.
    // Warn and Suspend stay exclusively in Moderation.
    final more = <({String label, IconData icon, VoidCallback run})>[
      if (isDonor) ...[
        (
          label: 'Donation window',
          icon: Icons.event_repeat_outlined,
          run: () => _editDonationWindow(context, user),
        ),
        (
          label: 'Donation types',
          icon: Icons.category_outlined,
          run: () => _editDonationTypes(context, user),
        ),
      ],
      if (!user.role.isAdminSide &&
          user.status == AccountStatus.verified &&
          user.bloodCardVerified)
        (
          label: 'Unverify',
          icon: Icons.badge_outlined,
          run: () => _unverifyUser(context, user),
        ),
      if (user.warningCount > 0)
        (
          label: 'Remove warning',
          icon: Icons.undo,
          run: () => _removeLatestWarning(context, user),
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 720) {
          return Wrap(
            spacing: TabangSpace.sm,
            runSpacing: TabangSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              CardActionButton(
                label: 'Message',
                icon: Icons.chat_bubble_outline,
                expand: false,
                tooltip: 'Message ${user.alias}',
                onPressed: () => _openConversation(context, user),
              ),
              if (canRecord)
                CardActionButton(
                  label: 'Record donation',
                  icon: Icons.bloodtype_outlined,
                  expand: false,
                  onPressed: () => _recordDonation(context, user),
                )
              else if (user.status == AccountStatus.unverified)
                CardActionButton(
                  label: 'Verify',
                  icon: Icons.verified_outlined,
                  tone: CardActionTone.primary,
                  expand: false,
                  onPressed: () => _repo.verifyUser(user.id),
                ),
              for (final action in more)
                CardActionButton(
                  label: action.label,
                  icon: action.icon,
                  expand: false,
                  onPressed: action.run,
                ),
            ],
          );
        }
        // Keep the frequent actions visible, with the same trailing control
        // for account-specific edits regardless of how many are available.
        // The overflow menu is the same height as the action buttons and the
        // row centres children, so its icon lines up with their labels.
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final useIcon = primary != null && constraints.maxWidth < 330 * scale;
        return Row(
          children: [
            if (useIcon)
              IconButton.outlined(
                tooltip: 'Message ${user.alias}',
                onPressed: () => _openConversation(context, user),
                icon: const Icon(Icons.chat_bubble_outline, size: 17),
              )
            else
              Expanded(flex: 2, child: message),
            if (primary != null) ...[
              const SizedBox(width: TabangSpace.sm),
              Expanded(flex: 3, child: primary),
            ],
            if (more.isNotEmpty) ...[
              const SizedBox(width: TabangSpace.sm),
              PopupMenuButton<VoidCallback>(
                tooltip: 'More actions for ${user.alias}',
                icon: const Icon(Icons.more_horiz),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                onSelected: (run) => run(),
                itemBuilder: (context) => [
                  for (final action in more)
                    PopupMenuItem(
                      value: action.run,
                      child: Row(
                        children: [
                          Icon(action.icon, size: 17),
                          const SizedBox(width: TabangSpace.md),
                          Flexible(child: Text(action.label)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  /// Removes the newest warning from an account after a confirmation that shows
  /// exactly which message is being taken off and the new active count.
  Future<void> _removeLatestWarning(BuildContext context, AppUser user) async {
    final warnings = _repo.warningsFor(user.id);
    if (warnings.isEmpty) return;
    final latest = warnings.first;
    final next = (user.warningCount - 1).clamp(0, 3);
    final ok = await confirmAction(
      context,
      title: 'Remove a warning from ${user.alias}?',
      message:
          'The most recent warning is removed and the active count drops to '
          '$next of 3.'
          '${user.status == AccountStatus.suspended ? ' The warning suspension is lifted.' : ''}'
          '\n\nWarning ${latest.level}: ${latest.message}',
      confirmLabel: 'Remove warning',
    );
    if (!ok || !context.mounted) return;
    final removed = _repo.revokeWarning(
      user.id,
      actorId: widget.currentUser.id,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          removed
              ? 'Warning removed from ${user.alias}. '
                    'Active warnings: $next of 3.'
              : 'No warning could be removed.',
        ),
      ),
    );
  }

  Future<void> _unverifyUser(BuildContext context, AppUser user) async {
    final ok = await confirmAction(
      context,
      title: 'Unverify ${user.alias}?',
      message:
          'The blood card returns to the review queue and the account becomes '
          'Unverified. ${user.alias} will not appear in the donor directory or '
          'accept new requests until staff verify the card again.',
      confirmLabel: 'Unverify',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final changed = _repo.unverifyUser(user.id);
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          changed
              ? '${user.alias} returned to unverified review.'
              : 'Could not unverify ${user.alias}.',
        ),
        action: changed
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () => _repo.verifyUser(user.id),
              )
            : null,
      ),
    );
  }

  Widget _messageButton(BuildContext context, AppUser user) {
    return CardActionButton(
      label: 'Message',
      icon: Icons.chat_bubble_outline,
      onPressed: () => _openConversation(context, user),
    );
  }

  void _openConversation(BuildContext context, AppUser user) {
    final thread = _repo.startConversation(
      initiatorId: widget.currentUser.id,
      otherId: user.id,
    );
    if (thread == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const TabangSnackBar(
          content: Text(
            'That conversation cannot be opened. The account may be blocked.',
          ),
        ),
      );
      return;
    }

    // The shell owns the Messages tab: hand the thread over so the chat opens
    // there with the same UI staff get from the rail, instead of stacking a
    // second, differently framed chat screen on top of Users.
    final openInShell = widget.onOpenMessages;
    if (openInShell != null) {
      openInShell(thread.id);
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: Text('Message ${user.alias}'),
            leading: const BackButton(),
          ),
          body: TabangAnimatedBackground(
            intensity: 0.85,
            child: ChatPage(
              user: widget.currentUser,
              allowNewConversation: true,
              initialThreadId: thread.id,
            ),
          ),
        ),
      ),
    );
  }

  /// Staff-only detail sheet. Shows the full account record, including contact
  /// details and the live donation window, without exposing it to the directory.
  void _showUserDetails(BuildContext context, AppUser user) {
    final eligibility = EligibilityEngine.evaluate(user);
    final isDonor = user.role == UserRole.donor;
    final other = user.id == widget.currentUser.id;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final live = _repo.userById(user.id) ?? user;
          return AlertDialog(
            title: SelectionArea(
              child: Row(
                children: [
                  ClipOval(
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: TabangPhoto(
                        user.photoAsset,
                        semanticLabel: '${user.alias} profile photo',
                        creditLabel: user.alias,
                        fallbackIcon: Icons.person_outline,
                        fallbackIconSize: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: TabangSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user.fullName,
                          style: const TextStyle(fontSize: 15),
                        ),
                        Text(
                          '${user.alias} · ${user.role.label}',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w400,
                            color: dialogContext.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            content: SelectionArea(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 460,
                  maxHeight: 460,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          StatusPill(
                            user.status.label,
                            tone: toneForAccount(user.status),
                            dense: true,
                          ),
                          StatusPill(
                            user.role.label,
                            tone: Tone.neutral,
                            dense: true,
                          ),
                          if (live.warningCount > 0)
                            StatusPill(
                              '${live.warningCount} of 3 warnings',
                              tone: Tone.warning,
                              dense: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: TabangSpace.md),
                      _detailRow(dialogContext, 'Email', user.email),
                      _detailRow(dialogContext, 'Phone', user.phone),
                      _detailRow(dialogContext, 'Barangay', user.barangay),
                      _detailRow(
                        dialogContext,
                        'Registered',
                        formatDate(user.registeredOn),
                      ),
                      if (isDonor) ...[
                        const Divider(height: TabangSpace.xl),
                        _detailRow(
                          dialogContext,
                          'Donor No.',
                          _repo.donorNumberFor(user),
                        ),
                        _detailRow(
                          dialogContext,
                          'Blood type',
                          user.bloodType?.label ?? 'Not recorded',
                        ),
                        _detailRow(
                          dialogContext,
                          'Birth date',
                          user.birthDate == null
                              ? 'Not recorded'
                              : formatDate(user.birthDate!),
                        ),
                        _detailRow(
                          dialogContext,
                          'Weight',
                          user.weightKg == null
                              ? 'Not recorded'
                              : '${user.weightKg!.toStringAsFixed(0)} kg',
                        ),
                        _detailRow(
                          dialogContext,
                          'Donations',
                          '${user.totalDonations}',
                        ),
                        _detailRow(
                          dialogContext,
                          'Last donation',
                          user.lastDonationDate == null
                              ? 'None recorded'
                              : formatDate(user.lastDonationDate!),
                        ),
                        _detailRow(
                          dialogContext,
                          'Component',
                          user.lastDonationComponent?.label ?? 'Not recorded',
                        ),
                        _detailRow(
                          dialogContext,
                          'Blood card',
                          user.bloodCardVerified ? 'Verified' : 'Not verified',
                        ),
                        _detailRow(
                          dialogContext,
                          'Directory',
                          user.isAvailable ? 'Visible' : 'Hidden by donor',
                        ),
                        _detailRow(
                          dialogContext,
                          'Donation types',
                          user.allowedComponents == null
                              ? 'All types allowed'
                              : user.allowedComponents!
                                    .map((component) => component.label)
                                    .join(', '),
                        ),
                        _detailRow(
                          dialogContext,
                          'Eligibility',
                          eligibility.summary,
                        ),
                      ],
                      if (user.suspensionReason != null) ...[
                        const Divider(height: TabangSpace.xl),
                        _detailRow(
                          dialogContext,
                          'Suspension reason',
                          user.suspensionReason!,
                        ),
                      ],
                      ..._warningLines(
                        dialogContext,
                        live,
                        onChanged: () => setDialogState(() {}),
                      ),
                      const Divider(height: TabangSpace.xl),
                      Text(
                        'Recent activity',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: dialogContext.textColor,
                        ),
                      ),
                      const SizedBox(height: TabangSpace.sm),
                      ..._activityLines(dialogContext, user),
                      const SizedBox(height: TabangSpace.md),
                      Text(
                        'Contact details and this record are visible to chapter '
                        'staff and administrators only.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: dialogContext.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: TabangSpace.sm,
                runSpacing: TabangSpace.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => openMemberProfilePdf(context, live),
                    icon: Icon(
                      memberProfilePdfReady(live)
                          ? Icons.print_outlined
                          : Icons.visibility_outlined,
                      size: 16,
                    ),
                    label: Text(memberProfilePrintLabel(live)),
                  ),
                  if (!other) ...[
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        _openConversation(context, user);
                      },
                      icon: const Icon(Icons.chat_bubble_outline, size: 16),
                      label: const Text('Message'),
                    ),
                    if (!user.role.isAdminSide &&
                        user.status == AccountStatus.verified &&
                        user.bloodCardVerified)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _unverifyUser(context, user);
                        },
                        icon: const Icon(Icons.badge_outlined, size: 16),
                        label: const Text('Unverify'),
                      ),
                    if (isDonor)
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          _editDonationWindow(context, user);
                        },
                        icon: const Icon(Icons.event_repeat_outlined, size: 16),
                        label: const Text('Donation window'),
                      ),
                  ],
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// Staff-facing warning history inside the account record, with a control to
  /// remove a specific warning. Removing one steps the active ladder down, so a
  /// warning issued by mistake does not sit on the account forever.
  List<Widget> _warningLines(
    BuildContext context,
    AppUser user, {
    required VoidCallback onChanged,
  }) {
    final warnings = _repo.warningsFor(user.id);
    if (warnings.isEmpty) return const [];
    return [
      const Divider(height: TabangSpace.xl),
      Text(
        'Moderation warnings · ${user.warningCount} of 3 active',
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w700,
          color: context.textColor,
        ),
      ),
      const SizedBox(height: TabangSpace.sm),
      for (final warning in warnings)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: TabangSpace.sm),
          padding: const EdgeInsets.all(TabangSpace.sm),
          decoration: BoxDecoration(
            color: context.warningBg,
            borderRadius: BorderRadius.circular(TabangRadius.xs),
            border: Border.all(
              color: TabangColors.warning.withValues(alpha: 0.28),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Warning ${warning.level} of 3',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () =>
                        _revokeWarning(context, user, warning, onChanged),
                    icon: const Icon(Icons.undo, size: 15),
                    label: const Text('Remove'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                  ),
                ],
              ),
              Text(
                warning.message,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${warning.issuedByAlias} · ${formatDateTime(warning.issuedAt)}',
                style: TextStyle(fontSize: 12, color: context.textMuted),
              ),
            ],
          ),
        ),
    ];
  }

  void _revokeWarning(
    BuildContext context,
    AppUser user,
    AccountWarning warning,
    VoidCallback onChanged,
  ) {
    final next = (user.warningCount - 1).clamp(0, 3);
    final removed = _repo.revokeWarning(
      warning.userId,
      warningId: warning.id,
      actorId: widget.currentUser.id,
    );
    if (!removed) return;
    onChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          'Warning ${warning.level} removed from ${user.alias}. '
          'Active warnings: $next of 3.',
        ),
      ),
    );
  }

  List<Widget> _activityLines(BuildContext context, AppUser user) {
    final events = _repo.activityFor(user.id).take(4).toList(growable: false);
    if (events.isEmpty) {
      return [
        Text(
          'No recorded activity yet.',
          style: TextStyle(fontSize: 13, color: context.textMuted),
        ),
      ];
    }
    return [
      for (final event in events)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.history, size: 14, color: context.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: event.summary,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.textColor,
                        ),
                      ),
                      TextSpan(
                        text: ' · ${formatRelative(event.at)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: context.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _detailRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: context.textMuted),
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

  void _editDonationWindow(BuildContext context, AppUser user) {
    var date = user.lastDonationDate ?? DateTime.now();
    var component = user.lastDonationComponent ?? BloodComponent.packedRbc;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Donation window · ${user.alias}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Use this after a transfusion or late data entry. It moves '
                  'the cooldown anchor without counting another donation.',
                  style: TextStyle(fontSize: 13.5, height: 1.5),
                ),
                const SizedBox(height: TabangSpace.md),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: dialogContext,
                      initialDate: date,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null) {
                      setDialogState(() => date = picked);
                    }
                  },
                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text('Last donation: ${formatDate(date)}'),
                ),
                const SizedBox(height: TabangSpace.sm),
                TabangDropdown<BloodComponent>(
                  initialValue: component,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Component donated',
                  ),
                  items: BloodComponent.values
                      .map(
                        (c) => DropdownMenuItem(value: c, child: Text(c.label)),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => component = value ?? component),
                ),
                const SizedBox(height: TabangSpace.sm),
                Text(
                  '${EligibilityEngine.cooldownFor(component)}-day cooldown '
                  'applies to ${component.label.toLowerCase()}.',
                  style: TextStyle(
                    fontSize: 12,
                    color: dialogContext.textMuted,
                  ),
                ),
              ],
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
                _repo.updateDonationWindow(
                  user.id,
                  lastDonationDate: date,
                  component: component,
                );
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  TabangSnackBar(
                    content: Text('Donation window updated for ${user.alias}.'),
                  ),
                );
              },
              child: const Text('Update window'),
            ),
          ],
        ),
      ),
    );
  }

  /// Staff decide which components a donor may give. Selecting everything
  /// clears the limit; the donor's Donor Hub then locks the components that
  /// were turned off.
  void _editDonationTypes(BuildContext context, AppUser user) {
    final current =
        user.allowedComponents ??
        List<BloodComponent>.of(BloodComponent.values);
    final selected = <BloodComponent>{...current};

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Donation types · ${user.alias}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose the components this donor may give. Everything else '
                  'is shown as unavailable in their Donor Hub eligibility and '
                  'is excluded from matching.',
                  style: TextStyle(fontSize: 13.5, height: 1.5),
                ),
                const SizedBox(height: TabangSpace.xs),
                for (final component in BloodComponent.values)
                  CheckboxListTile(
                    value: selected.contains(component),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      component.label,
                      style: const TextStyle(fontSize: 14),
                    ),
                    onChanged: (on) => setDialogState(() {
                      if (on == true) {
                        selected.add(component);
                      } else if (selected.length > 1) {
                        // Keep at least one type open: an empty list would
                        // silently lock the donor out of every donation.
                        selected.remove(component);
                      }
                    }),
                  ),
                Text(
                  selected.length == BloodComponent.values.length
                      ? 'All types allowed — no staff limit.'
                      : 'Limited to ${selected.length} of '
                            '${BloodComponent.values.length} types.',
                  style: TextStyle(
                    fontSize: 12,
                    color: dialogContext.textMuted,
                  ),
                ),
              ],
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
                final ok = _repo.setDonorComponents(
                  user.id,
                  components: selected.toList(),
                  actorId: widget.currentUser.id,
                );
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  TabangSnackBar(
                    content: Text(
                      ok
                          ? 'Donation types updated for ${user.alias}.'
                          : 'Could not update the donation types.',
                    ),
                  ),
                );
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _recordDonation(BuildContext context, AppUser user) {
    var component = BloodComponent.packedRbc;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Record donation for ${user.fullName}?'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This records a completed donation today, increments the '
                  'donation count and starts the component-specific cooldown. '
                  'It does not change blood-bank inventory. Add the unit '
                  'separately in inventory management.',
                  style: TextStyle(fontSize: 13.5, height: 1.55),
                ),
                const SizedBox(height: TabangSpace.md),
                TabangDropdown<BloodComponent>(
                  initialValue: component,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Component donated',
                  ),
                  items: BloodComponent.values
                      .map(
                        (c) => DropdownMenuItem(value: c, child: Text(c.label)),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setDialogState(() => component = v ?? component),
                ),
                const SizedBox(height: TabangSpace.sm),
                Text(
                  '${EligibilityEngine.cooldownFor(component)}-day cooldown '
                  'will apply to ${component.label.toLowerCase()}.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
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
                _repo.recordDonation(user.id, component: component);
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(
                  TabangSnackBar(
                    content: Text(
                      'Donation recorded for ${user.alias}. Cooldown updated.',
                    ),
                  ),
                );
              },
              child: const Text('Record donation'),
            ),
          ],
        ),
      ),
    );
  }

  /// A warning is a recorded moderation decision, not a repeatable tap.
  /// Staff enter the reason, the count is capped at three, and the account is
  /// suspended automatically on the third. Suspended accounts cannot be warned
  /// again until they are reinstated, which resets the count.
}
