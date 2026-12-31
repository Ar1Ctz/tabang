import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/repository.dart';
import '../theme.dart';
import 'card_actions.dart';
import 'common.dart';
import 'request_document_list.dart';

/// Shared footer for the Operations map, request queue and booked slots.
/// Keep secondary tools apart from decisions; never compress the button labels.
class RequestDialogActions extends StatelessWidget {
  const RequestDialogActions({
    super.key,
    required this.width,
    this.onRequester,
    this.printAction,
    this.onReject,
    this.primary,
  });

  final double width;
  final VoidCallback? onRequester, onReject;
  final Widget? printAction, primary;

  static final textStyle = TextButton.styleFrom(
    minimumSize: const Size(0, 40),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  @override
  Widget build(BuildContext context) {
    final tools = <Widget>[
      if (printAction != null) printAction!,
      if (onRequester != null)
        TextButton(
          style: textStyle,
          onPressed: onRequester,
          child: const Text('Requester details'),
        ),
    ];
    final close = TextButton(
      style: textStyle.copyWith(
        foregroundColor: WidgetStatePropertyAll(context.textColor),
      ),
      onPressed: () => Navigator.pop(context),
      child: const Text('Close'),
    );
    final reject = onReject == null
        ? null
        : TextButton(
            style: textStyle.copyWith(
              foregroundColor: WidgetStatePropertyAll(
                context.isDark
                    ? TabangColors.dangerOnDark
                    : TabangColors.danger,
              ),
            ),
            onPressed: onReject,
            child: const Text('Reject'),
          );
    // Short dialogs need only one line. On phones move tools above decisions
    // so Close and Reject still sit at opposite ends.
    final separateTools =
        tools.isNotEmpty &&
        (primary != null ||
            printAction != null ||
            (reject != null &&
                MediaQuery.sizeOf(context).width <
                    420 * MediaQuery.textScalerOf(context).scale(1)));
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (separateTools) ...[
            SpacedCardActions(children: tools),
            Divider(height: 16, color: context.border),
          ],
          SpacedCardActions(
            children: [
              if (!separateTools) ...tools,
              if (primary != null && reject != null) reject,
              close,
              if (primary != null) primary! else if (reject != null) reject,
            ],
          ),
        ],
      ),
    );
  }
}

/// Sends the requester a chapter message about their request.
///
/// Verification and rejection change what the requester can expect, so both
/// write to their Messages thread instead of leaving them to discover the state
/// change on their own. The thread is created on first contact, and the message
/// is posted as the official chapter identity.
void notifyRequester(TabangRepository repo, BloodRequest request, String text) {
  repo.startConversation(
    initiatorId: TabangRepository.chapterAccountId,
    otherId: request.requesterId,
    firstMessage: text,
  );
}

/// Staff verification for a submitted blood request.
///
/// This is also where a booked slot is confirmed: the request's
/// `scheduledFor` is the appointment now, so verification opens the request
/// and (for a blood-bank request) holds compatible units.
Future<void> showVerifyRequestDialog(
  BuildContext context,
  BloodRequest request, {
  required AppUser actor,
}) {
  final repo = TabangRepository.instance;
  final assignable = request.source == RequestSource.bloodBank
      ? repo
            .compatibleUnitsFor(
              recipientType: request.bloodType,
              component: request.component,
            )
            .take(request.unitsNeeded)
            .toList(growable: false)
      : const <BloodUnit>[];

  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Verify request ${request.id}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Open the attached files and check the booked slot. Donors are '
                'never asked before verification.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.5,
                  color: dialogContext.textMuted,
                ),
              ),
              const SizedBox(height: TabangSpace.md),
              Text(
                'Attached documents',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: dialogContext.textColor,
                ),
              ),
              const SizedBox(height: 4),
              RequestDocumentList(
                documents: request.documents,
                dense: true,
                allowPrint: true,
              ),
              if (request.scheduledFor != null) ...[
                const SizedBox(height: TabangSpace.sm),
                Text(
                  'Booked slot: ${formatDateTime(request.scheduledFor!)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (assignable.isNotEmpty) ...[
                const SizedBox(height: TabangSpace.sm),
                Text(
                  'Holds attached on approval: '
                  '${assignable.map((unit) => unit.barcode).join(', ')}',
                  style: const TextStyle(fontSize: 12.5),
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
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final ok = repo.verifyRequest(
              request.id,
              actorId: actor.id,
              unitIds: assignable.map((unit) => unit.barcode).toList(),
            );
            // Tell the requester, in their own Messages thread, so a verified
            // request does not sit silently waiting for them to check the app.
            if (ok) {
              notifyRequester(
                repo,
                request,
                'Your request ${request.id} (${request.bloodType.label} '
                '${request.component.label}) has been verified. '
                '${request.scheduledFor == null ? 'The chapter will confirm the details here.' : 'Your appointment is confirmed. Open Requests for the details.'}',
              );
            }
            Navigator.pop(dialogContext);
            ScaffoldMessenger.of(context).showSnackBar(
              TabangSnackBar(
                content: Text(
                  ok
                      ? 'Request ${request.id} verified and opened.'
                      : 'Could not verify ${request.id}.',
                ),
                // Verifying also confirms the booked slot; the undo returns
                // the request to the review queue and releases any holds.
                action: ok
                    ? SnackBarAction(
                        label: 'Undo',
                        onPressed: () {
                          final reverted = repo.revertRequestVerification(
                            request.id,
                            actorId: actor.id,
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            TabangSnackBar(
                              content: Text(
                                reverted
                                    ? 'Verification undone. ${request.id} is '
                                          'back in review.'
                                    : 'Could not undo the verification. '
                                          'Fulfilment may have started.',
                              ),
                            ),
                          );
                        },
                      )
                    : null,
              ),
            );
          },
          child: const Text('Verify and open'),
        ),
      ],
    ),
  );
}

/// Reject a submitted request with a reason the requester can read.
Future<void> showRejectRequestDialog(
  BuildContext context,
  BloodRequest request, {
  required AppUser actor,
}) {
  final repo = TabangRepository.instance;
  final reasonController = TextEditingController();
  final allowUndo = request.isAwaitingReview;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Reject request ${request.id}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              request.isAwaitingReview
                  ? 'The requester sees this reason, so be specific about the '
                        'document or detail that needs fixing.'
                  : 'This request is already ${request.status.label.toLowerCase()}. '
                        'Rejecting it closes the request, releases any held '
                        'units and declines pending donor offers. The requester '
                        'sees this reason.',
              style: const TextStyle(fontSize: 12.5, height: 1.5),
            ),
            const SizedBox(height: TabangSpace.md),
            TextField(
              controller: reasonController,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Reason for rejection',
                hintText: 'e.g. No transfusion slip attached yet',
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
        FilledButton(
          onPressed: () {
            final ok = repo.rejectRequest(
              request.id,
              actorId: actor.id,
              reason: reasonController.text,
            );
            if (ok) {
              notifyRequester(
                repo,
                request,
                request.isAwaitingReview
                    ? 'Your request ${request.id} was reviewed and could not '
                          'be approved. Reason: ${reasonController.text.trim()}'
                    : 'Your request ${request.id} was closed after review. '
                          'Reason: ${reasonController.text.trim()}',
              );
            }
            Navigator.pop(dialogContext);
            ScaffoldMessenger.of(context).showSnackBar(
              TabangSnackBar(
                content: Text(
                  ok
                      ? 'Request ${request.id} rejected with a reason.'
                      : 'Enter a reason before rejecting.',
                ),
                duration: const Duration(seconds: 6),
                action: ok && allowUndo
                    ? SnackBarAction(
                        label: 'Undo',
                        onPressed: () {
                          final undone = repo.undoRejectRequest(
                            request.id,
                            actorId: actor.id,
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            TabangSnackBar(
                              content: Text(
                                undone
                                    ? 'Request ${request.id} is back in the '
                                          'review queue.'
                                    : 'That rejection can no longer be undone.',
                              ),
                            ),
                          );
                        },
                      )
                    : null,
              ),
            );
          },
          child: const Text('Reject request'),
        ),
      ],
    ),
  );
}
