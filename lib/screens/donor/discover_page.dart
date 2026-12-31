import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/layout.dart';
import '../../widgets/common.dart';
import '../../widgets/illustrations.dart';
import '../../widgets/photo.dart';

/// Discover / home feed.
///
/// The feed is organised into horizontal rails: announcements and featured
/// updates, upcoming blood drives, and educational content. Horizontal rails
/// keep each section scannable on a phone without turning the page into one
/// endless vertical column, and they let a desktop window show more than a
/// grid of identical cards.
///
/// The urgent-shortage callout deliberately lives in Blood Bank and on the map,
/// not here: Discover is for orientation and education, while stock alerts
/// belong beside the inventory they describe.
class DiscoverPage extends StatefulWidget {
  const DiscoverPage({
    super.key,
    required this.user,
    this.onNavigate,
    this.onOpenHelp,
    this.onOpenDriveMap,
  });

  final AppUser user;

  /// Lets the simple home jump straight to another shell destination
  /// (Requests, Find Donor, Messages, Profile) without duplicating pages.
  final ValueChanged<int>? onNavigate;

  /// Opens About & Help (welcome guide and tab tutorials) from the help link
  /// kept on Home. The sidebar no longer carries a "Need a guide?" banner.
  final VoidCallback? onOpenHelp;

  /// "Map view" in a drive's details: opens the Find Donor map on its Drives
  /// tab with that drive selected and highlighted. Without it (for example in
  /// widget tests that only care about the dialog) the button falls back to
  /// [onNavigate] with the map's index.
  final ValueChanged<BloodDrive>? onOpenDriveMap;

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final TabangRepository _repo = TabangRepository.instance;
  final TextEditingController _searchController = TextEditingController();

  /// Anchor for the "Find a drive" quick action.
  final GlobalKey _drivesSectionKey = GlobalKey();

  ContentCategory _category = ContentCategory.explore;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  /// Featured stories in carousel order: "Why donate" (CNT-001) is always the
  /// first slide, then the remaining published items.
  List<ContentItem> get _featuredItems {
    final all = _repo.content;
    if (all.isEmpty) return const [];
    final lead = all.firstWhere(
      (c) => c.id == 'CNT-001',
      orElse: () => all.first,
    );
    return [
      lead,
      for (final item in all)
        if (item.id != lead.id) item,
    ];
  }

  AppUser get _user => _repo.userById(widget.user.id) ?? widget.user;

  List<ContentItem> get _filtered {
    final all = _repo.content;
    if (_query.trim().isNotEmpty) {
      final q = _query.toLowerCase();
      return all
          .where(
            (c) =>
                c.title.toLowerCase().contains(q) ||
                c.subtitle.toLowerCase().contains(q) ||
                c.tag.toLowerCase().contains(q),
          )
          .toList();
    }
    if (_category == ContentCategory.explore) return all;
    return all.where((c) => c.category == _category).toList();
  }

  List<BloodDrive> get _upcomingDrives => _repo.drives
      .where((d) => d.status != 'Completed')
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final user = _user;
    final items = _filtered;
    // The carousel rotates through the published stories, starting with
    // "Why donate". Stock alerts stay beside the inventory in Blood Bank.
    final featured = _featuredItems;
    final leadId = featured.isEmpty ? null : featured.first.id;
    final announcements = _repo.content
        .where(
          (c) =>
              c.id != leadId &&
              (c.category == ContentCategory.explore ||
                  c.category == ContentCategory.stories),
        )
        .toList(growable: false);
    final learning = _repo.content
        .where(
          (c) =>
              c.category == ContentCategory.tips ||
              c.category == ContentCategory.eligibility,
        )
        .toList(growable: false);

    return SingleChildScrollView(
      padding: context.pagePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const PageHeader(
                title: 'Home',
                subtitle: 'Updates, donation guidance and upcoming drives across Digos City.',
              ),
              const SizedBox(width: TabangSpace.lg),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: _buildSearchField(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.lg),

          if (featured.isNotEmpty)
            _HeroCarousel(
              items: featured,
              iconBuilder: _iconFor,
              onOpen: (item) => _openContent(context, item),
            )
          else
            const EmptyState(
              art: TabangArt.search,
              title: 'No published updates yet',
              message:
                  'New stories and announcements from the chapter will '
                  'appear here once published.',
            ),
          const SizedBox(height: TabangSpace.lg),
          _buildQuickActions(context, user),
          // A hairline separates the shortcut row from the feed controls
          // below it: without it the pills read as a second row of shortcuts
          // rather than the filter for the stories that follow.
          const SizedBox(height: TabangSpace.lg),
          Divider(height: 1, thickness: 1, color: context.border),
          const SizedBox(height: TabangSpace.lg),

          // Category chips stay on one line; the row scrolls sideways so a
          // phone never grows a second row of filters above the feed.
          SingleChildScrollView(
            key: const ValueKey('discoverCategoryStrip'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (i, c) in ContentCategory.values.indexed) ...[
                  if (i > 0) const SizedBox(width: TabangSpace.sm),
                  Builder(
                    builder: (context) {
                      final selected = _category == c && _query.isEmpty;
                      return ChoiceChip(
                        label: Text(c.label),
                        selected: selected,
                        showCheckmark: false,
                        selectedColor: TabangColors.crimson,
                        labelStyle: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: selected ? Colors.white : context.textColor,
                        ),
                        onSelected: (_) {
                          _searchController.clear();
                          setState(() {
                            _category = c;
                            _query = '';
                          });
                        },
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: TabangSpace.xl),

          if (_query.isNotEmpty) ...[
            SectionLabel(
              '${items.length} result${items.length == 1 ? '' : 's'} for "$_query"',
            ),
            if (items.isEmpty)
              const EmptyState(
                art: TabangArt.search,
                title: 'No results found',
                message: 'Try a different term or browse a category.',
              )
            else
              _buildGrid(items),
          ] else if (_category == ContentCategory.explore) ...[
            KeyedSubtree(
              key: _drivesSectionKey,
              child: _buildSectionHeader(
                context,
                'Upcoming blood drives',
                subtitle:
                    'Walk in or book an appointment at a participating site.',
                action: _sectionAction(
                  context,
                  'Blood Bank',
                  () => widget.onNavigate?.call(1),
                ),
              ),
            ),
            if (_upcomingDrives.isEmpty)
              const EmptyState(
                art: TabangArt.inventory,
                title: 'No drives scheduled',
                message:
                    'The chapter publishes the next mobile drive here as soon '
                    'as the schedule is confirmed.',
              )
            else
              _buildRail(context, [
                for (var i = 0; i < _upcomingDrives.length; i++)
                  _buildDriveCard(context, _upcomingDrives[i], i),
              ]),
            const SizedBox(height: TabangSpace.xxl),

            _buildSectionHeader(
              context,
              'Announcements & stories',
              subtitle:
                  'Updates from the donor network and the people it helps.',
              action: _sectionAction(
                context,
                'Stories',
                () => setState(() => _category = ContentCategory.stories),
              ),
            ),
            _buildRail(
              context,
              announcements
                  .map((item) => _buildCard(context, item))
                  .toList(growable: false),
            ),
            const SizedBox(height: TabangSpace.xxl),

            _buildSectionHeader(
              context,
              'Learn & prepare',
              subtitle: 'Short, clinically aligned guidance before and after donating.',
              action: _sectionAction(
                context,
                'All guides',
                () => setState(() => _category = ContentCategory.tips),
              ),
            ),
            _buildRail(
              context,
              learning.map((item) => _buildCard(context, item)).toList(),
            ),
            const SizedBox(height: TabangSpace.xxl),
            _buildVisitPlanner(context),
          ] else if (_category == ContentCategory.drives) ...[
            KeyedSubtree(
              key: _drivesSectionKey,
              child: _buildSectionHeader(
                context,
                'Upcoming blood drives',
                subtitle:
                    'Walk in or book an appointment at a participating site.',
                action: _sectionAction(
                  context,
                  'Blood Bank',
                  () => widget.onNavigate?.call(1),
                ),
              ),
            ),
            if (_upcomingDrives.isEmpty)
              const EmptyState(
                art: TabangArt.inventory,
                title: 'No drives scheduled',
                message:
                    'The chapter publishes the next mobile drive here as soon '
                    'as the schedule is confirmed.',
              )
            else
              _buildRail(context, [
                for (var i = 0; i < _upcomingDrives.length; i++)
                  _buildDriveCard(context, _upcomingDrives[i], i),
              ]),
            const SizedBox(height: TabangSpace.xl),
            _buildVisitPlanner(context),
          ] else ...[
            _buildSectionHeader(
              context,
              _category.label,
              subtitle: _category == ContentCategory.stories
                  ? 'Real accounts from donors and recipient families.'
                  : 'Everything the chapter has published in this category.',
            ),
            if (items.isEmpty)
              const EmptyState(art: TabangArt.search, title: 'Nothing here yet')
            else
              _buildRail(
                context,
                items.map((item) => _buildCard(context, item)).toList(),
              ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------ search field

  /// The search field shares the title row, using the space left on a phone.
  Widget _buildSearchField(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    final radius = BorderRadius.circular(TabangRadius.pill);
    return TextField(
      controller: _searchController,
      onChanged: (v) => setState(() => _query = v),
      textInputAction: TextInputAction.search,
      cursorColor: accent,
      style: TextStyle(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        color: context.textColor,
      ),
      decoration: InputDecoration(
        hintText: 'Search updates and tips',
        hintStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: scheme.onSurfaceVariant,
        ),
        isDense: true,
        filled: true,
        fillColor: context.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Icon(Icons.search_rounded, size: 22, color: accent),
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 44,
          minHeight: 48,
        ),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: Icon(Icons.close_rounded, size: 19, color: accent),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
              ),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(
            color: accent.withValues(alpha: 0.4),
            width: 1.2,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: accent, width: 2),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ quick actions

  /// Keep shortcuts in pairs where a single toolbar won't fit. Let each row
  /// grow with its longest label, including when text scaling is enabled.
  Widget _buildQuickActions(BuildContext context, AppUser user) {
    final isDonor = user.role == UserRole.donor;
    return LayoutBuilder(
      builder: (context, constraints) {
        final paired = constraints.maxWidth < 810;
        final style = paired
            ? FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                textStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              )
            : null;
        final requests = FilledButton.icon(
          style: style,
          onPressed: () => widget.onNavigate?.call(3),
          icon: Icon(
            isDonor ? Icons.volunteer_activism_outlined : Icons.bloodtype,
            size: 18,
          ),
          label: Text(
            isDonor ? 'View blood requests' : 'Request blood',
            textAlign: TextAlign.center,
          ),
        );
        final donors = OutlinedButton.icon(
          style: style,
          onPressed: () => widget.onNavigate?.call(2),
          icon: const Icon(Icons.map_outlined, size: 18),
          label: const Text('Find a donor', textAlign: TextAlign.center),
        );
        final drives = OutlinedButton.icon(
          style: style,
          onPressed: _jumpToDrives,
          icon: const Icon(Icons.event_outlined, size: 18),
          label: const Text('Find a drive', textAlign: TextAlign.center),
        );
        final help = widget.onOpenHelp == null
            ? null
            : TextButton.icon(
                style: style?.copyWith(
                  backgroundColor: WidgetStatePropertyAll(
                    Theme.of(context).colorScheme.primaryContainer
                        .withValues(alpha: 0.55),
                  ),
                ),
                onPressed: widget.onOpenHelp,
                icon: const Icon(Icons.help_outline_rounded, size: 18),
                label: const Text(
                  'Need a guide? About & Help',
                  textAlign: TextAlign.center,
                ),
              );
        if (!paired) {
          return Wrap(
            spacing: TabangSpace.lg,
            runSpacing: TabangSpace.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [requests, donors, drives, ?help],
          );
        }
        Widget pair(Widget left, Widget right) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: left),
              const SizedBox(width: TabangSpace.lg),
              Expanded(child: right),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (help == null) requests else pair(requests, donors),
            const SizedBox(height: TabangSpace.lg),
            if (help == null) pair(donors, drives) else pair(drives, help),
          ],
        );
      },
    );
  }

  /// Brings the blood-drive rail into view.
  ///
  /// The rail only exists in the Explore and Blood Drives categories, so a tap
  /// from Stories, Tips or Eligibility used to return without doing anything.
  /// Switch to the drives view first when needed, then scroll on the next frame
  /// once that section is actually mounted.
  void _jumpToDrives() {
    const railCategories = {ContentCategory.explore, ContentCategory.drives};
    if (!railCategories.contains(_category)) {
      setState(() => _category = ContentCategory.drives);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _drivesSectionKey.currentContext;
      if (target == null || !mounted) return;
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        alignment: 0.05,
      );
    });
  }

  // --------------------------------------------------------------- hero card

  // ------------------------------------------------------------- rail pieces

  Widget _buildSectionHeader(
    BuildContext context,
    String title, {
    String? subtitle,
    Widget? action,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: TabangSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.35,
                    color: context.textColor,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: context.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }

  Widget _sectionAction(
    BuildContext context,
    String label,
    VoidCallback onTap,
  ) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: context.isDark
                  ? const Color(0xFFFFB4A8)
                  : TabangColors.crimson,
            ),
          ),
          const SizedBox(width: 2),
          Icon(
            Icons.chevron_right,
            size: 17,
            color: context.isDark
                ? const Color(0xFFFFB4A8)
                : TabangColors.crimson,
          ),
        ],
      ),
    );
  }

  /// A horizontal rail. Cards keep a readable fixed width on tablet/desktop and
  /// shrink to fit the phone viewport, so the next card peeks in and signals
  /// that the row scrolls. Desktop gets arrow buttons and a scrollbar because
  /// horizontal mouse wheels are uncommon; a mouse can also click-drag the row
  /// thanks to [TabangScrollBehavior].
  Widget _buildRail(BuildContext context, List<Widget> children) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = context.isPhone
            ? math.min(constraints.maxWidth - 36, 286.0)
            : constraints.maxWidth > 1100
            ? 300.0
            : 278.0;
        return _ContentRail(
          cardWidth: cardWidth,
          trailingGap: TabangSpace.md,
          children: children,
        );
      },
    );
  }

  // -------------------------------------------------------------- drive card

  Widget _buildDriveCard(BuildContext context, BloodDrive drive, int index) {
    // Each drive ships its own photograph; the shared community shots remain a
    // fallback if a drive has none.
    final photo =
        drive.photoAsset ??
        (index.isEven
            ? 'assets/images/drive_community.jpg'
            : 'assets/images/content_drive.jpg');

    return SurfaceCard(
      padding: EdgeInsets.zero,
      onTap: () => _openDrive(context, drive),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(TabangRadius.md - 1),
            ),
            child: SizedBox(
              height: 112,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  TabangPhoto(
                    photo,
                    semanticLabel: drive.title,
                    creditLabel: drive.title,
                    fallbackIcon: Icons.event_outlined,
                    fallbackIconSize: 30,
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.34),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    left: TabangSpace.sm,
                    bottom: TabangSpace.sm,
                    child: StatusPill(
                      drive.status,
                      tone: drive.status == 'Ongoing'
                          ? Tone.success
                          : Tone.info,
                      dense: true,
                      onImage: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(TabangSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  drive.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.3,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.people_outline,
                      size: 15,
                      color: context.textMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${drive.expectedDonors} expected',
                      style: TextStyle(fontSize: 13, color: context.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                _driveMeta(context, Icons.place_outlined, drive.venue),
                const SizedBox(height: 2),
                _driveMeta(
                  context,
                  Icons.schedule,
                  formatDateTime(drive.startsAt),
                ),
                const SizedBox(height: TabangSpace.sm),
                // Direct column child (no Row wrapper): a Row would hand the
                // button unbounded width, so its label could not wrap at
                // Extra large text on a narrow card.
                TextButton.icon(
                  onPressed: () => _openDrive(context, drive),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.info_outline, size: 15),
                  label: const Text(
                    'Drive details',
                    style: TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _driveMeta(BuildContext context, IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, size: 14, color: context.textMuted),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 13, color: context.textMuted),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // -------------------------------------------------------------- content card

  Widget _buildGrid(List<ContentItem> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 1180
            ? 3
            : constraints.maxWidth > 760
            ? 2
            : 1;
        const gap = TabangSpace.lg;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: items
              .map(
                (item) =>
                    SizedBox(width: width, child: _buildCard(context, item)),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, ContentItem item) {
    return SurfaceCard(
      padding: EdgeInsets.zero,
      onTap: () => _openContent(context, item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(TabangRadius.md - 1),
            ),
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  TabangPhoto(
                    item.imageAsset,
                    semanticLabel: item.title,
                    creditLabel: item.title,
                    fallbackIcon: _iconFor(item.category),
                    fallbackIconSize: 34,
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.28),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    top: TabangSpace.sm,
                    right: TabangSpace.sm,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _iconFor(item.category),
                        size: 15,
                        color: TabangColors.crimson,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(TabangSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusPill(item.tag, tone: Tone.brand, dense: true),
                const SizedBox(height: TabangSpace.sm),
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    height: 1.32,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  item.subtitle,
                  style: TextStyle(
                    fontSize: 14,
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

  // ------------------------------------------------------------- visit planner

  /// Plain, readable card that explains the four things a donor should do
  /// before a visit. The earlier full-bleed brand gradient with white pills
  /// was hard to read and gave no detail, so it is now a regular surface card
  /// with a "Learn more" dialog and a direct booking button.
  ///
  /// Each step carries its own icon tile instead of a 1–4 number: the badges
  /// repeated what the icon already said and read like a strict order when
  /// the steps are really a checklist. On a wide window the title and the two
  /// buttons share the top row and the steps sit in a 2 × 2 grid underneath,
  /// otherwise the card stretched across the page with a narrow column of
  /// content and a band of empty surface to its right. Narrow windows keep
  /// the single column.
  Widget _buildVisitPlanner(BuildContext context) {
    const steps = <(IconData, String, String)>[
      (
        Icons.badge_outlined,
        'Bring a valid ID',
        'Needed for identity and blood typing at the front desk.',
      ),
      (
        Icons.restaurant_outlined,
        'Eat a light meal and drink water',
        'Donating on an empty stomach can make you feel dizzy.',
      ),
      (
        Icons.timer_outlined,
        'Allow about 45 minutes',
        'Screening, the donation itself and a short rest afterwards.',
      ),
      (
        Icons.local_hospital_outlined,
        'Book a slot first',
        'Walk-ins depend on staff and beds being free when you arrive.',
      ),
    ];
    final accent = context.isDark
        ? TabangColors.brandOnDark
        : TabangColors.crimson;
    final soft = TabangColors.crimson.withValues(
      alpha: context.isDark ? 0.22 : 0.08,
    );

    Widget step(BuildContext context, (IconData, String, String) s) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: soft,
              borderRadius: BorderRadius.circular(TabangRadius.sm),
            ),
            child: Icon(s.$1, size: 18, color: accent),
          ),
          const SizedBox(width: TabangSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.$2,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  s.$3,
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
      );
    }

    return SurfaceCard(
      padding: const EdgeInsets.all(TabangSpace.lg),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 640;
          final heading = Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(
                  Icons.event_available_outlined,
                  size: 21,
                  color: accent,
                ),
              ),
              const SizedBox(width: TabangSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plan your donation visit',
                      style: TextStyle(
                        fontSize: 16.5,
                        height: 1.25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.1,
                        color: context.textColor,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Four simple things to do before you donate.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: context.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
          // The same paired-action recipe as the home shortcuts: when the
          // card is narrow (phone), both buttons share one row and the width
          // equally instead of hugging the left edge at their label sizes.
          final paired = FilledButton.styleFrom(
            minimumSize: const Size(0, 52),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          );
          final bookSlot = FilledButton.icon(
            style: paired,
            onPressed: () => widget.onNavigate?.call(1),
            icon: const Icon(Icons.event_available_rounded, size: 18),
            label: const Text('Book a slot', textAlign: TextAlign.center),
          );
          final learnMore = OutlinedButton.icon(
            style: paired,
            onPressed: () => _openVisitGuide(context),
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            label: const Text('Learn more', textAlign: TextAlign.center),
          );
          final actions = Wrap(
            spacing: TabangSpace.lg,
            runSpacing: TabangSpace.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [bookSlot, learnMore],
          );

          if (wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: TabangSpace.lg),
                    actions,
                  ],
                ),
                const SizedBox(height: TabangSpace.lg),
                Divider(height: 1, thickness: 1, color: context.border),
                const SizedBox(height: TabangSpace.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: step(context, steps[0])),
                    const SizedBox(width: TabangSpace.xl),
                    Expanded(child: step(context, steps[1])),
                  ],
                ),
                const SizedBox(height: TabangSpace.lg),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: step(context, steps[2])),
                    const SizedBox(width: TabangSpace.xl),
                    Expanded(child: step(context, steps[3])),
                  ],
                ),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              heading,
              const SizedBox(height: TabangSpace.lg),
              for (var i = 0; i < steps.length; i++) ...[
                if (i > 0) const SizedBox(height: 14),
                step(context, steps[i]),
              ],
              const SizedBox(height: TabangSpace.lg),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: bookSlot),
                    const SizedBox(width: TabangSpace.lg),
                    Expanded(child: learnMore),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Plain-language walkthrough of what a donation visit involves, opened by
  /// the "Learn more" button on the visit planner card.
  Future<void> _openVisitGuide(BuildContext context) {
    const sections = <(IconData, String, String)>[
      (
        Icons.fact_check_outlined,
        'At the front desk',
        'Staff check your ID and ask a few health questions. They also take '
            'your weight, blood pressure and a small drop of blood to make '
            'sure donating is safe for you today.',
      ),
      (
        Icons.bloodtype_outlined,
        'During the donation',
        'You sit or lie back in a chair. A new sterile needle is used for '
            'every donor. Giving blood usually takes about 10 to 15 minutes, '
            'and you may feel a short pinch when the needle goes in.',
      ),
      (
        Icons.self_improvement_outlined,
        'After you donate',
        'Rest for 10 to 15 minutes and take the snack and drink offered to '
            'you. Keep the bandage on for a few hours, drink plenty of water, '
            'and skip heavy lifting or hard exercise for the rest of the day.',
      ),
      (
        Icons.calendar_month_outlined,
        'Before you donate again',
        'Whole blood and red cells need 12 weeks between donations. '
            'Platelets need 2 weeks and plasma needs 4 weeks. TABANG tracks '
            'this for you and shows your next available date in Donor Hub.',
      ),
    ];
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => TabangDialog(
        title: 'Planning your donation visit',
        subtitle: 'What to expect at the Blood Bank',
        icon: Icons.event_available_outlined,
        maxWidth: 520,
        actions: TabangDialogActions(
          leading: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
          trailing: [
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                widget.onNavigate?.call(1);
              },
              child: const Text('Book a slot'),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final section in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: TabangSpace.md),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: TabangColors.crimson.withValues(
                          alpha: dialogContext.isDark ? 0.2 : 0.09,
                        ),
                        borderRadius: BorderRadius.circular(TabangRadius.sm),
                      ),
                      child: Icon(
                        section.$1,
                        size: 19,
                        color: dialogContext.isDark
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
                            section.$2,
                            style: TextStyle(
                              fontSize: 14.5,
                              height: 1.3,
                              fontWeight: FontWeight.w800,
                              color: dialogContext.textColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            section.$3,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.55,
                              fontWeight: FontWeight.w500,
                              color: dialogContext.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              'Skip donating if you feel unwell, have a fever, or are pregnant. '
              'Staff will tell you if it is safer to come back another day.',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                fontWeight: FontWeight.w500,
                color: dialogContext.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- dialogs

  Future<void> _openDrive(BuildContext context, BloodDrive drive) {
    final index = _upcomingDrives.indexOf(drive);
    final photo =
        drive.photoAsset ??
        (index.isEven
            ? 'assets/images/drive_community.jpg'
            : 'assets/images/content_drive.jpg');
    final now = DateTime.now();
    final isToday =
        drive.startsAt.year == now.year &&
        drive.startsAt.month == now.month &&
        drive.startsAt.day == now.day;

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => TabangDialog(
        title: drive.title,
        icon: Icons.event_available_outlined,
        maxWidth: 480,
        // Dismiss lives as an X in the header so the footer can hold both
        // actions side by side on a phone instead of stacking them.
        onClose: () => Navigator.pop(dialogContext),
        actions: Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // The venue also carries a pin on the Find Donor map. "Map
              // view" opens the map on its Drives tab with this drive picked
              // out (card highlighted and pin ringed), so the reader does not
              // have to find it again in the list. Compact padding keeps it
              // beside "Book appointment" on the same row at phone widths.
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  final openMap = widget.onOpenDriveMap;
                  if (openMap != null) {
                    openMap(drive);
                  } else {
                    widget.onNavigate?.call(2);
                  }
                },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                icon: const Icon(Icons.map_outlined, size: 17),
                label: const Text('Map view'),
              ),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(dialogContext);
                  widget.onNavigate?.call(1);
                },
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                icon: const Icon(Icons.event_available_outlined, size: 17),
                label: const Text('Book appointment'),
              ),
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(TabangRadius.md),
              child: AspectRatio(
                aspectRatio: 16 / 8,
                child: TabangPhoto(
                  photo,
                  semanticLabel: drive.title,
                  creditLabel: drive.title,
                  fallbackIcon: Icons.event_outlined,
                  fallbackIconSize: 38,
                ),
              ),
            ),
            const SizedBox(height: 4),
            PhotoCredit(photo, label: drive.title),
            const SizedBox(height: TabangSpace.md),
            Wrap(
              spacing: TabangSpace.sm,
              runSpacing: TabangSpace.sm,
              children: [
                StatusPill(
                  drive.status,
                  tone: drive.status == 'Ongoing' ? Tone.success : Tone.info,
                ),
                // The status pill already reads "Upcoming" for scheduled
                // drives, so only add a second pill when it adds information.
                if (isToday) const StatusPill('Today', tone: Tone.warning),
              ],
            ),
            const SizedBox(height: TabangSpace.md),
            _driveDetail(
              context,
              Icons.place_outlined,
              'Venue',
              '${drive.venue} · ${drive.barangay}',
            ),
            _driveDetail(
              context,
              Icons.schedule,
              'Schedule',
              '${formatDateTime(drive.startsAt)} – '
                  '${formatDateTime(drive.endsAt)}',
            ),
            _driveDetail(
              context,
              Icons.people_outline,
              'Expected donors',
              '${drive.expectedDonors}',
            ),
            const SizedBox(height: TabangSpace.xs),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(TabangSpace.md),
              decoration: BoxDecoration(
                color: context.infoBg,
                borderRadius: BorderRadius.circular(TabangRadius.sm),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: context.isDark
                        ? const Color(0xFF9CC4F5)
                        : TabangColors.info,
                  ),
                  const SizedBox(width: TabangSpace.sm),
                  Expanded(
                    child: Text(
                      'Walk-ins are welcome while supplies last. Booking an '
                      'appointment at the blood bank guarantees a screening '
                      'slot, not a specific unit. Donors are screened on site.',
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        fontWeight: FontWeight.w500,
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

  /// One fact row in the drive details dialog: a tinted icon tile beside a
  /// small label stacked over the value, so long venue names wrap cleanly
  /// under their own label on narrow phones.
  Widget _driveDetail(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final tint = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return Padding(
      padding: const EdgeInsets.only(bottom: TabangSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: context.isDark ? 0.18 : 0.1),
              borderRadius: BorderRadius.circular(TabangRadius.sm),
            ),
            child: Icon(icon, size: 19, color: tint),
          ),
          const SizedBox(width: TabangSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: context.textMuted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.4,
                    fontWeight: FontWeight.w700,
                    color: context.textColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openContent(BuildContext context, ContentItem item) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => TabangDialog(
        title: item.title,
        subtitle: item.tag,
        icon: _iconFor(item.category),
        maxWidth: 480,
        actions: TabangDialogActions(
          leading: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(TabangRadius.sm),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: TabangPhoto(
                  item.imageAsset,
                  semanticLabel: item.title,
                  creditLabel: item.title,
                  fallbackIcon: _iconFor(item.category),
                  fallbackIconSize: 40,
                ),
              ),
            ),
            const SizedBox(height: 4),
            // Attribution stays visible under the image, but the raw
            // source URL is one tap away instead of being printed inline.
            PhotoCredit(item.imageAsset, label: item.title),
            const SizedBox(height: TabangSpace.md),
            Text(
              item.body,
              style: TextStyle(
                fontSize: 14.5,
                height: 1.65,
                fontWeight: FontWeight.w500,
                color: dialogContext.textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(ContentCategory category) {
    switch (category) {
      case ContentCategory.tips:
        return Icons.lightbulb_outline;
      case ContentCategory.eligibility:
        return Icons.fact_check_outlined;
      case ContentCategory.drives:
        return Icons.event_outlined;
      case ContentCategory.stories:
        return Icons.auto_stories_outlined;
      case ContentCategory.explore:
        return Icons.public;
    }
  }
}

/// Auto-rotating featured-story carousel with swipe, clickable dots and
/// hover/drag pausing. A fixed page height keeps every slide the same size so
/// swiping never jumps while long headlines wrap inside the card.
///
/// The carousel owns its rotation timer and page index so a slide change
/// repaints only the hero instead of rebuilding the whole Discover feed
/// (rails, cards and quick actions) every time it rotates.
class _HeroCarousel extends StatefulWidget {
  const _HeroCarousel({
    required this.items,
    required this.iconBuilder,
    required this.onOpen,
  });

  final List<ContentItem> items;
  final IconData Function(ContentCategory category) iconBuilder;
  final ValueChanged<ContentItem> onOpen;

  @override
  State<_HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<_HeroCarousel> {
  final PageController _controller = PageController();
  Timer? _timer;
  int _index = 0;
  bool _hovered = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 7), (_) => _advance());
  }

  @override
  void didUpdateWidget(_HeroCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= widget.items.length) _index = 0;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _advance() {
    final count = widget.items.length;
    if (!mounted ||
        count < 2 ||
        _hovered ||
        _dragging ||
        !_controller.hasClients ||
        !TickerMode.valuesOf(context).enabled ||
        MediaQuery.disableAnimationsOf(context) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final next = (_index + 1) % count;
    _controller.animateToPage(
      next,
      duration: const Duration(milliseconds: 560),
      curve: Curves.easeInOutCubic,
    );
  }

  void _select(int index) {
    if (!_controller.hasClients || index == _index) return;
    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        MouseRegion(
          onEnter: (_) => _hovered = true,
          onExit: (_) => _hovered = false,
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if (notification is ScrollStartNotification &&
                  notification.dragDetails != null) {
                _dragging = true;
              } else if (notification is ScrollEndNotification) {
                _dragging = false;
              }
              return false;
            },
            child: SizedBox(
              height:
                  (context.isPhone ? 360.0 : 320.0) *
                  math.max(
                    1.0,
                    MediaQuery.textScalerOf(context).scale(16) / 16,
                  ),
              child: PageView.builder(
                key: const ValueKey('featuredStoryCarousel'),
                controller: _controller,
                itemCount: items.length,
                onPageChanged: (index) {
                  if (_index != index) setState(() => _index = index);
                },
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(right: TabangSpace.xs),
                  child: _buildCard(context, items[index]),
                ),
              ),
            ),
          ),
        ),
        if (items.length > 1) ...[
          const SizedBox(height: TabangSpace.md),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < items.length; index++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Semantics(
                    button: true,
                    selected: index == _index,
                    label: 'Featured story ${index + 1} of ${items.length}',
                    child: InkWell(
                      key: ValueKey('featuredStoryDot-$index'),
                      onTap: () => _select(index),
                      customBorder: const CircleBorder(),
                      child: AnimatedContainer(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        width: index == _index ? 20 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: index == _index
                              ? TabangColors.crimson
                              : context.border,
                          borderRadius: BorderRadius.circular(
                            TabangRadius.pill,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCard(BuildContext context, ContentItem item) {
    return Container(
      // Fills the fixed-height carousel page; the copy column sits on the
      // bottom edge so every slide reads the same way.
      constraints: const BoxConstraints(minHeight: 250),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TabangRadius.lg),
        color: const Color(0xFF241715),
        // No large coloured shadow: it forced an extra save-layer on every
        // frame and made the feed feel heavier than it is.
        border: Border.all(color: TabangColors.crimson.withValues(alpha: 0.35)),
      ),
      child: Stack(
        alignment: Alignment.bottomLeft,
        children: [
          Positioned.fill(
            child: TabangPhoto(
              item.imageAsset,
              alignment: const Alignment(0.45, -0.1),
              semanticLabel: item.title,
              creditLabel: item.title,
              fallbackIcon: widget.iconBuilder(item.category),
              fallbackIconSize: 56,
            ),
          ),
          // Keep contrast behind the copy even on bright photos. On phones
          // the copy spans the bottom; wider photos have room on the right.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: context.isPhone
                      ? Alignment.bottomCenter
                      : Alignment.centerLeft,
                  end: context.isPhone
                      ? Alignment.topCenter
                      : Alignment.centerRight,
                  colors: [
                    Colors.black.withValues(alpha: 0.92),
                    Colors.black.withValues(alpha: 0.72),
                    Colors.black.withValues(alpha: 0.14),
                  ],
                  stops: const [0, 0.64, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: context.pagePadding,
            child: SizedBox(
              width: double.infinity,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: TabangColors.crimsonSoft,
                      borderRadius: BorderRadius.circular(TabangRadius.pill),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      child: Text(
                        item.tag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: TabangColors.crimsonDark,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.45,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: TabangSpace.md),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Text(
                      item.title,
                      maxLines: context.isPhone ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: context.isPhone ? 24 : 30,
                        fontWeight: FontWeight.w800,
                        height: 1.2,
                        letterSpacing: -0.35,
                        shadows: const [
                          Shadow(blurRadius: 5, color: Colors.black87),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: TabangSpace.sm),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Text(
                      item.subtitle,
                      maxLines: context.isPhone ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                        shadows: [Shadow(blurRadius: 4, color: Colors.black87)],
                      ),
                    ),
                  ),
                  const SizedBox(height: TabangSpace.lg),
                  FilledButton.icon(
                    onPressed: () => widget.onOpen(item),
                    icon: const Icon(Icons.arrow_forward, size: 17),
                    iconAlignment: IconAlignment.end,
                    label: const Text('Read the story'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: TabangColors.crimsonDark,
                    ),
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

/// Horizontally scrolling rail with desktop arrows and a scrollbar.
///
/// The arrows matter on web: a mouse has no horizontal wheel gesture, so
/// without a visible control the second card onwards was effectively
/// unreachable even though the row was technically scrollable. Click-drag and
/// the scrollbar both work as well.
///
/// Every row behaves the same way: nothing scrolls or animates on its own.
/// Only the featured carousel at the top of the page rotates automatically.
class _ContentRail extends StatefulWidget {
  const _ContentRail({
    required this.cardWidth,
    required this.trailingGap,
    required this.children,
  });

  final double cardWidth;
  final double trailingGap;
  final List<Widget> children;

  @override
  State<_ContentRail> createState() => _ContentRailState();
}

class _ContentRailState extends State<_ContentRail> {
  final ScrollController _controller = ScrollController();
  bool _canBack = false;
  bool _canForward = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    if (_focusedRail == this) _focusedRail = null;
    _controller
      ..removeListener(_sync)
      ..dispose();
    super.dispose();
  }

  void _sync() {
    if (!mounted || !_controller.hasClients) return;
    final position = _controller.position;
    final back = position.pixels > 1;
    final forward = position.pixels < position.maxScrollExtent - 1;
    if (back != _canBack || forward != _canForward) {
      setState(() {
        _canBack = back;
        _canForward = forward;
      });
    }
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _arrow({
    required IconData icon,
    required String tooltip,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    // Neutral surface, not a teal tonal disc: the old arrows looked like
    // decoration floating on top of card copy. A border and a small shadow
    // make them read as controls while staying out of the content's way.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.surface.withValues(alpha: 0.97),
        shape: BoxShape.circle,
        border: Border.all(color: context.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: context.isDark ? 0.45 : 0.18),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: IconButton(
        onPressed: enabled ? onPressed : null,
        tooltip: tooltip,
        icon: Icon(icon, size: 21),
        color: context.textColor,
        style: IconButton.styleFrom(
          minimumSize: const Size(38, 38),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ),
    );
  }

  /// The rail that currently owns the mouse wheel. Clicking a rail focuses it;
  /// clicking anywhere else returns the wheel to normal page scrolling.
  static _ContentRailState? _focusedRail;

  bool _focused = false;

  void _unfocus() {
    if (!mounted) return;
    if (_focused) setState(() => _focused = false);
  }

  void _focus() {
    if (_focusedRail != this) _focusedRail?._unfocus();
    _focusedRail = this;
    if (!_focused) setState(() => _focused = true);
  }

  /// Mouse-wheel scrolls the rail only after it has been clicked ("focused").
  /// Flutter otherwise maps a vertical wheel delta to the nearest vertical
  /// scrollable, so plain hovering used to swallow the page scroll.
  void _handlePointerSignal(PointerSignalEvent event) {
    if (!_focused || event is! PointerScrollEvent) return;
    if (!_controller.hasClients) return;
    final delta = event.scrollDelta.dy != 0
        ? event.scrollDelta.dy
        : event.scrollDelta.dx;
    if (delta == 0) return;
    final position = _controller.position;
    final target = (_controller.offset + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == _controller.offset) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (mounted && _controller.hasClients) _controller.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) {
    // Arrows only while the rail is hovered. Always-on buttons sat on top of
    // the third card's title and made the whole row look busy; touch users
    // swipe the rail instead, and mouse users can still drag it.
    final showArrows =
        !context.isPhone && widget.children.length > 1 && _hovered;
    return TapRegion(
      onTapInside: (_) => _focus(),
      onTapOutside: (_) {
        if (_focusedRail == this) _focusedRail = null;
        _unfocus();
      },
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          // Hovering away releases the wheel focus, so the page scrolls
          // vertically again without needing an extra click.
          if (_focused) _focused = false;
          if (_focusedRail == this) _focusedRail = null;
        }),
        child: Listener(
          onPointerSignal: _handlePointerSignal,
          child: Stack(
            children: [
              Scrollbar(
                controller: _controller,
                scrollbarOrientation: ScrollbarOrientation.bottom,
                child: SingleChildScrollView(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(bottom: TabangSpace.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < widget.children.length; i++)
                        Padding(
                          padding: EdgeInsets.only(
                            right: i == widget.children.length - 1
                                ? 0
                                : widget.trailingGap,
                          ),
                          child: SizedBox(
                            width: widget.cardWidth,
                            child: widget.children[i],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (showArrows && _canBack)
                Positioned(
                  left: 2,
                  top: 0,
                  bottom: TabangSpace.md,
                  child: Center(
                    child: _arrow(
                      icon: Icons.chevron_left,
                      tooltip: 'Scroll left',
                      enabled: true,
                      onPressed: () => _scrollBy(-widget.cardWidth * 1.15),
                    ),
                  ),
                ),
              if (showArrows && _canForward)
                Positioned(
                  right: 2,
                  top: 0,
                  bottom: TabangSpace.md,
                  child: Center(
                    child: _arrow(
                      icon: Icons.chevron_right,
                      tooltip: 'Scroll right',
                      enabled: true,
                      onPressed: () => _scrollBy(widget.cardWidth * 1.15),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
