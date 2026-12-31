import '../../widgets/layout.dart';
import '../../core/account_api.dart';

import 'package:flutter/material.dart';

import '../../core/auth.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import '../../widgets/photo.dart';
import 'register_screen.dart';

/// Sign-in screen.
///
/// Replaces the previous role dropdown, which navigated to the admin
/// dashboard on the strength of a selected string. Credentials are now
/// verified by [AuthService] before any session exists.
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _scrollController = ScrollController();

  bool _obscure = true;
  bool _busy = false;
  String? _error;

  /// Index of the demo role whose details are currently filled in, or null.
  /// Selecting a demo card only fills the form; the user still presses
  /// Sign in, so the normal credential check always runs.
  int? _selectedDemo;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    // Demo accounts go through the same sign-in path as everyone else. When
    // the hosted server is enabled, the documented demo accounts are
    // provisioned there on first sign-in so their changes persist (including
    // in Supabase-backed deployments).
    final result = AccountApi.enabled
        ? await AccountApi.instance.authenticate('login', {
            'email': _emailController.text,
            'password': _passwordController.text,
          })
        : AuthService.instance.signIn(
            email: _emailController.text,
            password: _passwordController.text,
          );

    if (!mounted) return;

    if (!result.ok) {
      setState(() {
        _busy = false;
        _error = result.error;
      });
      return;
    }

    // The root widget listens to the repository and swaps in the dashboard.
    setState(() => _busy = false);
  }

  void _fillDemo(int index, String email, String password) {
    setState(() {
      _error = null;
      // Tapping the role that is already selected unselects it and clears
      // the form, so a demo role can be undone without editing the fields.
      if (_selectedDemo == index) {
        _selectedDemo = null;
        _emailController.clear();
        _passwordController.clear();
        return;
      }
      _selectedDemo = index;
      _emailController.text = email;
      _passwordController.text = password;
    });
  }

  /// Called only while the form still matches the chosen demo role.
  void _clearDemoSelection() {
    if (_selectedDemo != null) setState(() => _selectedDemo = null);
  }

  Future<void> _google() async {
    if (_busy) return;
    if (!AccountApi.google) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.info_outline, color: TabangColors.crimson),
          title: const Text('Google sign-in is not set up'),
          content: const Text(
            'This study build has no Google sign-in keys yet. Use your email '
            'and password, or pick a demo account below.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      return;
    }
    await AccountApi.instance.googleLogin();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Transparent so the app-wide animated gradient shows behind the form.
      backgroundColor: Colors.transparent,
      body: Row(
        children: [
          // Brand panel — hidden on narrow layouts.
          if (MediaQuery.sizeOf(context).width >= 900)
            const Expanded(flex: 5, child: _BrandPanel()),
          Expanded(
            flex: 4,
            child: _SignInPane(
              controller: _scrollController,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildHeader(context),
                    if (!AccountApi.enabled)
                      Padding(
                        padding: const EdgeInsets.only(top: TabangSpace.md),
                        child: TabangNote(
                          icon: Icons.cloud_off_outlined,
                          title: 'Offline',
                          // Phones do not have a browser tab to close; the
                          // note names whatever the reader is actually using.
                          message: context.isPhone
                              ? 'Changes are temporary. Refreshing or closing this app clears them.'
                              : 'Changes are temporary. Refreshing or closing this tab clears them.',
                        ),
                      ),
                    const SizedBox(height: TabangSpace.lg),
                    if (_error != null) ...[
                      _buildError(context, _error!),
                      const SizedBox(height: TabangSpace.md),
                    ],
                    TextFormField(
                      controller: _emailController,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      onChanged: (_) => _clearDemoSelection(),
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.alternate_email, size: 18),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Enter your email address';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: TabangSpace.md),
                    TextFormField(
                      controller: _passwordController,
                      obscureText: _obscure,
                      autofillHints: const [AutofillHints.password],
                      onChanged: (_) => _clearDemoSelection(),
                      onFieldSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline, size: 18),
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 18,
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Enter your password';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: TabangSpace.lg),
                    SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    _buildOrDivider(context),
                    const SizedBox(height: TabangSpace.md),
                    SizedBox(
                      height: 46,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _google,
                        icon: const Icon(Icons.g_mobiledata, size: 24),
                        label: const Text('Continue with Google'),
                      ),
                    ),
                    const SizedBox(height: TabangSpace.md),
                    // Wraps instead of overflowing when the phone
                    // window leaves only ~296 px for the form.
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'No account yet?',
                          style: TextStyle(
                            fontSize: 13.5,
                            color: context.textMuted,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const RegisterScreen(),
                              ),
                            );
                          },
                          child: const Text('Create one'),
                        ),
                      ],
                    ),
                    const SizedBox(height: TabangSpace.md),
                    _buildDemoAccounts(context),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const TabangLogo(size: 52),
            // The wordmark sits closer to the mark than the standard gutter;
            // [kTabangWordmarkGap] matches the shell headers exactly.
            const SizedBox(width: kTabangWordmarkGap),
            Text(
              'TABANG',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: context.textColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        const PhotoCredit('assets/branding/app_icon.png'),
        const SizedBox(height: 14),
        Text(
          'Sign in',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: context.textColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Centralized donor management for Digos City.',
          style: TextStyle(fontSize: 14, color: context.textMuted),
        ),
      ],
    );
  }

  Widget _buildError(BuildContext context, String message) {
    return Container(
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.dangerBg,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(color: TabangColors.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, size: 17, color: TabangColors.danger),
          const SizedBox(width: TabangSpace.sm),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                color: TabangColors.danger,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrDivider(BuildContext context) {
    final line = Container(height: 1, color: context.border);
    return Row(
      children: [
        Expanded(child: line),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            'or',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: context.textMuted,
              letterSpacing: 0.4,
            ),
          ),
        ),
        Expanded(child: line),
      ],
    );
  }

  Widget _buildDemoAccounts(BuildContext context) {
    // Each description continues from the role button the reader just picked,
    // so it never repeats the role name ("Community member — ...", "Donor —
    // ..."): the highlighted button above already says which role it is.
    const demos = [
      (
        'Community',
        Icons.people_outline,
        'community@tabang.app',
        'community1234',
        'Browse updates and the map, ask for blood, or sign up as a donor '
            'later.',
        'Community User Account',
      ),
      (
        'Recipient',
        Icons.favorite_border,
        'maria.santos@tabang.app',
        'recipient1234',
        'Post blood requests for a patient, pick a donor, and plan the '
            'donation in Messages.',
        'Recipient Account',
      ),
      (
        'Donor',
        Icons.water_drop_outlined,
        'juan.delacruz@tabang.app',
        'donor1234',
        'See requests that match your blood type, respond, and book donation '
            'slots.',
        'Donor Account',
      ),
      (
        'Inactive donor',
        Icons.pause_circle_outline,
        'rafael.mendoza@tabang.app',
        'donor1234',
        'Resting or unavailable right now, so this account is hidden from the '
            'donor list.',
        'Inactive Donor Account',
      ),
      (
        'Staff',
        Icons.badge_outlined,
        'marco.villanueva@tabang.app',
        'staff1234',
        'Verify blood cards, record donations, and manage the blood bank '
            'inventory.',
        'Staff Account',
      ),
      (
        'Admin',
        Icons.admin_panel_settings_outlined,
        'admin@tabang.app',
        'admin1234',
        'Run the chapter console: manage accounts, staff, and reports.',
        'Admin Account',
      ),
    ];
    final selected = _selectedDemo;
    final accent = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      decoration: BoxDecoration(
        color: context.isDark
            ? TabangColors.darkSurfaceAlt.withValues(alpha: 0.55)
            : TabangColors.lightSurfaceAlt.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(TabangRadius.md),
        border: Border.all(color: context.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Demo Accounts',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
              color: context.textColor,
            ),
          ),
          const SizedBox(height: 8),
          // Before a role is picked this is a short hint. Once a role is
          // selected the hint is replaced by a one-line confirmation and what
          // that role can do. The role name is left out here: the highlighted
          // button below it already names the role.
          if (selected == null)
            Text(
              'Tap a role to fill in its details, then press Sign in. Tap it '
              'again to clear.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.35,
                color: context.textMuted,
              ),
            )
          else
            Container(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
              decoration: BoxDecoration(
                color: context.isDark
                    ? TabangColors.crimson.withValues(alpha: 0.2)
                    : TabangColors.crimsonSoft.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(TabangRadius.sm),
                border: Border.all(color: accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    demos[selected].$6,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    demos[selected].$5,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                      color: context.textColor,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              // Two equal columns that fill the card. The gap here must match
              // the Wrap spacing below: a larger spacing pushed the second
              // button onto its own row, leaving half-width buttons stranded
              // on the left.
              const gap = 10.0;
              final width = c.maxWidth < 265
                  ? c.maxWidth
                  : (c.maxWidth - gap) / 2;
              Widget role(int i) => SizedBox(
                width: width,
                child: _DemoRoleButton(
                  key: ValueKey('demoRole-$i'),
                  label: demos[i].$1,
                  icon: demos[i].$2,
                  selected: selected == i,
                  onTap: _busy
                      ? null
                      : () => _fillDemo(i, demos[i].$3, demos[i].$4),
                ),
              );
              // Community roles first, then a clear divider before the
              // chapter-side demo accounts (staff and admin).
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [for (var i = 0; i < 4; i++) role(i)],
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // The divider label is capped so it wraps on very
                        // narrow phones instead of pushing the row past the
                        // card, while the two rules always split the rest.
                        return Row(
                          children: [
                            const Expanded(child: Divider()),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: constraints.maxWidth < 52
                                    ? 0
                                    : constraints.maxWidth - 52,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Text(
                                  'CHAPTER STAFF & ADMIN',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: context.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            const Expanded(child: Divider()),
                          ],
                        );
                      },
                    ),
                  ),
                  Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [for (var i = 4; i < demos.length; i++) role(i)],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// One demo-role chip. Unselected it sits quietly on the card; selected it
/// fills with the soft crimson tint and a crimson outline so the active role
/// is obvious at a glance without competing with the Sign in button.
class _DemoRoleButton extends StatelessWidget {
  const _DemoRoleButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    final tint = dark
        ? TabangColors.crimson.withValues(alpha: 0.24)
        : TabangColors.crimsonSoft;
    final accent = dark ? const Color(0xFFFFB4A8) : TabangColors.crimson;
    final ink = selected
        ? (dark ? const Color(0xFFFFDAD4) : TabangColors.crimsonDark)
        : context.textColor;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? tint : context.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          side: BorderSide(
            color: selected ? accent : context.border,
            width: selected ? 1.6 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: selected ? accent : context.textMuted,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: ink,
                      fontSize: 14.5,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
                if (selected) Icon(Icons.check_circle, size: 17, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The viewport owns the scrollbar; only the centered form is width-limited.
class _SignInPane extends StatelessWidget {
  const _SignInPane({required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final phone = context.isPhone;
    return LayoutBuilder(
      builder: (context, pane) {
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Scrollbar(
            key: const ValueKey('loginScrollbar'),
            controller: controller,
            thickness: phone ? 4 : 8,
            radius: const Radius.circular(TabangRadius.pill),
            thumbVisibility: !phone,
            interactive: !phone,
            child: SingleChildScrollView(
              key: const ValueKey('loginScrollView'),
              controller: controller,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: pane.maxHeight),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: phone ? 18 : 32,
                    vertical: 24,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Left-hand brand panel.
class _BrandPanel extends StatelessWidget {
  const _BrandPanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            TabangColors.crimsonDark,
            TabangColors.crimson,
            Color(0xFF6E1512),
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const TabangPhoto(
            'assets/images/hero_donation.jpg',
            alignment: Alignment.centerRight,
            semanticLabel: 'A donor giving blood at a community drive',
            creditLabel: 'Community blood donation',
            fallbackIcon: Icons.volunteer_activism_outlined,
            fallbackIconSize: 96,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomLeft,
                end: Alignment.topRight,
                colors: [
                  TabangColors.crimsonDark.withValues(alpha: 0.98),
                  TabangColors.crimsonDark.withValues(alpha: 0.88),
                  TabangColors.crimson.withValues(alpha: 0.58),
                ],
                stops: const [0, 0.55, 1],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(TabangSpace.xxxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(),
                const Icon(Icons.water_drop, color: Colors.white, size: 46),
                const SizedBox(height: TabangSpace.xl),
                const Text(
                  'Your single bag of blood\ncan save up to three lives.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1.22,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: TabangSpace.lg),
                Text(
                  'TABANG connects voluntary donors with patients across the 26 '
                  'barangays of Digos City — with tokenized identities, enforced '
                  'donation cooldowns, and ABO/Rh compatibility matching.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: TabangSpace.xxl),
                const Row(
                  children: [
                    _Stat(value: '26', label: 'Barangays'),
                    SizedBox(width: TabangSpace.xxl),
                    _Stat(value: '8', label: 'Blood types'),
                    SizedBox(width: TabangSpace.xxl),
                    _Stat(value: '12 wk', label: 'Cooldown'),
                  ],
                ),
                const Spacer(),
                Text(
                  'Cor Jesu College · Digos City · 2026',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.62),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                const PhotoCredit(
                  'assets/images/hero_donation.jpg',
                  onImage: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
