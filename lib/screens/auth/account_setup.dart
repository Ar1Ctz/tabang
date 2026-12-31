import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/animated_background.dart';
import '../../widgets/avatar_picker.dart';
import '../../widgets/common.dart';
import '../../widgets/layout.dart';
import '../../widgets/onboarding.dart';
import '../../widgets/photo.dart';
import '../../widgets/tabang_dropdown.dart';

/// First-run "Get started" screen for a brand-new account.
///
/// Every account created in TABANG — email registration or Google — lands
/// here before the Home feed. It collects the public picture, the nickname,
/// the Digos barangay and two privacy choices, then marks onboarding complete
/// so the root router swaps in the community shell.
class AccountSetup extends StatefulWidget {
  const AccountSetup({super.key, required this.user});
  final AppUser user;
  @override
  State<AccountSetup> createState() => _AccountSetupState();
}

class _AccountSetupState extends State<AccountSetup> {
  final _repo = TabangRepository.instance;
  late String _photo = widget.user.photoAsset ?? avatarPath(1);
  late bool _share = widget.user.shareBarangay;
  late bool _notify = widget.user.notifyRequests;
  late String? _barangay = widget.user.barangay.isEmpty
      ? null
      : widget.user.barangay;
  late final _alias = TextEditingController(text: widget.user.alias);
  final _form = GlobalKey<FormState>();
  late final _first = TextEditingController();
  late final _last = TextEditingController();
  late final _phone = TextEditingController();
  bool get _needsDetails => widget.user.barangay.isEmpty;

  @override
  void dispose() {
    _alias.dispose();
    _first.dispose();
    _last.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _choosePicture() async {
    final photo = await pickAvatar(context, widget.user, initial: _photo);
    if (mounted && photo != null) {
      setState(() => _photo = photo);
    }
  }

  void _save() {
    final valid = _form.currentState?.validate() ?? false;
    if (!valid) return;
    if (_barangay == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const TabangSnackBar(
          content: Text('Choose your barangay in Digos City.'),
        ),
      );
      return;
    }
    _repo.updateUser(
      widget.user.copyWith(
        firstName: _needsDetails ? _first.text.trim() : null,
        lastName: _needsDetails ? _last.text.trim() : null,
        phone: _needsDetails ? _phone.text.trim() : null,
        photoAsset: _photo,
        alias: _alias.text.trim(),
        barangay: _barangay,
        shareBarangay: _share,
        notifyRequests: _notify,
        onboardingCompleted: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final firstName = user.firstName.trim();
    final greeting = firstName.isEmpty ? 'there' : firstName;
    return Scaffold(
      body: TabangAnimatedBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                context.isPhone ? 16 : 24,
                18,
                context.isPhone ? 16 : 24,
                28,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Material(
                  type: MaterialType.transparency,
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildBrandRow(context),
                        const SizedBox(height: 14),
                        _buildHero(context, greeting),
                        const SizedBox(height: 14),
                        if (_needsDetails) ...[
                          _buildDetailsCard(context),
                          const SizedBox(height: 12),
                        ],
                        _buildProfileCard(context),
                        const SizedBox(height: 12),
                        _buildPrivacyCard(context),
                        const SizedBox(height: 12),
                        _buildNextStepNote(context),
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _save,
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 19,
                            ),
                            label: const Text('Save and continue'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        // The quick guide used to be a tiny text link lost
                        // beside "Sign out". It now sits on its own row as a
                        // full-width outlined button so a new account can
                        // preview the walkthrough before saving.
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: () => showWelcomeGuide(
                              context,
                              user,
                              markSeen: false,
                            ),
                            icon: const Icon(
                              Icons.menu_book_outlined,
                              size: 19,
                            ),
                            label: const Text('Quick guide'),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Center(
                          child: TextButton(
                            onPressed: _repo.signOut,
                            child: const Text('Sign out'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrandRow(BuildContext context) {
    return Row(
      children: [
        const TabangLogo(size: 40),
        const SizedBox(width: kTabangWordmarkGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'TABANG',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.3,
                  color: context.textColor,
                ),
              ),
              const PhotoCredit('assets/branding/app_icon.png'),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: context.isDark
                ? TabangColors.crimson.withValues(alpha: 0.22)
                : TabangColors.crimsonSoft,
            borderRadius: BorderRadius.circular(TabangRadius.pill),
          ),
          child: Text(
            'Account setup',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: context.isDark
                  ? const Color(0xFFFFDAD4)
                  : TabangColors.crimsonDark,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHero(BuildContext context, String greeting) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [TabangColors.crimsonDark, TabangColors.crimson],
        ),
        boxShadow: [
          BoxShadow(
            color: TabangColors.crimsonDark.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        child: Stack(
          children: [
            // Soft decorative circles keep the banner from reading as a flat
            // red slab without pulling attention away from the avatar.
            Positioned(
              right: -36,
              top: -46,
              child: Container(
                width: 170,
                height: 170,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.07),
                ),
              ),
            ),
            Positioned(
              left: -24,
              bottom: -54,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.05),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    'Welcome, $greeting',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: Colors.white.withValues(alpha: 0.88),
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Get started',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: Colors.white,
                      height: 1.12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Choose how people in Digos City will see you.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Semantics(
                    button: true,
                    label: 'Change profile picture',
                    child: InkWell(
                      onTap: _choosePicture,
                      customBorder: const CircleBorder(),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.28),
                            ),
                            child: ClipOval(
                              child: TabangPhoto(
                                _photo,
                                width: 92,
                                height: 92,
                                semanticLabel: 'Your public picture',
                                creditLabel: 'Your avatar',
                              ),
                            ),
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: TabangColors.crimson,
                                  width: 2,
                                ),
                              ),
                              child: const Icon(
                                Icons.photo_camera_outlined,
                                size: 17,
                                color: TabangColors.crimsonDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton.icon(
                    onPressed: _choosePicture,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.14),
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.55),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    icon: const Icon(Icons.face_retouching_natural, size: 18),
                    label: const Text('Choose avatar or upload photo'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionCard(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: context.isDark
                      ? TabangColors.crimson.withValues(alpha: 0.22)
                      : TabangColors.crimsonSoft,
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: context.isDark
                      ? const Color(0xFFFFB4A8)
                      : TabangColors.crimson,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: context.textColor,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: context.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }

  Widget _buildDetailsCard(BuildContext context) {
    return _sectionCard(
      context,
      icon: Icons.badge_outlined,
      title: 'Complete your details',
      subtitle: 'Only the chapter sees these. Other members see your nickname.',
      children: [
        for (final field in [
          (_first, 'First name', TextInputType.name),
          (_last, 'Last name', TextInputType.name),
          (_phone, 'Contact number', TextInputType.phone),
        ]) ...[
          TextFormField(
            controller: field.$1,
            keyboardType: field.$3,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: field.$2),
            validator: (s) =>
                s == null || s.trim().isEmpty ? 'Complete this field' : null,
          ),
          const SizedBox(height: TabangSpace.md),
        ],
      ],
    );
  }

  Widget _buildProfileCard(BuildContext context) {
    final user = widget.user;
    return _sectionCard(
      context,
      icon: Icons.person_outline,
      title: 'Your public profile',
      subtitle: 'What other members see on requests, chats and the donor map.',
      children: [
        TextFormField(
          controller: _alias,
          decoration: const InputDecoration(
            labelText: 'Public nickname',
            prefixIcon: Icon(Icons.alternate_email, size: 18),
            helperText: 'Never use your full name or real contact details',
          ),
          maxLength: 60,
          validator: (value) {
            final clean = value?.trim() ?? '';
            if (clean.length < 2 ||
                clean.toLowerCase() ==
                    (_needsDetails
                            ? '${_first.text.trim()} ${_last.text.trim()}'
                            : user.fullName)
                        .toLowerCase()) {
              return 'Use a nickname different from your full name.';
            }
            if (_repo.isAliasTaken(clean, exceptUserId: user.id)) {
              return 'This nickname is taken.';
            }
            return null;
          },
        ),
        const SizedBox(height: 4),
        TabangDropdown<String>(
          initialValue: _barangay,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Barangay in Digos City',
            prefixIcon: Icon(Icons.location_on_outlined, size: 18),
          ),
          items: [
            for (final b in DigosBarangays.all)
              DropdownMenuItem(value: b, child: Text(b)),
          ],
          validator: (b) => b == null ? 'Choose your barangay' : null,
          onChanged: (b) => setState(() => _barangay = b),
        ),
      ],
    );
  }

  Widget _buildPrivacyCard(BuildContext context) {
    return _sectionCard(
      context,
      icon: Icons.shield_outlined,
      title: 'Privacy choices',
      subtitle: 'You can change both later in Settings.',
      children: [
        _switchRow(
          context,
          icon: Icons.place_outlined,
          title: 'Show my barangay to others',
          detail:
              'Donors and requesters only see the barangay, never an address.',
          value: _share,
          onChanged: (v) => setState(() => _share = v),
        ),
        Divider(height: 20, color: context.border),
        _switchRow(
          context,
          icon: Icons.notifications_active_outlined,
          title: 'Show request updates',
          detail: 'Alert me when a request near me needs my blood type.',
          value: _notify,
          onChanged: (v) => setState(() => _notify = v),
        ),
      ],
    );
  }

  Widget _switchRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String detail,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 19, color: context.textMuted),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: context.textMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Switch.adaptive(value: value, onChanged: onChanged),
      ],
    );
  }

  Widget _buildNextStepNote(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.infoBg,
        borderRadius: BorderRadius.circular(TabangRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.volunteer_activism_outlined,
            size: 19,
            color: context.isDark ? TabangColors.infoOnDark : TabangColors.info,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'You can request blood right away. To volunteer as a donor, '
              'open Donor Hub after setup.',
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: context.isDark
                    ? TabangColors.infoOnDark
                    : const Color(0xFF173F6E),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
