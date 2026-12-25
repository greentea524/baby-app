import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/caregiver_invite.dart';
import 'package:baby_app/features/caregivers/caregivers_screen.dart';
import 'package:baby_app/features/caregivers/invite_message.dart';

void main() {
  group('inviteShareMessage', () {
    test('names the baby and the address to sign in with', () {
      final msg = inviteShareMessage(
        babyName: 'Rosa',
        email: 'gran@example.com',
        appUrl: 'https://baby.example.app',
      );
      expect(msg, contains('Rosa'));
      expect(msg, contains('gran@example.com'));
      expect(msg, contains('https://baby.example.app'));
    });

    test('drops the link when there is no URL to give', () {
      final msg = inviteShareMessage(
        babyName: 'Rosa',
        email: 'gran@example.com',
      );
      expect(msg, isNot(contains('Open ')));
      expect(msg, contains('Sign in with gran@example.com'));
    });

    test('treats an empty URL as no URL', () {
      final msg = inviteShareMessage(
        babyName: 'Rosa',
        email: 'gran@example.com',
        appUrl: '',
      );
      expect(msg, isNot(contains('Open ')));
    });
  });

  group('PendingInviteTile', () {
    const invite = CaregiverInvite(
      babyId: 'b1',
      babyName: 'Rosa',
      email: 'gran@example.com',
      role: CaregiverRole.editor,
      invitedByUid: 'owner-uid',
    );

    Future<void> pumpTile(
      WidgetTester tester, {
      required bool canRevoke,
      VoidCallback? onCopy,
      VoidCallback? onRevoke,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PendingInviteTile(
            invite: invite,
            canRevoke: canRevoke,
            onCopy: onCopy ?? () {},
            onRevoke: onRevoke ?? () {},
          ),
        ),
      ),
    );

    testWidgets('a non-owner gets copy but not revoke', (tester) async {
      // The roster asymmetry: the owner removes people, other members can only
      // remove themselves. Copying repeats an address already on this row, so
      // it stays available to everyone who can see it.
      await pumpTile(tester, canRevoke: false);
      expect(find.byIcon(Icons.copy), findsOneWidget);
      expect(find.byIcon(Icons.close), findsNothing);
    });
  });
}
