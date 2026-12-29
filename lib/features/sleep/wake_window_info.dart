import 'package:material_ui/material_ui.dart';

import '../../data/models/baby.dart';
import '../common/app_sheet.dart';
import '../home/baby_age.dart';
import 'sleep_format.dart';
import 'wake_window.dart';

/// The usual time awake in words: "1h 15m to 2h".
///
/// "To" rather than a dash, which a screen reader leaves out.
String wakeWindowRange(WakeWindow window) =>
    '${SleepFormat.length(window.shortest)} to '
    '${SleepFormat.length(window.longest)}';

/// What the window is for [baby] today, for the row in Settings that opens
/// the explanation.
String wakeWindowSummary(Baby? baby, DateTime now) {
  if (baby == null) return 'What the next sleep time on Home means';
  final window = WakeWindow.forAge(baby.birthDate, now);
  return window == null
      ? 'Not shown from two years old'
      : 'At ${baby.name}’s age, usually awake ${wakeWindowRange(window)}';
}

/// Opens the explanation of the "Next sleep" line.
///
/// It reads as a prediction and is not one: it is a range for the baby's
/// age, counted from when they last woke. The same words from Home, where
/// the question comes up, and from Settings, where it is switched off.
Future<void> showWakeWindowInfo(
  BuildContext context, {
  required Baby? baby,
  required DateTime now,
}) => showAppSheet<void>(
  context,
  builder: (_) => WakeWindowInfo(baby: baby, now: now),
);

class WakeWindowInfo extends StatelessWidget {
  const WakeWindowInfo({super.key, required this.baby, required this.now});

  final Baby? baby;
  final DateTime now;

  String get _lead {
    final baby = this.baby;
    if (baby == null) {
      return 'How long babies are usually awake between sleeps, by age.';
    }
    final window = WakeWindow.forAge(baby.birthDate, now);
    if (window == null) {
      return 'How long babies are usually awake between sleeps, by age. '
          'Not shown from two years old, when it stops being much help.';
    }
    return 'At ${baby.name}’s age (${babyAgeLabel(baby.birthDate, now: now)}), '
        'babies are usually awake for ${wakeWindowRange(window)} '
        'between sleeps.';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      key: const ValueKey('wake-window-sheet'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          headingLevel: 2,
          child: Text('How wake windows work', style: text.titleLarge),
        ),
        const SizedBox(height: 8),
        Text(_lead, style: text.bodyLarge),
        const SizedBox(height: 16),
        const _Point(
          icon: Icons.cake_outlined,
          title: 'It goes by age',
          body:
              'It is not a prediction, and it does not learn from the sleeps '
              'you log.',
        ),
        const _Point(
          icon: Icons.wb_sunny_outlined,
          title: 'It counts from the last wake-up you logged',
          body: 'If a nap was not logged, the time will be off.',
        ),
        const _Point(
          icon: Icons.schedule,
          title: 'The card changes color with it',
          body:
              'Amber when the window opens, red when it ends, and purple an '
              'hour after that. It clears once you log a sleep, or two hours '
              'after the window ends.',
        ),
        const _Point(
          icon: Icons.favorite_outline,
          title: 'It is a guide, not a rule',
          body:
              'Babies vary, and it does not allow for one born early. Go by '
              'how sleepy they seem.',
        ),
        const SizedBox(height: 4),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Got it'),
        ),
      ],
    );
  }
}

/// One thing to know, with its icon beside it.
class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  Text(
                    body,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
