import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme.dart';
import 'common.dart';
import 'directory_card.dart';

/// Map summaries show identity, place and priority. Staff queues can opt in
/// to the product, facility and schedule without duplicating the layout.
class RequestListCard extends StatelessWidget {
  const RequestListCard({
    super.key,
    required this.request,
    this.requester,
    this.actions = const [],
    this.onTap,
    this.onTapHint,
    this.highlighted = false,
    this.showFacts = false,
    this.trailing,
    this.showPatientName = false,
  });

  final BloodRequest request;

  /// The account that posted the request. Their illustration is shown as the
  /// card's avatar; it is fictional artwork, never a real photo.
  final AppUser? requester;

  /// Trailing action buttons, supplied by the surface that shows the card.
  /// Laid out in an inline [Wrap] for compact text actions, matching
  /// [DonorListCard].
  final List<Widget> actions;

  final VoidCallback? onTap;

  /// Tooltip for the card tap, when [onTap] is set.
  final String? onTapHint;

  /// Outlines the card as the transient jump target after an "Open in
  /// Requests" hand-off.
  final bool highlighted, showFacts;
  final Widget? trailing;

  /// Staff surfaces lead with the patient's recorded name and keep the
  /// tokenized reference as the extra look-up line. Community boards leave
  /// this false so the public card only ever shows the token.
  final bool showPatientName;

  /// Short product name for the subtitle so it fits beside the blood-type
  /// chip and status pills on a narrow map panel.
  static String _componentName(BloodComponent component) => switch (component) {
    BloodComponent.wholeBlood => 'Whole blood',
    BloodComponent.packedRbc => 'Packed RBC',
    BloodComponent.platelets => 'Platelets',
    BloodComponent.plasma => 'Plasma',
  };

  @override
  Widget build(BuildContext context) {
    final units =
        '${request.unitsNeeded} unit${request.unitsNeeded == 1 ? '' : 's'}';
    final named = showPatientName && request.hasPatientName;
    final title = showPatientName
        ? request.staffPatientLabel
        : request.patientAlias;
    final reference = named ? '${request.patientAlias} · ' : '';
    return DirectoryCard(
      title: title,
      subtitle: showFacts
          ? '$reference${_componentName(request.component)} · $units'
          : '$reference${request.barangay}',
      photoAsset: requester?.photoAsset,
      credit: request.patientAlias,
      bloodType: request.bloodType,
      status: StatusPill(
        request.urgency.label,
        tone: toneForUrgency(request.urgency),
        dense: true,
        compact: true,
      ),
      secondary: StatusPill(
        request.status.label,
        tone: toneForRequest(request.status),
        dense: true,
        compact: true,
      ),
      highlighted: highlighted,
      onTap: onTap,
      onTapHint: onTapHint,
      actions: actions,
      trailing: trailing,
      facts: !showFacts
          ? null
          : Wrap(
              spacing: TabangSpace.md,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _fact(context, Icons.local_hospital_outlined, request.hospital),
                _fact(context, Icons.place_outlined, request.barangay),
                if (request.scheduledFor != null)
                  _fact(
                    context,
                    Icons.event_outlined,
                    formatDateTime(request.scheduledFor!),
                  ),
              ],
            ),
    );
  }

  Widget _fact(BuildContext context, IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: context.textMuted),
        const SizedBox(width: 4),
        // The fact sits in a Wrap: Flexible lets a long place or date wrap
        // inside the card instead of pushing the row past its edge.
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 13.5, color: context.textMuted),
          ),
        ),
      ],
    );
  }
}

/// Staff map and request queue use the same permission-gated action pair.
List<Widget> requestReviewActions(
  BuildContext context,
  BloodRequest request, {
  required bool canAct,
  required VoidCallback onReject,
  required VoidCallback onVerify,
  required VoidCallback onFulfil,
}) {
  if (!canAct || !request.canBeRejected) return const [];
  return [
    TextButton(
      onPressed: onReject,
      style: TextButton.styleFrom(
        foregroundColor: context.isDark
            ? TabangColors.dangerOnDark
            : TabangColors.danger,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: const Text('Reject', maxLines: 1),
    ),
    if (request.isAwaitingReview || request.canBeFulfilled)
      FilledButton(
        onPressed: request.isAwaitingReview ? onVerify : onFulfil,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            request.isAwaitingReview ? 'Verify' : 'Mark fulfilled',
            maxLines: 1,
            softWrap: false,
          ),
        ),
      )
    else
      const StatusPill(
        'Awaiting donor',
        tone: Tone.warning,
        dense: true,
        compact: true,
      ),
  ];
}
