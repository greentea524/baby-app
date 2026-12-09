import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/session_timer.dart';

/// A pumping session being timed on this device (#70), kept in
/// `SharedPreferences` across sheet dismissal until saved or reset.
final pumpTimerProvider = NotifierProvider<PumpTimerNotifier, SessionTimer?>(
  PumpTimerNotifier.new,
);

class PumpTimerNotifier extends SessionTimerNotifierBase {
  @override
  String get prefsKey => 'pump_timer';
}
