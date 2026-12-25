import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/features/common/action_snack_bar.dart';

/// A snack bar with a button that still leaves on its own.
///
/// Flutter now keeps any snack bar with an action on screen until the action
/// is tapped. The caregiver notice ignored its own 8-second duration because
/// of it, and so did the fridge's old Undo.
void main() {
  Future<void> show(WidgetTester tester, {VoidCallback? onAction}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                actionSnackBar(
                  content: const Text('Caregiver added'),
                  actionLabel: 'Copy',
                  onAction: onAction ?? () {},
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('goes away by itself', (tester) async {
    await show(tester);
    expect(find.text('Caregiver added'), findsOneWidget);

    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();

    expect(find.text('Caregiver added'), findsNothing);
  });
}
