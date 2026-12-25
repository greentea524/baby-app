import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme_mode_provider.dart';
import '../feeding/feeding_format.dart';

/// Shared stopwatch state that outlives the quick-log sheet that started it
/// (#43, #69, #70).
class SessionTimer {
  const SessionTimer({
    required this.startedAt,
    required this.elapsed,
    this.runningSince,
  });

  /// When the session first began.
  final DateTime startedAt;

  /// Time counted before the current running leg.
  final Duration elapsed;

  /// When the current run started, or null while paused.
  final DateTime? runningSince;

  bool get running => runningSince != null;

  /// Total elapsed time at [now], clamped against clock skew.
  Duration total(DateTime now) {
    if (!running) return elapsed;
    final diff = now.difference(runningSince!);
    return diff.isNegative ? elapsed : elapsed + diff;
  }

  Map<String, Object?> toJson([Map<String, Object?> extra = const {}]) => {
    'startedAt': startedAt.millisecondsSinceEpoch,
    'elapsedMs': elapsed.inMilliseconds,
    'runningSince': runningSince?.millisecondsSinceEpoch,
    ...extra,
  };

  static SessionTimer? fromJson(Map<String, dynamic> j) {
    final started = j['startedAt'];
    if (started is! int) return null;
    final since = j['runningSince'];
    return SessionTimer(
      startedAt: DateTime.fromMillisecondsSinceEpoch(started),
      elapsed: Duration(milliseconds: (j['elapsedMs'] as int?) ?? 0),
      runningSince: since is int
          ? DateTime.fromMillisecondsSinceEpoch(since)
          : null,
    );
  }
}

/// Shared [SharedPreferences]-backed notifier for a persistent [SessionTimer].
abstract class SessionTimerNotifierBase extends Notifier<SessionTimer?> {
  String get prefsKey;

  @override
  SessionTimer? build() {
    final raw = ref.read(sharedPreferencesProvider).getString(prefsKey);
    if (raw == null) return null;
    try {
      return SessionTimer.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void set(SessionTimer? timer) {
    state = timer;
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(
      timer == null
          ? prefs.remove(_keyOrPrefs)
          : prefs.setString(_keyOrPrefs, jsonEncode(timer.toJson())),
    );
  }

  String get _keyOrPrefs => prefsKey;
}

/// Shared ticker + minute-field sync logic for [SessionStopwatch] callers
/// (Breastfeeding and Pumping) (#43, #70).
class StopwatchController extends ChangeNotifier {
  StopwatchController({
    required this.minutesController,
    required DateTime initialStart,
    Duration initialElapsed = Duration.zero,
    DateTime? initialRunningSince,
    this.onPersist,
  }) : _startTime = initialStart,
       _elapsed = initialElapsed,
       _runningSince = initialRunningSince {
    syncMinutes();
    if (running) _startTicker();
  }

  final TextEditingController minutesController;
  final VoidCallback? onPersist;

  DateTime _startTime;
  Duration _elapsed;
  DateTime? _runningSince;
  Timer? _ticker;

  DateTime get startTime => _startTime;
  bool get running => _runningSince != null;
  bool get hasElapsed => _elapsed > Duration.zero;
  Duration get displayed =>
      running ? _elapsed + DateTime.now().difference(_runningSince!) : _elapsed;

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      syncMinutes();
      notifyListeners();
    });
  }

  void syncMinutes() {
    final m = displayed.inMinutes;
    minutesController.text = m == 0 && !running && _elapsed == Duration.zero
        ? ''
        : '$m';
  }

  void toggle() {
    if (running) {
      _ticker?.cancel();
      _elapsed += DateTime.now().difference(_runningSince!);
      _runningSince = null;
      syncMinutes();
    } else {
      if (_elapsed == Duration.zero) _startTime = DateTime.now();
      _runningSince = DateTime.now();
      _startTicker();
      syncMinutes();
    }
    notifyListeners();
    onPersist?.call();
  }

  void reset() {
    _ticker?.cancel();
    _runningSince = null;
    _elapsed = Duration.zero;
    _startTime = DateTime.now();
    syncMinutes();
    notifyListeners();
    onPersist?.call();
  }

  void setTypedMinutes(String text) {
    final m = int.tryParse(text.trim());
    _ticker?.cancel();
    _runningSince = null;
    _elapsed = Duration(minutes: m ?? 0);
    notifyListeners();
    onPersist?.call();
  }

  void setStartTime(DateTime t) {
    _startTime = t;
    notifyListeners();
    onPersist?.call();
  }

  SessionTimer? toTimer() => (!running && _elapsed == Duration.zero)
      ? null
      : SessionTimer(
          startedAt: _startTime,
          elapsed: _elapsed,
          runningSince: _runningSince,
        );

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

/// Shared live stopwatch UI for Breastfeeding and Pumping (#43, #70).
class SessionStopwatch extends StatelessWidget {
  const SessionStopwatch({
    super.key,
    required this.controller,
    required this.isEdit,
    this.compact = false,
    this.displayKey,
  });

  final StopwatchController controller;
  final bool isEdit;
  final bool compact;
  final Key? displayKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final running = controller.running;
        final hasElapsed = controller.hasElapsed;
        final clock = Text(
          FeedingFormat.stopwatch(controller.displayed),
          key: displayKey,
          style: compact
              ? theme.textTheme.headlineMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                )
              : theme.textTheme.displaySmall,
        );
        final controls = Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.tonalIcon(
              onPressed: controller.toggle,
              icon: Icon(running ? Icons.pause : Icons.play_arrow),
              label: Text(running ? 'Pause' : 'Start'),
            ),
            if (!isEdit && (running || hasElapsed))
              TextButton(
                onPressed: controller.reset,
                child: const Text('Reset'),
              ),
          ],
        );
        final hint = !isEdit && running
            ? Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Keeps running if you close this',
                  textAlign: compact ? TextAlign.start : TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              )
            : null;

        if (compact) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: clock),
                  const SizedBox(width: 8),
                  controls,
                ],
              ),
              ?hint,
            ],
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: clock),
            const SizedBox(height: 8),
            controls,
            ?hint,
          ],
        );
      },
    );
  }
}

/// Concise readout for an in-progress or paused timer on Home or Nursery (#69, #70).
String activeTimerLabel({
  required String verb,
  required SessionTimer timer,
  required DateTime now,
}) {
  final mins = timer.total(now).inMinutes;
  return timer.running ? '$verb · ${mins}m' : '$verb paused · ${mins}m';
}

/// Compact pill surfaced on Home & Nursery when a timer is running after the
/// quick-log sheet closes (#69, #70).
class ActiveTimerPill extends StatelessWidget {
  const ActiveTimerPill({
    super.key,
    required this.verb,
    required this.timer,
    required this.now,
    required this.onPressed,
  });

  final String verb;
  final SessionTimer timer;
  final DateTime now;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final text = activeTimerLabel(verb: verb, timer: timer, now: now);
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: Theme.of(
          context,
        ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      onPressed: () {
        unawaited(HapticFeedback.selectionClick());
        onPressed();
      },
      icon: Icon(
        timer.running ? Icons.timer : Icons.pause_circle_outline,
        size: 16,
      ),
      label: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
