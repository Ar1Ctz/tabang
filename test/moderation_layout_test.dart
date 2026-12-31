import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabang/core/models.dart';
import 'package:tabang/core/repository.dart';
import 'package:tabang/screens/admin/chat_moderation_page.dart';
import 'package:tabang/theme.dart';
import 'package:tabang/widgets/common.dart';

import 'support/roboto.dart';

void main() {
  final repo = TabangRepository.instance;
  setUpAll(loadMaterialTestFont);
  setUp(repo.resetForTesting);
  for (final width in [360.0, 1360.0]) {
    testWidgets('moderation badge and actions at $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 1100);
      addTearDown(tester.view.reset);
      final staff = repo.userById('USR-010')!;
      repo.currentUser = staff;
      final thread = repo.threads.firstWhere((t) => t.messages.isNotEmpty);
      for (final t in repo.threads) {
        for (final m in t.messages.where(
          (m) => m.flag != ModerationFlag.clean,
        )) {
          repo.flagMessage(t.id, m.id, ModerationFlag.clean);
        }
      }
      final message = thread.messages.first;
      repo.flagMessage(thread.id, message.id, ModerationFlag.spam);
      await tester.pumpWidget(
        MaterialApp(
          theme: TabangTheme.light,
          home: Scaffold(body: ChatModerationPage(currentUser: staff)),
        ),
      );
      await tester.pumpAndSettle();
      if (width < 860) {
        await tester.tap(find.text(thread.lastMessage!.text).first);
        await tester.pumpAndSettle();
      }
      final card = find.byKey(ValueKey('moderationMessage-${message.id}'));
      final pill = find.descendant(of: card, matching: find.byType(StatusPill));
      expect(
        tester.getRect(card).right - tester.getRect(pill).right,
        inInclusiveRange(8, 20),
      );
      final clear = tester.getRect(find.text('Clear flag'));
      final escalate = tester.getRect(find.text('Escalate to warning'));
      if (width > 860) {
        expect(escalate.left - clear.right, greaterThan(100));
        expect(escalate.center.dy, closeTo(clear.center.dy, 3));
      } else {
        expect(clear.overlaps(escalate), isFalse);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
