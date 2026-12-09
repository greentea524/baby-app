import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme_mode_provider.dart';
import '../../data/models/feeding_event.dart' show BreastSide;
import '../common/session_timer.dart';

const _key = 'nursing_timer';

/// A breastfeed being timed, kept on the device so it outlives the sheet
/// (#43). Closing the sheet by accident, or the phone locking mid-feed, used
/// to throw the session away; now reopening Breastfeeding picks it up where
/// it was, still running if it was running.
class NursingTimer {
  NursingTimer({
    required DateTime startedAt,
    required Duration elapsed,
    required this.side,
    DateTime? runningSince,
  }) : session = SessionTimer(
         startedAt: startedAt,
         elapsed: elapsed,
         runningSince: runningSince,
       );

  final SessionTimer session;
  final BreastSide side;

  DateTime get startedAt => session.startedAt;
  Duration get elapsed => session.elapsed;
  DateTime? get runningSince => session.runningSince;
  bool get running => session.running;

  /// All the time counted, up to [now].
  Duration total(DateTime now) => session.total(now);

  Map<String, Object?> toJson() => session.toJson({'side': side.name});

  static NursingTimer? fromJson(Map<String, dynamic> j) {
    final base = SessionTimer.fromJson(j);
    if (base == null) return null;
    return NursingTimer(
      startedAt: base.startedAt,
      elapsed: base.elapsed,
      runningSince: base.runningSince,
      side: BreastSide.values.asNameMap()[j['side']] ?? BreastSide.left,
    );
  }
}

/// The breastfeed being timed on this device, or null.
final nursingTimerProvider =
    NotifierProvider<NursingTimerNotifier, NursingTimer?>(
      NursingTimerNotifier.new,
    );

class NursingTimerNotifier extends Notifier<NursingTimer?> {
  @override
  NursingTimer? build() {
    final raw = ref.read(sharedPreferencesProvider).getString(_key);
    if (raw == null) return null;
    try {
      return NursingTimer.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void set(NursingTimer? timer) {
    state = timer;
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(
      timer == null
          ? prefs.remove(_key)
          : prefs.setString(_key, jsonEncode(timer.toJson())),
    );
  }
}
