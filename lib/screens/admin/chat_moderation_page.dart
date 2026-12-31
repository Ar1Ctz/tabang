import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/repository.dart';
import '../../theme.dart';
import '../../widgets/chapter_identity.dart';
import '../../widgets/common.dart';
import '../../widgets/illustrations.dart';

/// Chat moderation console.
///
/// Staff review flagged conversations, clear or escalate flags, mute threads
/// and reply to the official chapter thread. The previous build displayed
/// moderation data but every action was inert; these buttons mutate the shared
/// repository.
class ChatModerationPage extends StatefulWidget {
  const ChatModerationPage({
    super.key,
    required this.currentUser,
    this.embedded = false,
  });

  final AppUser currentUser;

  /// True when the page is a tab inside another workspace (Users), which
  /// supplies the surrounding padding and section switch.
  final bool embedded;

  @override
  State<ChatModerationPage> createState() => _ChatModerationPageState();
}

class _ChatModerationPageState extends State<ChatModerationPage> {
  final TabangRepository _repo = TabangRepository.instance;
  final TextEditingController _reply = TextEditingController();

  String? _selectedThreadId;
  bool _onlyFlagged = true;

  /// Warn and suspend live here rather than on the Users rows: this is the
  /// discipline surface, so staff find a person by typing their name.
  final TextEditingController _peopleSearch = TextEditingController();
  String _peopleQuery = '';

  @override
  void initState() {
    super.initState();
    _repo.addListener(_refresh);
  }

  @override
  void dispose() {
    _repo.removeListener(_refresh);
    _reply.dispose();
    _peopleSearch.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  List<ChatThread> get _threads {
    var all = _repo.threads;
    if (_onlyFlagged) {
      all = all.where((t) => t.hasFlaggedMessages).toList();
    }
    return [...all]..sort((a, b) {
      final aTime =
          a.lastMessage?.sentAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime =
          b.lastMessage?.sentAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
  }

  String _pairLabel(ChatThread thread) {
    final a = _repo.isChapterAccount(thread.participantAId)
        ? TabangRepository.chapterName
        : thread.participantAAlias;
    final b = _repo.isChapterAccount(thread.participantBId)
        ? TabangRepository.chapterName
        : thread.participantBAlias;
    return '$a ↔ $b';
  }

  bool _canReply(ChatThread thread) =>
      thread.participantAId == widget.currentUser.id ||
      thread.participantBId == widget.currentUser.id ||
      _repo.isChapterThread(thread);

  void _sendReply(ChatThread thread) {
    final text = _reply.text.trim();
    if (text.isEmpty || !_canReply(thread)) return;
    // If the signed-in operator is not a participant (for example an admin
    // answering a donor's registration thread), the reply goes out under the
    // official chapter identity rather than impersonating a person.
    final senderId =
        thread.participantAId == widget.currentUser.id ||
            thread.participantBId == widget.currentUser.id
        ? widget.currentUser.id
        : TabangRepository.chapterAccountId;
    _repo.sendMessage(thread.id, senderId, text);
    _reply.clear();
    setState(() {});
  }

  ChatThread? get _active {
    final threads = _threads;
    if (threads.isEmpty) return null;
    for (final t in threads) {
      if (t.id == _selectedThreadId) return t;
    }
    return threads.first;
  }

  @override
  Widget build(BuildContext context) {
    final threads = _threads;
    final active = _active;
    final flaggedTotal = _repo.threads.fold<int>(
      0,
      (sum, t) => sum + t.flaggedCount,
    );
    final openReports = _repo.reports
        .where((r) => r.status == ReportStatus.open)
        .length;

    // Phones: one pane at a time. Wide screens keep the list + detail split.
    final compact = MediaQuery.sizeOf(context).width < 860;
    if (compact && _selectedThreadId != null && active != null) {
      return _buildDetail(
        context,
        active,
        onBack: () => setState(() => _selectedThreadId = null),
      );
    }
    if (compact) {
      return _buildCompactList(context, threads, flaggedTotal, openReports);
    }

    return Row(
      children: [
        // Thread list
        Container(
          width: 320,
          decoration: BoxDecoration(
            color: context.surface,
            border: Border(right: BorderSide(color: context.border)),
          ),
          child: Column(
            children: [
              _buildSidebarHeader(
                context,
                flaggedTotal: flaggedTotal,
                openReports: openReports,
              ),
              Divider(height: 1, color: context.border),
              Expanded(
                child: threads.isEmpty
                    ? const EmptyState(
                        art: TabangArt.messages,
                        title: 'No flagged conversations',
                        message: 'Nothing needs review right now.',
                      )
                    : ListView.builder(
                        itemCount: threads.length,
                        itemBuilder: (context, i) {
                          final thread = threads[i];
                          final selected = active?.id == thread.id;
                          return Material(
                            color: selected
                                ? (context.isDark
                                      ? const Color(0xFF3A1917)
                                      : TabangColors.crimsonSoft)
                                : Colors.transparent,
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _selectedThreadId = thread.id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: TabangSpace.lg,
                                  vertical: TabangSpace.md,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _pairLabel(thread),
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: context.textColor,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (thread.hasFlaggedMessages)
                                          StatusPill(
                                            '${thread.flaggedCount}',
                                            tone: Tone.danger,
                                            dense: true,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      thread.lastMessage?.text ?? 'No messages',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: context.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),

        // Detail
        Expanded(
          child: _peopleQuery.trim().isNotEmpty
              ? _buildPeopleResults(context)
              : active == null
              ? const EmptyState(
                  art: TabangArt.messages,
                  title: 'Select a conversation',
                  message:
                      'Flagged messages are highlighted in red with the reason '
                      'TABANG assigned automatically.',
                )
              : _buildDetail(context, active),
        ),
      ],
    );
  }

  /// People matching the moderation search, with the discipline actions.
  ///
  /// Warn and Suspend used to sit on every row of the Users page, where they
  /// were one mis-tap away from an unrelated account. They live here now, so
  /// the same page that shows the flagged history is the one that acts on it.
  Widget _buildPeopleResults(BuildContext context) {
    final query = _peopleQuery.trim().toLowerCase();
    final people =
        _repo.users
            .where(
              (user) =>
                  user.mapHandle.toLowerCase().contains(query) ||
                  user.fullName.toLowerCase().contains(query) ||
                  user.barangay.toLowerCase().contains(query),
            )
            .toList()
          ..sort((a, b) => a.mapHandle.compareTo(b.mapHandle));

    if (people.isEmpty) {
      return const EmptyState(
        art: TabangArt.search,
        title: 'No account matches',
        message: 'Search by alias, real name or barangay.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(TabangSpace.lg),
      itemCount: people.length,
      separatorBuilder: (_, __) => const SizedBox(height: TabangSpace.sm),
      itemBuilder: (context, index) {
        final user = people[index];
        final suspended = user.status == AccountStatus.suspended;
        return SurfaceCard(
          padding: const EdgeInsets.all(TabangSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${user.alias} · ${user.role.label}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: context.textColor,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  StatusPill(user.status.label, dense: true),
                ],
              ),
              Text(
                '${user.fullName} · ${user.barangay} · '
                '${user.warningCount} warning'
                '${user.warningCount == 1 ? '' : 's'}',
                style: TextStyle(fontSize: 12.5, color: context.textMuted),
              ),
              const SizedBox(height: TabangSpace.sm),
              Wrap(
                spacing: TabangSpace.md,
                runSpacing: TabangSpace.sm,
                children: [
                  if (!suspended)
                    OutlinedButton(
                      onPressed: () => _warnPerson(user),
                      child: const Text('Warn'),
                    ),
                  TextButton(
                    onPressed: () => _toggleSuspension(user),
                    child: Text(suspended ? 'Reinstate' : 'Suspend'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _warnPerson(AppUser user, {String? initialReason}) async {
    final reason = TextEditingController(text: initialReason);
    String? error;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Warn ${user.alias}?'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The account holder sees your message at their next sign-in '
                  'and in Profile > Account standing. Explain what happened, '
                  'why it matters and what they should do differently. Three '
                  'warnings suspend the account automatically.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: dialogContext.textMuted,
                  ),
                ),
                const SizedBox(height: TabangSpace.md),
                TextField(
                  controller: reason,
                  autofocus: true,
                  maxLines: 4,
                  onChanged: (_) {
                    if (error != null) setDialogState(() => error = null);
                  },
                  decoration: InputDecoration(
                    labelText: 'Warning message',
                    hintText:
                        'e.g. You missed a confirmed slot without messaging '
                        'the requester. Cancel at least 12 hours ahead.',
                    errorText: error,
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (reason.text.trim().isEmpty) {
                  setDialogState(
                    () =>
                        error = 'Enter the specific message the user will see.',
                  );
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Issue warning'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final warned = _repo.warnUser(
      user.id,
      reason: reason.text,
      actorId: widget.currentUser.id,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          warned
              ? 'Warning recorded for ${user.alias}. They will see it at '
                    'their next sign-in and in Profile.'
              : 'That account cannot be warned.',
        ),
        duration: const Duration(seconds: 6),
        action: warned
            ? SnackBarAction(
                label: 'Undo',
                onPressed: () => _repo.revokeWarning(
                  user.id,
                  actorId: widget.currentUser.id,
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _toggleSuspension(AppUser user) async {
    final suspended = user.status == AccountStatus.suspended;
    final ok = await confirmAction(
      context,
      title: suspended ? 'Reinstate this account?' : 'Suspend this account?',
      message: suspended
          ? '${user.alias} regains access and reappears in the donor directory.'
          : '${user.alias} loses access and is removed from the donor '
                'directory immediately.',
      confirmLabel: suspended ? 'Reinstate' : 'Suspend',
      destructive: !suspended,
    );
    if (!ok || !mounted) return;
    _repo.setUserStatus(
      user.id,
      suspended ? AccountStatus.verified : AccountStatus.suspended,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          suspended
              ? '${user.alias} was reinstated.'
              : '${user.alias} was suspended.',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _repo.setUserStatus(
            user.id,
            suspended ? AccountStatus.suspended : AccountStatus.verified,
          ),
        ),
      ),
    );
  }

  /// Header for the thread column, shared by the desktop sidebar and the
  /// phone list.
  ///
  /// Two different jobs used to be mixed into one stack of controls: filtering
  /// the thread list, and acting on accounts. They are separate groups now —
  /// title + filter for the list, then a tinted "Accounts & reports" panel
  /// holding the person search, user reports and the keyword lists.
  Widget _buildSidebarHeader(
    BuildContext context, {
    required int flaggedTotal,
    required int openReports,
  }) {
    const buttonStyle = ButtonStyle(
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
      minimumSize: WidgetStatePropertyAll(Size(0, 40)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    final reportsLabel = Text(
      openReports == 0 ? 'User reports' : 'User reports ($openReports)',
    );
    // Open reports get the tonal fill so they stand out from the neutral
    // keyword-list button beside them.
    final reportsButton = openReports > 0
        ? FilledButton.tonal(
            key: const ValueKey('moderationReports'),
            onPressed: () => _showReportsDialog(context),
            style: buttonStyle,
            child: reportsLabel,
          )
        : OutlinedButton(
            key: const ValueKey('moderationReports'),
            onPressed: () => _showReportsDialog(context),
            style: buttonStyle,
            child: reportsLabel,
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TabangSpace.lg,
        TabangSpace.lg,
        TabangSpace.lg,
        TabangSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Moderation',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.1,
                    color: context.textColor,
                  ),
                ),
              ),
              StatusPill(
                '$flaggedTotal flagged',
                tone: flaggedTotal > 0 ? Tone.danger : Tone.success,
                dense: true,
              ),
              const SizedBox(width: 2),
              const HelpTip(
                title: 'Moderation console',
                message:
                    'Flags come from the keyword lists, not a hidden '
                    'AI judgement. Open a thread to see which phrase '
                    'matched, then clear the flag or escalate it to '
                    'a formal warning.\n\n'
                    'User reports carry the reporter\'s explanation. '
                    'Resolving a report records the outcome for both '
                    'sides. Suspension removes the account from the '
                    'donor directory until it is reinstated.\n\n'
                    'Warnings are capped at three. Muting a thread '
                    'stops new messages without deleting history.',
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Flags are keyword hits, not a hidden AI judgement. Staff can see
          // the exact phrases and extend the list.
          Text(
            'Flags come from keyword lists. Open a thread to see which phrase '
            'matched each message.',
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: context.textMuted,
            ),
          ),
          const SizedBox(height: TabangSpace.md),
          FilterChip(
            key: const ValueKey('moderationFlaggedOnly'),
            label: const Text('Flagged only'),
            selected: _onlyFlagged,
            onSelected: (value) => setState(() => _onlyFlagged = value),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          const SizedBox(height: TabangSpace.md),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(TabangSpace.md),
            decoration: BoxDecoration(
              color: context.surfaceAlt,
              borderRadius: BorderRadius.circular(TabangRadius.sm),
              border: Border.all(color: context.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Accounts & reports',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                    color: context.textMuted,
                  ),
                ),
                const SizedBox(height: TabangSpace.sm),
                // Disciplining an account happens here: type a name to pull
                // that person up with Warn and Suspend.
                TextField(
                  controller: _peopleSearch,
                  onChanged: (value) => setState(() => _peopleQuery = value),
                  style: const TextStyle(fontSize: 15),
                  decoration: InputDecoration(
                    hintText: 'Find a person to warn or suspend',
                    isDense: true,
                    filled: true,
                    fillColor: context.surface,
                    prefixIcon: const Icon(Icons.search, size: 18),
                    suffixIcon: _peopleQuery.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close, size: 16),
                            tooltip: 'Clear',
                            onPressed: () {
                              _peopleSearch.clear();
                              setState(() => _peopleQuery = '');
                            },
                          ),
                  ),
                ),
                const SizedBox(height: TabangSpace.sm),
                Wrap(
                  spacing: TabangSpace.sm,
                  runSpacing: TabangSpace.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    reportsButton,
                    OutlinedButton(
                      key: const ValueKey('moderationKeywords'),
                      onPressed: () => _showKeywordsDialog(context),
                      style: buttonStyle,
                      child: const Text('Keywords'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Single-column moderation list for phones.
  Widget _buildCompactList(
    BuildContext context,
    List<ChatThread> threads,
    int flaggedTotal,
    int openReports,
  ) {
    return Column(
      children: [
        _buildSidebarHeader(
          context,
          flaggedTotal: flaggedTotal,
          openReports: openReports,
        ),
        Divider(height: 1, color: context.border),
        Expanded(
          child: _peopleQuery.trim().isNotEmpty
              ? _buildPeopleResults(context)
              : threads.isEmpty
              ? const EmptyState(
                  art: TabangArt.messages,
                  title: 'No flagged conversations',
                  message: 'Nothing needs review right now.',
                )
              : ListView.builder(
                  itemCount: threads.length,
                  itemBuilder: (context, i) {
                    final thread = threads[i];
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () =>
                            setState(() => _selectedThreadId = thread.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: TabangSpace.lg,
                            vertical: TabangSpace.md,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _pairLabel(thread),
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: context.textColor,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (thread.hasFlaggedMessages)
                                    StatusPill(
                                      '${thread.flaggedCount}',
                                      tone: Tone.danger,
                                      dense: true,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                thread.lastMessage?.text ?? 'No messages',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: context.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildDetail(
    BuildContext context,
    ChatThread thread, {
    VoidCallback? onBack,
  }) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: TabangSpace.xl,
            vertical: TabangSpace.md,
          ),
          decoration: BoxDecoration(
            color: context.surface,
            border: Border(bottom: BorderSide(color: context.border)),
          ),
          child: Row(
            children: [
              if (onBack != null)
                IconButton(
                  tooltip: 'Back to conversations',
                  icon: const Icon(Icons.arrow_back, size: 18),
                  onPressed: onBack,
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            _pairLabel(thread),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (_repo.isChapterThread(thread))
                          const Padding(
                            padding: EdgeInsets.only(left: 5),
                            child: VerifiedBadge(size: 14),
                          ),
                      ],
                    ),
                    Text(
                      'Room ${thread.id} · ${thread.messages.length} messages · '
                      '${thread.flaggedCount} flagged',
                      style: TextStyle(fontSize: 14, color: context.textMuted),
                    ),
                  ],
                ),
              ),
              if (onBack == null)
                OutlinedButton.icon(
                  onPressed: () =>
                      _repo.setThreadMuted(thread.id, !thread.isMuted),
                  icon: Icon(
                    thread.isMuted ? Icons.volume_up : Icons.volume_off,
                    size: 15,
                  ),
                  label: Text(thread.isMuted ? 'Unmute' : 'Mute'),
                )
              else
                IconButton(
                  tooltip: thread.isMuted ? 'Unmute' : 'Mute',
                  icon: Icon(
                    thread.isMuted
                        ? Icons.volume_up_outlined
                        : Icons.volume_off_outlined,
                    size: 18,
                  ),
                  onPressed: () =>
                      _repo.setThreadMuted(thread.id, !thread.isMuted),
                ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: context.surfaceAlt,
            child: ListView(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 600 ? 16 : TabangSpace.xl,
              ),
              children: thread.messages
                  .map((m) => _buildMessage(context, thread, m))
                  .toList(),
            ),
          ),
        ),
        // Staff reply box. Moderation used to be read-only, which left the
        // chapter support thread unanswered even though users could see it.
        if (_canReply(thread))
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: TabangSpace.xl,
              vertical: TabangSpace.sm,
            ),
            decoration: BoxDecoration(
              color: context.surface,
              border: Border(top: BorderSide(color: context.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _reply,
                    style: const TextStyle(fontSize: 14),
                    decoration: InputDecoration(
                      hintText: _repo.isChapterThread(thread)
                          ? 'Reply as the chapter…'
                          : 'Reply in this thread…',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _sendReply(thread),
                  ),
                ),
                const SizedBox(width: TabangSpace.sm),
                IconButton(
                  tooltip: 'Send reply',
                  icon: const Icon(Icons.send, size: 18),
                  onPressed: () => _sendReply(thread),
                ),
              ],
            ),
          )
        else
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(TabangSpace.md),
            color: context.surfaceAlt,
            child: Text(
              'Read-only: this is a coordination thread between two community '
              'members. Staff can reply in chapter threads.',
              style: TextStyle(fontSize: 12.5, color: context.textMuted),
            ),
          ),
      ],
    );
  }

  Widget _buildMessage(
    BuildContext context,
    ChatThread thread,
    ChatMessage message,
  ) {
    final flagged = message.flag != ModerationFlag.clean;

    return Container(
      key: ValueKey('moderationMessage-${message.id}'),
      margin: const EdgeInsets.only(bottom: TabangSpace.md),
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(
          color: flagged ? TabangColors.danger : context.border,
          width: flagged ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: TabangSpace.sm,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            message.senderId ==
                                    TabangRepository.chapterAccountId
                                ? TabangRepository.chapterName
                                : message.senderId == 'system'
                                ? '${message.senderAlias} · system'
                                : message.senderAlias,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: context.textColor,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (message.senderId ==
                            TabangRepository.chapterAccountId)
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: VerifiedBadge(size: 13),
                          ),
                      ],
                    ),
                    Text(
                      formatRelative(message.sentAt),
                      style: TextStyle(fontSize: 12, color: context.textMuted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              StatusPill(
                message.flag.label,
                tone: flagged ? Tone.danger : Tone.success,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            message.text,
            style: TextStyle(
              fontSize: 13,
              height: 1.55,
              color: context.textColor,
            ),
          ),
          if (flagged && message.flagReason != null) ...[
            const SizedBox(height: 4),
            Text(
              'Matched keyword: “${message.flagReason}”',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: TabangColors.danger,
              ),
            ),
          ],
          if (flagged) ...[
            const Divider(height: TabangSpace.lg),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: TabangSpace.md,
                runSpacing: TabangSpace.sm,
                children: [
                  TextButton.icon(
                    onPressed: () => _repo.flagMessage(
                      thread.id,
                      message.id,
                      ModerationFlag.clean,
                    ),
                    icon: const Icon(Icons.check, size: 14),
                    label: const Text('Clear flag'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _showEscalate(context, thread, message),
                    icon: const Icon(Icons.gavel, size: 14),
                    label: const Text('Escalate to warning'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// The classifier is transparent: staff see the exact phrases, can add
  /// their own, and can remove ones that cause noise.
  void _showKeywordsDialog(BuildContext context) {
    var flag = ModerationFlag.spam;
    final controller = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final keywords =
              TabangRepository.moderationKeywords[flag] ?? const [];
          return AlertDialog(
            title: const Text('Flag keywords'),
            content: SizedBox(
              width: 460,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: TabangSpace.sm,
                    children: [
                      for (final option in [
                        ModerationFlag.spam,
                        ModerationFlag.inappropriate,
                      ])
                        ChoiceChip(
                          label: Text(option.label),
                          selected: flag == option,
                          onSelected: (_) =>
                              setDialogState(() => flag = option),
                        ),
                    ],
                  ),
                  const SizedBox(height: TabangSpace.sm),
                  Text(
                    'New messages are flagged when they contain one of these '
                    'phrases (case-insensitive). The matched phrase is shown '
                    'beside the message so you can check it in context.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: dialogContext.textMuted,
                    ),
                  ),
                  const SizedBox(height: TabangSpace.sm),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final keyword in keywords)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              keyword,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove keyword',
                              icon: const Icon(Icons.close, size: 17),
                              onPressed: () {
                                TabangRepository.instance
                                    .removeModerationKeyword(flag, keyword);
                                setDialogState(() {});
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          decoration: const InputDecoration(
                            labelText: 'Add a phrase',
                            isDense: true,
                          ),
                          onSubmitted: (value) {
                            TabangRepository.instance.addModerationKeyword(
                              flag,
                              value,
                            );
                            controller.clear();
                            setDialogState(() {});
                          },
                        ),
                      ),
                      const SizedBox(width: TabangSpace.md),
                      FilledButton(
                        onPressed: () {
                          TabangRepository.instance.addModerationKeyword(
                            flag,
                            controller.text,
                          );
                          controller.clear();
                          setDialogState(() {});
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showReportsDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final reports = _repo.reports;
          return AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('User reports')),
                StatusPill(
                  '${reports.where((r) => r.status == ReportStatus.open).length} open',
                  tone: reports.any((r) => r.status == ReportStatus.open)
                      ? Tone.warning
                      : Tone.success,
                  dense: true,
                ),
              ],
            ),
            content: SizedBox(
              width: 640,
              height: 460,
              child: reports.isEmpty
                  ? const EmptyState(
                      art: TabangArt.messages,
                      title: 'No reports',
                      message:
                          'No community member has reported a conversation.',
                    )
                  : ListView.separated(
                      itemCount: reports.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: TabangSpace.sm),
                      itemBuilder: (context, i) => _buildReportCard(
                        context,
                        reports[i],
                        () => setDialogState(() {}),
                      ),
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  /// One report as a card: the two parties, the reason, the reporter's own
  /// explanation and the outcome actions, each in its own block. The old row
  /// was a flat stack of plain text; grouped into a tinted card the parties,
  /// the reason and the evidence read as separate things at a glance.
  Widget _buildReportCard(
    BuildContext context,
    UserReport report,
    VoidCallback onChanged,
  ) {
    final open = report.status == ReportStatus.open;
    final details = report.details?.trim();
    return Container(
      key: ValueKey('reportCard-${report.id}'),
      padding: const EdgeInsets.all(TabangSpace.md),
      decoration: BoxDecoration(
        color: context.surfaceAlt,
        borderRadius: BorderRadius.circular(TabangRadius.sm),
        border: Border.all(
          color: open
              ? TabangColors.warning.withValues(alpha: 0.45)
              : context.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _ReportParty(alias: report.reporterAlias),
                    Icon(
                      Icons.arrow_forward,
                      size: 15,
                      color: context.textMuted,
                    ),
                    _ReportParty(alias: report.reportedAlias, accused: true),
                  ],
                ),
              ),
              const SizedBox(width: TabangSpace.sm),
              StatusPill(
                report.status.label,
                tone: open ? Tone.warning : Tone.neutral,
                dense: true,
              ),
            ],
          ),
          const SizedBox(height: TabangSpace.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.flag_outlined,
                  size: 16,
                  color: TabangColors.danger,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  report.reason,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (details != null && details.isNotEmpty) ...[
            const SizedBox(height: TabangSpace.sm),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(TabangRadius.sm),
                border: Border.all(color: context.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 3,
                    height: 34,
                    margin: const EdgeInsets.only(right: 10, top: 1),
                    decoration: BoxDecoration(
                      color: TabangColors.crimson.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reporter explanation',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                            color: context.textMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          details,
                          style: const TextStyle(fontSize: 13, height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: TabangSpace.sm),
          Wrap(
            spacing: TabangSpace.md,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ReportMeta(icon: Icons.tag, label: report.id),
              _ReportMeta(
                icon: Icons.schedule,
                label: formatRelative(report.createdAt),
              ),
              if (report.threadId != null)
                _ReportMeta(
                  icon: Icons.forum_outlined,
                  label: report.threadId!,
                ),
            ],
          ),
          if (open) ...[
            const SizedBox(height: TabangSpace.sm),
            Divider(height: 1, color: context.border),
            const SizedBox(height: TabangSpace.sm),
            Wrap(
              spacing: TabangSpace.md,
              runSpacing: TabangSpace.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonal(
                  onPressed: () {
                    _repo.resolveReport(report.id, ReportStatus.resolved);
                    onChanged();
                    _showReportUndo(
                      context,
                      report.id,
                      'Report marked resolved.',
                    );
                  },
                  child: const Text('Resolve'),
                ),
                TextButton.icon(
                  onPressed: () => _escalateReport(report),
                  icon: const Icon(
                    Icons.report_gmailerrorred_outlined,
                    size: 17,
                  ),
                  label: const Text('Issue warning'),
                ),
                TextButton.icon(
                  onPressed: () => _suspendForReport(report),
                  icon: const Icon(Icons.block, size: 17),
                  label: const Text('Suspend'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Undo affordance for a report decision: the report returns to the open
  /// queue, so a mis-tap never silently closes someone's report.
  void _showReportUndo(BuildContext context, String reportId, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(message),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _repo.resolveReport(reportId, ReportStatus.open),
        ),
      ),
    );
  }

  /// Warns the reported account straight from its report row. Opens the same
  /// message-required warn dialog every other surface uses, so the account
  /// holder always gets a specific explanation.
  Future<void> _escalateReport(UserReport report) async {
    final user = _repo.userById(report.reportedUserId);
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const TabangSnackBar(content: Text('That account no longer exists.')),
      );
      return;
    }
    await _warnPerson(
      user,
      // Prefill an explanation built from the report so staff can see and edit
      // it instead of writing from scratch.
      initialReason:
          'A community member reported your account: ${report.reason}. '
          'Please review the community rules in About & Help and avoid '
          'repeating it.',
    );
  }

  /// Suspends (or reinstates) the reported account, recording the report as the
  /// reason so the account's standing explains the action.
  Future<void> _suspendForReport(UserReport report) async {
    final user = _repo.userById(report.reportedUserId);
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const TabangSnackBar(content: Text('That account no longer exists.')),
      );
      return;
    }
    final suspended = user.status != AccountStatus.suspended;
    final ok = await confirmAction(
      context,
      title: suspended ? 'Suspend ${user.alias}?' : 'Reinstate ${user.alias}?',
      message: suspended
          ? '${user.alias} loses access and is removed from the donor '
                'directory immediately.\n\nReport: ${report.reason}'
          : '${user.alias} regains access and reappears in the donor '
                'directory.',
      confirmLabel: suspended ? 'Suspend' : 'Reinstate',
      destructive: suspended,
    );
    if (!ok || !mounted) return;
    _repo.setUserStatus(
      user.id,
      suspended ? AccountStatus.suspended : AccountStatus.verified,
      reason: suspended ? 'Suspended after a report: ${report.reason}' : null,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      TabangSnackBar(
        content: Text(
          suspended
              ? '${user.alias} was suspended.'
              : '${user.alias} was reinstated.',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _repo.setUserStatus(
            user.id,
            suspended ? AccountStatus.verified : AccountStatus.suspended,
          ),
        ),
      ),
    );
  }

  void _showEscalate(
    BuildContext context,
    ChatThread thread,
    ChatMessage message,
  ) {
    final sender = _repo.userById(message.senderId);
    final protectedSender =
        message.senderId == 'system' ||
        _repo.isChapterAccount(message.senderId) ||
        sender == null;

    // The automatic wording is offered as a starting point, prefilled and
    // editable, so staff can see exactly what the account holder will read
    // before it is issued instead of trusting a hidden template.
    final reason = TextEditingController(
      text:
          'A chat message you sent was flagged as inappropriate: '
          '"${message.text}". Keep conversations respectful and never ask for '
          'payment or personal details.',
    );
    String? error;

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Escalate to warning'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message.senderId == 'system'
                      ? 'System notices cannot be warned. Clear the flag '
                            'instead.'
                      : _repo.isChapterAccount(message.senderId)
                      ? 'The official chapter account cannot be warned.'
                      : sender == null
                      ? 'This message was sent by an account that no longer '
                            'exists.'
                      : 'The account holder sees this message at their next '
                            'sign-in and in Profile > Account standing. Three '
                            'warnings suspend the account automatically.',
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: dialogContext.textMuted,
                  ),
                ),
                if (!protectedSender) ...[
                  const SizedBox(height: TabangSpace.md),
                  TextField(
                    controller: reason,
                    autofocus: true,
                    maxLines: 4,
                    onChanged: (_) {
                      if (error != null) setDialogState(() => error = null);
                    },
                    decoration: InputDecoration(
                      labelText: 'Warning message',
                      helperText:
                          'Prefilled from the flagged message — edit it if '
                          'needed.',
                      errorText: error,
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            if (!protectedSender)
              FilledButton(
                onPressed: () {
                  if (reason.text.trim().isEmpty) {
                    setDialogState(
                      () => error =
                          'Enter the specific message the user will see.',
                    );
                    return;
                  }
                  _repo.warnUser(
                    sender.id,
                    reason: reason.text,
                    actorId: widget.currentUser.id,
                  );
                  _repo.flagMessage(
                    thread.id,
                    message.id,
                    ModerationFlag.inappropriate,
                  );
                  Navigator.pop(dialogContext);
                  ScaffoldMessenger.of(context).showSnackBar(
                    TabangSnackBar(
                      content: Text('Warning recorded for ${sender.alias}.'),
                      duration: const Duration(seconds: 6),
                      action: SnackBarAction(
                        label: 'Undo',
                        onPressed: () => _repo.revokeWarning(
                          sender.id,
                          actorId: widget.currentUser.id,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Issue warning'),
              ),
          ],
        ),
      ),
    );
  }
}

/// A named party on a report card: a small initials disc in front of the
/// alias, so the reporter and the reported account are told apart by shape and
/// weight rather than by a plain "→" between two identical strings.
class _ReportParty extends StatelessWidget {
  const _ReportParty({required this.alias, this.accused = false});

  final String alias;
  final bool accused;

  @override
  Widget build(BuildContext context) {
    final trimmed = alias.trim();
    final initial = trimmed.isEmpty
        ? '?'
        : trimmed.substring(0, 1).toUpperCase();
    final accent = accused ? TabangColors.crimson : context.textMuted;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accused
                ? TabangColors.crimson.withValues(alpha: 0.12)
                : context.surface,
            shape: BoxShape.circle,
            border: Border.all(
              color: accused
                  ? TabangColors.crimson.withValues(alpha: 0.45)
                  : context.border,
            ),
          ),
          child: Text(
            initial,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ),
        const SizedBox(width: 6),
        // Flexible with an ellipsis: a long alias inside the narrow phone
        // dialog used to push the row past its edge.
        Flexible(
          child: Text(
            alias,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: accused ? FontWeight.w800 : FontWeight.w700,
              color: accused ? TabangColors.danger : context.textColor,
            ),
          ),
        ),
      ],
    );
  }
}

/// One muted metadata item on a report card (id, age or room).
class _ReportMeta extends StatelessWidget {
  const _ReportMeta({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: context.textMuted),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 12, color: context.textMuted)),
      ],
    );
  }
}
