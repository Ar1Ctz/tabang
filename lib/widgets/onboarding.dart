import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'layout.dart';
import 'common.dart';
import 'illustrations.dart';

/// True when the signed-in record changed in a way that the shell's cached
/// pages captured in their widget configuration. Preference-only changes
/// (ui mode, notification toggles, onboarding flag) deliberately do not
/// remount pages; those pages read the repository live.
bool shellUserChanged(AppUser before, AppUser after) {
  return before.id != after.id ||
      before.role != after.role ||
      before.bloodType != after.bloodType ||
      before.alias != after.alias ||
      before.photoAsset != after.photoAsset ||
      before.firstName != after.firstName ||
      before.middleName != after.middleName ||
      before.lastName != after.lastName ||
      before.barangay != after.barangay ||
      before.status != after.status;
}

/// A single entry in the first-run walkthrough.
class GuideStep {
  const GuideStep({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;
}

/// Plain-language instructions tailored to the signed-in role.
///
/// The goal is that a first-time smartphone user can finish the three things
/// that matter without reading documentation: complete a profile, find the
/// primary action, and understand who can see their identity.
List<GuideStep> guideStepsFor(AppUser user) {
  switch (user.role) {
    case UserRole.donor:
      return const [
        GuideStep(
          icon: Icons.badge_outlined,
          title: 'Finish your profile',
          body:
              'Add your weight and blood type. Chapter staff check your blood '
              'card before you can appear in the donor list.',
        ),
        GuideStep(
          icon: Icons.toggle_on_outlined,
          title: 'Turn on availability',
          body:
              'In Profile, switch yourself available when you can donate. '
              'TABANG hides you automatically while you recover from a '
              'donation.',
        ),
        GuideStep(
          icon: Icons.campaign_outlined,
          title: 'Answer requests',
          body:
              'Open Requests to see people who need your blood type. Tapping '
              'Respond is only an offer — the requester picks a donor and '
              'confirms you in Messages.',
        ),
        GuideStep(
          icon: Icons.lock_outline,
          title: 'Your name stays private',
          body:
              'Other users only see your nickname. Your real name and number '
              'are shared only if you both agree to reveal them in Messages.',
        ),
      ];
    case UserRole.user:
      return const [
        GuideStep(
          icon: Icons.explore_outlined,
          title: 'Start with Home',
          body:
              'Home shows chapter news, donation drives and guides. You can '
              'look around before you decide to donate.',
        ),
        GuideStep(
          icon: Icons.add_circle_outline,
          title: 'Ask for blood',
          body:
              'Open Requests and tap New request to ask for blood for a '
              'patient. Staff check your documents before donors can see it.',
        ),
        GuideStep(
          icon: Icons.volunteer_activism_outlined,
          title: 'Become a donor later',
          body:
              'Open Donor Hub when you are ready to donate. Staff check your '
              'details before you appear in the donor list.',
        ),
      ];
    case UserRole.recipient:
      return const [
        GuideStep(
          icon: Icons.add_circle_outline,
          title: 'Create a request',
          body:
              'Open Requests and tap New request. TABANG checks the blood bank '
              'first. If supplies are low, donors can see your request.',
        ),
        GuideStep(
          icon: Icons.how_to_reg_outlined,
          title: 'Choose your donor',
          body:
              'When donors respond, open the request and pick who you want. '
              'This opens a private chat with them.',
        ),
        GuideStep(
          icon: Icons.forum_outlined,
          title: 'Plan in Messages',
          body:
              'Use Messages to agree on when and where to donate. You stay '
              'under your nickname until both of you agree to reveal real '
              'names.',
        ),
      ];
    case UserRole.staff:
    case UserRole.admin:
      return const [
        GuideStep(
          icon: Icons.people_outline,
          title: 'Manage accounts',
          body:
              'Open Users to verify blood cards, record donations and warn or '
              'suspend accounts. You cannot change your own account.',
        ),
        GuideStep(
          icon: Icons.inventory_2_outlined,
          title: 'Track inventory',
          body:
              'Inventory shows each unit, where it is stored and when it '
              'expires. Expired bags are left out of every count '
              'automatically.',
        ),
        GuideStep(
          icon: Icons.gavel_outlined,
          title: 'Review reports',
          body:
              'Reports from Messages appear in Users → Moderation. Resolve or '
              'dismiss them there — every action is logged.',
        ),
      ];
  }
}

/// A first-visit tip for one navigation tab.
class TabTour {
  const TabTour({
    required this.icon,
    required this.title,
    required this.body,
    this.points = const [],
  });

  final IconData icon;

  /// Short heading, usually the tab's own name.
  final String title;

  /// One or two sentences shown straight away.
  final String body;

  /// Extra tips revealed by the optional "More details" button.
  final List<String> points;
}

/// The tutorial for [key], worded for the role that is looking at the tab.
/// Returns null for keys that have no tour (or that do not belong to the
/// user's side of the app).
TabTour? tabTourFor(AppUser user, String key) {
  final staff = user.role.isAdminSide;
  if (staff) {
    switch (key) {
      case 'overview':
        return const TabTour(
          icon: Icons.dashboard_rounded,
          title: 'Overview',
          body:
              'Overview is your daily summary of the chapter: how ready the '
              'blood supply is, what is in stock and what changed recently.',
          points: [
            'Tap a blood type card to see its units and when they expire.',
            'The readiness score is recalculated from live chapter data.',
            'Recent activity and account changes are listed further down.',
          ],
        );
      case 'operations':
        return const TabTour(
          icon: Icons.map_rounded,
          title: 'Operations',
          body: 'Choose a page in the Operations group on the sidebar or tap Operations on the bottom bar.',
          points: [
            'Use City map to browse donors, facilities, drives and requests.',
            'Open Inventory for units and requests, or Donor register for donation records.',
            'Use Blood drives to plan drives and Facilities to request a new location.',
          ],
        );
      case 'messages':
        return const TabTour(
          icon: Icons.forum_rounded,
          title: 'Messages',
          body:
              'Messages is where you reply to requesters and donors, and '
              'where the staff room lives. Reported messages are reviewed in '
              'Users → Moderation.',
          points: [
            'Unread conversations show a count badge on this tab.',
            'The chapter account replies with an official verified badge.',
            'Real names stay hidden until both sides accept a reveal.',
          ],
        );
      case 'users':
        return const TabTour(
          icon: Icons.people_rounded,
          title: 'Users',
          body:
              'Users is the list of every account. Use it to verify blood '
              'cards, record donations, warn or suspend accounts, and review '
              'reported conversations.',
          points: [
            'Search or filter by role and status to find an account quickly.',
            'Open an account to warn, suspend or restore it with a written '
                'reason.',
            'Moderation is a tab inside this page, not a separate menu.',
          ],
        );
      default:
        return null;
    }
  }

  switch (key) {
    case 'home':
      return const TabTour(
        icon: Icons.home_rounded,
        title: 'Home',
        body:
            'Home is where chapter news, upcoming blood drives and short '
            'guides appear. Check here first, then open a drive to see where '
            'and when you can donate.',
        points: [
          'The featured card at the top rotates through the latest stories. '
              'Swipe it or tap the arrows to see more.',
          'Open a drive to read the venue and schedule, then book an '
              'appointment at the Blood Bank.',
          'Use the search bar to look up a topic, or pick a category to '
              'narrow the list.',
        ],
      );
    case 'bloodbank':
      return const TabTour(
        icon: Icons.inventory_2_rounded,
        title: 'Blood Bank',
        body:
            'Blood Bank shows the units the chapter holds right now and lets '
            'you book a donation slot. Tap a blood type to see how many units '
            'are available.',
        points: [
          'Pick a blood type or component to see only matching units.',
          'Tap a unit to see where it is stored and when it expires.',
          'Book a slot to donate, or ask for a unit to be held for a patient. '
              'Staff confirm every request after screening.',
        ],
      );
    case 'community':
      return const TabTour(
        icon: Icons.map_rounded,
        title: 'Community',
        body:
            'Community is a map of Digos City showing where donors and open '
            'blood requests are. Use it to see what is happening near you.',
        points: [
          'Tap Donors or Requests above the map to change what the map shows.',
          'Tap a barangay or a pin to see a short summary, then open it for '
              'full details.',
          'The list under the map always matches what the map is showing.',
        ],
      );
    case 'requests':
      if (user.role == UserRole.donor) {
        return const TabTour(
          icon: Icons.campaign_rounded,
          title: 'Requests',
          body: 'Your requests appear first. Open Other requests to see who needs blood.',
          points: [
            'Open a request to read the details. If you are a match and free '
                'to donate, tap Respond.',
            'Responding is only an offer. Wait for the requester to confirm '
                'you in Messages before travelling.',
            'Use New request to ask for blood for a patient, even as a donor.',
          ],
        );
      }
      return const TabTour(
        icon: Icons.campaign_rounded,
        title: 'Requests',
        body:
            'Ask for blood and track your requests here. Your requests appear '
            'first. Open Other requests to see who else needs blood.',
        points: [
          'Tap New request and attach the three required documents.',
          'Chapter staff check the documents before your request is posted. '
              'The result shows on the request card.',
          'When donors respond, open the request to choose who to talk to. '
              'Staff record the donation and mark it fulfilled.',
        ],
      );
    case 'messages':
      return const TabTour(
        icon: Icons.forum_rounded,
        title: 'Messages',
        body:
            'Messages holds your private chats with requesters, donors and '
            'the chapter. Open a conversation to reply.',
        points: [
          'A number badge on this tab means you have unread messages.',
          'The chapter account has a verified badge, so you know a message is '
              'official.',
          'You stay under your nickname until both sides agree to reveal real '
              'names. You can block or report anyone from inside a chat.',
        ],
      );
    case 'donor_hub':
      if (user.role == UserRole.donor) {
        return const TabTour(
          icon: Icons.volunteer_activism_rounded,
          title: 'Donor Hub',
          body:
              'Donor Hub is your donor record: your blood card, when you are '
              'allowed to donate again, and your availability switch.',
          points: [
            'Turn availability on when you can donate so you appear in the '
                'donor list.',
            'After a donation, the app hides you during the rest days '
                'automatically.',
            'Staff must verify your blood card before you show up in the '
                'directory.',
          ],
        );
      }
      return const TabTour(
        icon: Icons.volunteer_activism_rounded,
        title: 'Donor Hub',
        body:
            'Donor Hub is where you sign up as a volunteer donor. Fill in the '
            'form and chapter staff will check your details.',
        points: [
          'Bring a valid ID to the chapter for screening and blood typing.',
          'You can still request blood while your sign-up is being reviewed.',
          'Your real name is never shown on the map or in the donor list.',
        ],
      );
    default:
      return null;
  }
}

/// Every tab-tip key that belongs to [user]'s side of the app.
List<String> tabTourKeysFor(AppUser user) => user.role.isAdminSide
    ? const ['overview', 'operations', 'messages', 'users']
    : const [
        'home',
        'bloodbank',
        'community',
        'requests',
        'messages',
        'donor_hub',
      ];

/// Turns off every remaining tab tip for [user]. The "Skip tutorial" buttons
/// in the welcome guide and on a tip bubble call this. The welcome guide and
/// the About & Help page can still replay any tutorial on request afterwards.
void skipTabTips(AppUser user) {
  final repo = TabangRepository.instance;
  for (final key in tabTourKeysFor(user)) {
    repo.markTabTourSeen(user.id, 'tab:$key');
  }
}

/// Handle to a pointing tip bubble shown by [showTabTip]. The shell keeps it
/// so it can close the bubble when the reader moves to another tab or page.
class TabTipHandle {
  TabTipHandle._(this._entry, this._anchor);

  Rect _anchor;
  void moveTo(Rect anchor) {
    if (_closed || _anchor == anchor) return;
    _anchor = anchor;
    _entry.markNeedsBuild();
  }

  final OverlayEntry _entry;
  bool _closed = false;

  /// True once the bubble has been removed, by its own buttons or [dismiss].
  bool get isClosed => _closed;

  void dismiss() {
    if (_closed) return;
    _closed = true;
    _entry.remove();
    _entry.dispose();
  }
}

/// Shows the first-visit tip for the tab [key] as a small bubble that points
/// at [anchor] — the tab's own rectangle in global coordinates.
///
/// This replaces the old modal tip dialog: nothing is blocked, the page stays
/// usable, and the bubble simply sits beside the tab. "Got it" closes it and
/// remembers it for this account; "More details" expands the extra points in
/// place; "Skip tutorial" turns off every remaining tab tutorial. The full
/// popup is only replayed from About & Help (or the welcome guide at account
/// setup).
///
/// Returns null when the account already saw this tip (or skipped tips), the
/// tab has no tour, or there is no overlay to draw into.
TabTipHandle? showTabTip(
  BuildContext context, {
  required AppUser user,
  required String key,
  required Rect anchor,
}) {
  final repo = TabangRepository.instance;
  final seenKey = 'tab:$key';
  if (repo.hasSeenTabTour(user.id, seenKey)) return null;
  final tour = tabTourFor(user, key);
  if (tour == null) return null;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return null;
  late final TabTipHandle handle;
  final entry = OverlayEntry(
    builder: (overlayContext) => _TabTipBubble(
      tour: tour,
      anchor: handle._anchor,
      onGotIt: () {
        repo.markTabTourSeen(user.id, seenKey);
        handle.dismiss();
      },
      onSkip: () {
        skipTabTips(user);
        handle.dismiss();
      },
    ),
  );
  handle = TabTipHandle._(entry, anchor);
  overlay.insert(entry);
  return handle;
}

/// The non-modal pointing bubble. It never covers the whole screen: only the
/// card itself takes taps, so the page underneath stays fully usable.
class _TabTipBubble extends StatefulWidget {
  const _TabTipBubble({
    required this.tour,
    required this.anchor,
    required this.onGotIt,
    required this.onSkip,
  });

  final TabTour tour;
  final Rect anchor;
  final VoidCallback onGotIt;
  final VoidCallback onSkip;

  @override
  State<_TabTipBubble> createState() => _TabTipBubbleState();
}

class _TabTipBubbleState extends State<_TabTipBubble> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dark = context.isDark;
    final accent = dark ? TabangColors.brandOnDark : TabangColors.crimson;
    final surface = context.surface;
    final border = context.border;
    final radius = BorderRadius.circular(TabangRadius.md);
    final tour = widget.tour;

    final media = MediaQuery.of(context);
    const margin = 12.0;
    final minX = media.padding.left + margin;
    final minY = media.padding.top + margin;
    final right = size.width - media.padding.right - margin;
    final lower =
        size.height -
        math.max(media.viewInsets.bottom, media.padding.bottom) -
        margin;
    final width = math.min(360.0, math.max(0.0, right - minX));
    final maxX = math.max(minX, right - width);
    final above = size.width < TabangBreakpoints.navigationRail;
    final anchor = widget.anchor;
    final left = (above ? anchor.center.dx - 48 : anchor.right + 14).clamp(
      minX,
      maxX,
    );
    // Use the available space, not an estimate of the text height. Expanded
    // tips scroll internally; the dismiss buttons always stay in reach.
    final top = above
        ? minY
        : (anchor.center.dy - 32)
              .clamp(minY, math.max(minY, lower - 285))
              .toDouble();
    final bottomEdge = above
        ? (anchor.top - 12).clamp(math.min(minY, lower), lower)
        : lower;
    final height = math.max(0.0, bottomEdge - top);
    if (width < 100 || height < 84) return const SizedBox.shrink();
    final pointer = above ? anchor.center.dx - left : anchor.center.dy - top;

    final card = Material(
      key: const ValueKey('tabTipCard'),
      elevation: Theme.of(context).dialogTheme.elevation ?? 12,
      shadowColor: Theme.of(context).dialogTheme.shadowColor,
      surfaceTintColor: Colors.transparent,
      color: surface,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: border),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  primary: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: dark ? 0.2 : 0.1),
                              borderRadius: BorderRadius.circular(
                                TabangRadius.sm,
                              ),
                            ),
                            child: Icon(tour.icon, size: 17, color: accent),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'TUTORIAL · ${tour.title.toUpperCase()}',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.8,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tour.body,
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
                          ),
                          IconButton(
                            key: const ValueKey('tabTipClose'),
                            tooltip: 'Close tip',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: context.textMuted,
                            ),
                            onPressed: widget.onGotIt,
                          ),
                        ],
                      ),
                      if (_expanded && tour.points.isNotEmpty)
                        Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(top: 10, right: 8),
                          padding: const EdgeInsets.fromLTRB(10, 9, 10, 2),
                          decoration: BoxDecoration(
                            color: context.surfaceAlt,
                            borderRadius: BorderRadius.circular(
                              TabangRadius.sm,
                            ),
                            border: Border.all(color: border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final point in tour.points)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 7),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 1),
                                        child: Icon(
                                          Icons.check_circle_outline_rounded,
                                          size: 16,
                                          color: accent,
                                        ),
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          point,
                                          style: TextStyle(
                                            fontSize: 13,
                                            height: 1.4,
                                            fontWeight: FontWeight.w500,
                                            color: context.textColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      // "More details" gets its own line on the left. The two closing
                      // actions sit on a separate right-aligned row with a clear gap,
                      // so the three buttons never crowd each other on a phone.
                      if (tour.points.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            key: const ValueKey('tabTipMore'),
                            onPressed: () =>
                                setState(() => _expanded = !_expanded),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(0, 38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              textStyle: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            icon: Icon(
                              _expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _expanded ? 'Show less' : 'More details',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 4, top: 2),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          key: const ValueKey('tabTipSkip'),
                          onPressed: widget.onSkip,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            foregroundColor: context.textMuted,
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          child: const Text('Skip tutorial'),
                        ),
                        const SizedBox(width: 10),
                        FilledButton(
                          key: const ValueKey('tabTipGotIt'),
                          onPressed: widget.onGotIt,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 38),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            textStyle: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          child: const Text('Got it'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Positioned(
      left: left,
      top: above ? null : top,
      bottom: above ? size.height - bottomEdge : null,
      width: width,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height),
        child: CustomPaint(
          foregroundPainter: _TipPointer(above, pointer, surface, border),
          child: card,
        ),
      ),
    );
  }
}

/// Only paint the outward triangle. A rotated square also painted its inner
/// corner over the button when it pointed down below 'Got it'.
class _TipPointer extends CustomPainter {
  const _TipPointer(this.above, this.position, this.surface, this.border);
  final bool above;
  final double position;
  final Color surface;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final extent = above ? size.width : size.height;
    if (extent < 44) return;
    final center = position.clamp(22.0, extent - 22);
    canvas.save();
    if (above) {
      canvas.translate(center, size.height);
    } else {
      canvas.translate(0, center);
      canvas.rotate(math.pi / 2);
    }
    final triangle = Path()
      ..moveTo(-10, -1)
      ..lineTo(0, 9)
      ..lineTo(10, -1);
    canvas.drawPath(triangle, Paint()..color = surface);
    canvas.drawPath(
      triangle,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TipPointer old) =>
      old.above != above ||
      old.position != position ||
      old.surface != surface ||
      old.border != border;
}

/// The full popup for one tab. It is only opened on request from the About &
/// Help page (or during account setup); first visits use the pointing bubble
/// from [showTabTip] instead. "More details" expands the extra tips in
/// place; "Got it" closes the tip.
Future<void> showTabTourDialog(BuildContext context, TabTour tour) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => _TabTourDialog(tour: tour),
  );
}

class _TabTourDialog extends StatefulWidget {
  const _TabTourDialog({required this.tour});

  final TabTour tour;

  @override
  State<_TabTourDialog> createState() => _TabTourDialogState();
}

class _TabTourDialogState extends State<_TabTourDialog> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final tour = widget.tour;
    final crimson = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return TabangDialog(
      title: tour.title,
      subtitle: 'Tutorial',
      icon: tour.icon,
      maxWidth: 420,
      actions: TabangDialogActions(
        leading: [
          if (tour.points.isNotEmpty)
            TextButton.icon(
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(
                _expanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 19,
              ),
              label: Text(_expanded ? 'Show less' : 'More details'),
            ),
        ],
        trailing: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tour.body,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              fontWeight: FontWeight.w500,
              color: context.textColor,
            ),
          ),
          if (_expanded && tour.points.isNotEmpty) ...[
            const SizedBox(height: TabangSpace.md),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              decoration: BoxDecoration(
                color: context.surfaceAlt,
                borderRadius: BorderRadius.circular(TabangRadius.md),
                border: Border.all(color: context.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final point in tour.points)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(
                              Icons.check_circle_outline_rounded,
                              size: 17,
                              color: crimson,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              point,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                fontWeight: FontWeight.w500,
                                color: context.textColor,
                              ),
                            ),
                          ),
                        ],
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

/// First-run walkthrough. Shows once per account; users can replay it from
/// About & Help at any time.
///
/// Clean and scannable: a welcome header, one tile per step and a single
/// primary button. The old quick-answers accordion inside the guide made it
/// long and repetitive with About & Help, so the FAQ now lives there only.
///
/// Returns `true` only when the reader pressed "Start exploring". Closing the
/// dialog any other way — "Skip tutorial" or tapping outside — returns
/// `false`, so a caller replaying the guide (About & Help) can send the
/// reader to Home only when they asked to start.
Future<bool> showWelcomeGuide(
  BuildContext context,
  AppUser user, {
  bool markSeen = true,
}) async {
  final steps = guideStepsFor(user);
  var start = false;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Material(
          color: dialogContext.surface,
          borderRadius: BorderRadius.circular(TabangRadius.lg),
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(TabangRadius.lg),
              border: Border.all(color: dialogContext.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const TabangIllustration(
                              TabangArt.welcome,
                              size: 76,
                            ),
                            const SizedBox(width: TabangSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Welcome, ${user.alias}',
                                    style: TextStyle(
                                      fontSize: 21,
                                      height: 1.2,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.3,
                                      color: dialogContext.textColor,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${steps.length} quick things to know '
                                    'before you start.',
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                      fontWeight: FontWeight.w500,
                                      color: dialogContext.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: TabangSpace.lg),
                        for (var i = 0; i < steps.length; i++) ...[
                          _GuideRow(index: i + 1, step: steps[i]),
                          if (i != steps.length - 1)
                            const SizedBox(height: TabangSpace.sm),
                        ],
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.lightbulb_outline_rounded,
                            size: 17,
                            color: dialogContext.textMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Each tab shows a short tutorial the first time '
                              'you open it.',
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.4,
                                fontWeight: FontWeight.w500,
                                color: dialogContext.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: TabangSpace.md),
                      SizedBox(
                        height: 48,
                        child: FilledButton(
                          key: const ValueKey('welcomeStart'),
                          onPressed: () {
                            start = true;
                            Navigator.pop(dialogContext);
                          },
                          child: const Text('Start exploring'),
                        ),
                      ),
                      const SizedBox(height: 2),
                      TextButton(
                        key: const ValueKey('welcomeSkipTips'),
                        onPressed: () {
                          // Turn off every remaining tutorial, then close.
                          skipTabTips(user);
                          Navigator.pop(dialogContext);
                        },
                        child: const Text('Skip tutorial'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  if (markSeen) {
    final repo = TabangRepository.instance;
    repo.completeOnboarding(user.id);
    repo.markTabTourSeen(user.id, 'welcome');
  }
  return start;
}

/// Shows the welcome guide the first time an account reaches its shell —
/// right after "Get started" is saved for new accounts, and once for older
/// accounts that have not seen it yet.
Future<void> maybeShowWelcomeGuide(BuildContext context, AppUser user) async {
  final repo = TabangRepository.instance;
  if (user.onboardingCompleted && repo.hasSeenTabTour(user.id, 'welcome')) {
    return;
  }
  if (!context.mounted) return;
  await showWelcomeGuide(context, user);
}

class _GuideRow extends StatelessWidget {
  const _GuideRow({required this.index, required this.step});

  final int index;
  final GuideStep step;

  @override
  Widget build(BuildContext context) {
    final crimson = context.isDark
        ? const Color(0xFFFFB4A8)
        : TabangColors.crimson;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.md),
        border: Border.all(color: context.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.isDark
                      ? TabangColors.crimson.withValues(alpha: 0.22)
                      : TabangColors.crimsonSoft,
                  borderRadius: BorderRadius.circular(TabangRadius.sm),
                ),
                child: Icon(step.icon, size: 19, color: crimson),
              ),
              Positioned(
                right: -7,
                top: -7,
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: context.isDark
                        ? const Color(0xFFE0554B)
                        : TabangColors.crimson,
                    shape: BoxShape.circle,
                    border: Border.all(color: context.surfaceAlt, width: 2),
                  ),
                  child: Text(
                    '$index',
                    style: const TextStyle(
                      fontSize: 10,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w800,
                    color: context.textColor,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  step.body,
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
