import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../core/text_scale.dart';
import '../../theme.dart';
import '../../widgets/layout.dart';
import '../../widgets/common.dart';

/// Settings.
///
/// Notification and privacy preferences are stored on the signed-in user
/// record, so they survive page changes and are visible to the rest of the app.
/// The donor-directory switch is the same `isAvailable` flag used by
/// eligibility and request matching; the barangay switch controls whether the
/// donor's barangay is shown in the directory. The notification switches drive
/// the in-app summaries shown on the Home dashboard.
///
/// Guides and About live in their own destination (About & Help). They are not
/// buried here as a single "Show the welcome guide" tile.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.user,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.compactNav = false,
    this.onCompactNavChanged,
    this.railPinned = true,
    this.onRailPinnedChanged,
    this.bottomBarPinned = false,
    this.onBottomBarPinnedChanged,
    this.bottomBarPinnedListenable,
    this.textScale = 1.0,
    this.onTextScaleChanged,
  });

  final AppUser user;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  /// Slim rails preference, owned by the root app so both shells share it.
  final bool compactNav;
  final ValueChanged<bool>? onCompactNavChanged;

  /// Whether desktop sidebars stay expanded instead of opening on hover.
  final bool railPinned;
  final ValueChanged<bool>? onRailPinnedChanged;

  /// Phone-only: whether the bottom bar is pinned open while scrolling.
  final bool bottomBarPinned;
  final ValueChanged<bool>? onBottomBarPinnedChanged;

  /// Live pin state, so this switch and the account-menu pin never disagree
  /// even when Settings is pushed as its own route.
  final ValueListenable<bool>? bottomBarPinnedListenable;

  /// Text size chosen in Settings (1.0 = default); the root app applies it
  /// around the navigator.
  final double textScale;
  final ValueChanged<double>? onTextScaleChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final TabangRepository _repo = TabangRepository.instance;

  /// Local mirrors of the preference props.
  ///
  /// Settings can be pushed as a standalone route (phone header), where the
  /// route's widget instance is not rebuilt when the root preferences change.
  /// Mirroring the values here makes every switch respond immediately, and
  /// [didUpdateWidget] keeps the page in sync when the shell does rebuild it.
  late ThemeMode _themeMode = widget.themeMode;
  late bool _compactNav = widget.compactNav;
  late bool _bottomBarPinned = widget.bottomBarPinned;
  late double _textScale = TextSizeOption.nearest(widget.textScale).scale;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
  }

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.themeMode != widget.themeMode) _themeMode = widget.themeMode;
    if (oldWidget.compactNav != widget.compactNav) {
      _compactNav = widget.compactNav;
    }
    if (oldWidget.bottomBarPinned != widget.bottomBarPinned) {
      _bottomBarPinned = widget.bottomBarPinned;
    }
    if (oldWidget.textScale != widget.textScale) {
      _textScale = TextSizeOption.nearest(widget.textScale).scale;
    }
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  AppUser? _draft;
  void _editNotifications(AppUser draft) => setState(() => _draft = draft);
  AppUser get _user => _repo.userById(widget.user.id) ?? widget.user;

  @override
  Widget build(BuildContext context) {
    final user = _draft ?? _user;
    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The help button is a single compact control, so it rides on the
          // title row at every width instead of dropping under the title on a
          // phone the way a full action row would.
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: PageHeader(
                  title: 'Settings',
                  subtitle: 'Appearance, notifications, privacy and account controls.',
                ),
              ),
              SizedBox(width: TabangSpace.sm),
              HelpTip(
                title: 'About these settings',
                message:
                    'Preferences are saved on your TABANG account and apply '
                    'immediately. Guides, FAQs and image credits are available '
                    'under About & Help in the navigation.',
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.xl),

          _section(
            context,
            'Appearance',
            'Choose how TABANG displays on this device.',
            help:
                'Light is the default. Dark pins the darker theme on this '
                'session. The map follows the active theme too, with a '
                'per-visit override from the map style button.\n\n'
                'Text size applies throughout TABANG, in addition to your '
                'device’s text size. You can change it here at any time.',
            children: [
              _themeOption(
                context,
                ThemeMode.light,
                Icons.light_mode_outlined,
                'Light',
                'Default · warm surfaces and dark text',
              ),
              _themeOption(
                context,
                ThemeMode.dark,
                Icons.dark_mode_outlined,
                'Dark',
                'Always use the dark theme',
              ),
              const SizedBox(height: TabangSpace.md),
              Text(
                'Text size',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: context.textColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Choose a size for this device.',
                style: TextStyle(fontSize: 12.5, color: context.textMuted),
              ),
              const SizedBox(height: TabangSpace.sm),
              RadioGroup<double>(
                groupValue: _textScale,
                onChanged: (value) {
                  if (value != null) {
                    _selectTextSize(TextSizeOption.nearest(value));
                  }
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      for (final option in TextSizeOption.values)
                        _textSizeOption(context, option),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TabangSpace.md),
              // The sidebar pin lives in the rail header; this switch only
              // decides how the rail looks. Turning slim rails on also unpins
              // the sidebar, so the two controls can never contradict each
              // other, and pinning the sidebar turns slim rails back off.
              if (MediaQuery.sizeOf(context).width >=
                  TabangBreakpoints.navigationRail)
                _switchRow(
                  context,
                  'Slim navigation rails',
                  'Show only sidebar icons. Use the pin in the sidebar to show labels again.',
                  _compactNav,
                  (value) {
                    setState(() => _compactNav = value);
                    widget.onCompactNavChanged?.call(value);
                    if (value) widget.onRailPinnedChanged?.call(false);
                  },
                )
              else if (widget.onBottomBarPinnedChanged != null)
                _pinRow(context),
            ],
          ),
          const SizedBox(height: TabangSpace.lg),

          _section(
            context,
            'Notifications',
            'What TABANG should summarise for you.',
            help:
                'Choose which updates appear in your Home summary. Turning a '
                'category off hides it after you save changes.',
            children: [
              _switchRow(
                context,
                'Blood request alerts',
                'Show compatible requests and donor responses in my summary',
                user.notifyRequests,
                (v) => _editNotifications(user.copyWith(notifyRequests: v)),
              ),
              _switchRow(
                context,
                'Chat messages',
                'Show conversation updates in my summary',
                user.notifyChat,
                (v) => _editNotifications(user.copyWith(notifyChat: v)),
              ),
              _switchRow(
                context,
                'News and drives',
                'Show upcoming blood drives and campaigns in my summary',
                user.notifyNews,
                (v) => _editNotifications(user.copyWith(notifyNews: v)),
              ),
              if (_draft != null)
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: TabangSpace.md,
                  runSpacing: TabangSpace.sm,
                  children: [
                    TextButton(
                      onPressed: () => setState(() => _draft = null),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        _repo.updateUser(
                          _user.copyWith(
                            notifyChat: user.notifyChat,
                            notifyNews: user.notifyNews,
                            notifyRequests: user.notifyRequests,
                          ),
                        );
                        setState(() => _draft = null);
                      },
                      child: const Text('Save changes'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: TabangSpace.lg),

          _section(
            context,
            'Account',
            'Session and identity details.',
            children: [
              _dataRow(context, 'Email', user.email),
              _dataRow(context, 'Registered', formatDate(user.registeredOn)),
              const SizedBox(height: TabangSpace.sm),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _confirmSignOut(context),
                  icon: const Icon(Icons.logout, size: 17),
                  label: const Text('Sign out'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: TabangColors.danger,
                    side: BorderSide(
                      color: TabangColors.danger.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.xl),
          Center(
            child: Text(
              'TABANG · Cor Jesu College · Digos City · 2026\n'
              'Simulated data build — not connected to live blood services.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.7,
                color: context.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: 'Sign out?',
      message: 'You will need to sign in again to continue.',
      confirmLabel: 'Sign out',
      destructive: true,
    );
    if (confirmed) _repo.signOut();
  }

  Widget _pinRow(BuildContext context) {
    Widget row(bool pinned) => _switchRow(
      context,
      'Pin bottom bar',
      'Keep the bottom bar visible instead of hiding it while you scroll.',
      pinned,
      (value) {
        setState(() => _bottomBarPinned = value);
        widget.onBottomBarPinnedChanged?.call(value);
      },
    );
    final live = widget.bottomBarPinnedListenable;
    if (live == null) return row(_bottomBarPinned);
    return ValueListenableBuilder<bool>(
      valueListenable: live,
      builder: (context, pinned, _) => row(pinned),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    String subtitle, {
    required List<Widget> children,
    String? help,
  }) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 14, color: context.textMuted),
                    ),
                  ],
                ),
              ),
              if (help != null) HelpTip(title: title, message: help),
            ],
          ),
          const SizedBox(height: TabangSpace.lg),
          ...children,
        ],
      ),
    );
  }

  Widget _dataRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 124,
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

  Widget _themeOption(
    BuildContext context,
    ThemeMode mode,
    IconData icon,
    String title,
    String subtitle,
  ) {
    final selected = _themeMode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(TabangRadius.sm),
      onTap: () {
        setState(() => _themeMode = mode);
        widget.onThemeModeChanged(mode);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(
          horizontal: TabangSpace.sm,
          vertical: TabangSpace.sm,
        ),
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          color: selected
              ? (context.isDark
                    ? TabangColors.crimson.withValues(alpha: 0.16)
                    : TabangColors.crimsonSoft)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(TabangRadius.sm),
          border: Border.all(
            color: selected
                ? TabangColors.crimson.withValues(alpha: 0.35)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? TabangColors.crimson : context.textMuted,
            ),
            const SizedBox(width: TabangSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12.5, color: context.textMuted),
                  ),
                ],
              ),
            ),
            RadioGroup<ThemeMode>(
              groupValue: _themeMode,
              onChanged: (v) {
                if (v == null) return;
                setState(() => _themeMode = v);
                widget.onThemeModeChanged(v);
              },
              child: Radio<ThemeMode>(value: mode),
            ),
          ],
        ),
      ),
    );
  }

  void _selectTextSize(TextSizeOption option) {
    setState(() => _textScale = option.scale);
    widget.onTextScaleChanged?.call(option.scale);
  }

  /// One text-size choice with an "Aa" sample drawn at that size.
  Widget _textSizeOption(BuildContext context, TextSizeOption option) {
    final selected = _textScale == option.scale;
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    return RadioListTile<double>(
      key: ValueKey('textSizeOption-${option.name}'),
      value: option.scale,
      selected: selected,
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: const EdgeInsets.symmetric(horizontal: TabangSpace.sm),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TabangRadius.sm),
      ),
      selectedTileColor: accent.withValues(alpha: 0.08),
      title: Text(
        '${option.label} · ${option.percentLabel}',
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: context.textColor,
        ),
      ),
      subtitle: Text(
        option.description,
        style: TextStyle(fontSize: 12.5, color: context.textMuted),
      ),
      secondary: ExcludeSemantics(
        child: Text(
          'Aa',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize:
                MediaQuery.textScalerOf(context).scale(13) *
                option.scale /
                _textScale,
            fontWeight: FontWeight.w800,
            color: selected ? accent : context.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _switchRow(
    BuildContext context,
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool>? onChanged,
  ) {
    // The whole row is the hit target: users tap the label, not just the
    // little switch, and a disabled row gives no feedback at all.
    return InkWell(
      borderRadius: BorderRadius.circular(TabangRadius.sm),
      onTap: onChanged == null ? null : () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: context.textColor,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12.5, color: context.textMuted),
                  ),
                ],
              ),
            ),
            Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}
