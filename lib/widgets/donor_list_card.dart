import 'package:flutter/material.dart';

import '../core/eligibility.dart';
import '../core/models.dart';
import 'common.dart';
import 'directory_card.dart';

/// One donor row, shared by Find Donor and the staff Operations map.
///
/// Both surfaces show the same facts — photo, blood type, alias, barangay,
/// eligibility and coordination status — so a donor reads identically to a
/// community user and to chapter staff. Only the trailing [actions] and what
/// tapping the card does differ, which the caller supplies.
class DonorListCard extends StatelessWidget {
  const DonorListCard({
    super.key,
    required this.donor,
    required this.eligibility,
    this.commitmentId,
    this.onTap,
    this.onTapHint,
    this.actions = const [],
  });

  final AppUser donor;
  final EligibilityResult eligibility;

  /// Active request this donor is already coordinating, if any. Shown as a
  /// pill so the same donor is not reserved for two requests at once.
  final String? commitmentId;

  final VoidCallback? onTap;

  /// Tooltip for the card tap, when [onTap] is set.
  final String? onTapHint;

  /// Trailing action buttons; each surface passes the ones that make sense for
  /// the viewer (a donor can message a peer, staff open the account record).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return DirectoryCard(
      title: donor.mapHandle,
      subtitle: donor.shareBarangay ? donor.barangay : 'Barangay hidden',
      photoAsset: donor.photoAsset,
      credit: donor.mapHandle,
      bloodType: donor.bloodType,
      onTap: onTap,
      onTapHint: onTapHint,
      actions: actions,
      status: StatusPill(
        eligibility.isEligible ? 'Eligible' : 'Cooldown',
        tone: toneForEligibility(eligibility),
        dense: true,
        compact: true,
      ),
      secondary: commitmentId == null
          ? null
          : Tooltip(
              message: 'This donor is already selected for another active request. They stay visible, but cannot be reserved for two requests at once.',
              child: StatusPill(
                'Coordinating · $commitmentId',
                tone: Tone.info,
                dense: true,
                compact: true,
              ),
            ),
    );
  }
}
