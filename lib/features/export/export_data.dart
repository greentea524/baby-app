import '../../core/format/unit_system.dart';
import '../../data/models/baby.dart';
import '../../data/models/diaper_event.dart';
import '../../data/models/feeding_event.dart';
import '../../data/models/growth_measurement.dart';
import '../../data/models/medication_event.dart';
import '../../data/models/pumping_event.dart';
import '../../data/models/sleep_event.dart';

/// Everything one export covers: the baby, the reporting window, and the
/// records inside it. Built once, then rendered as CSV or PDF (KAN-137).
class ExportData {
  const ExportData({
    required this.baby,
    required this.start,
    required this.end,
    required this.feedings,
    required this.diapers,
    required this.growth,
    // Defaulted rather than required: pumping is opt-in, and every existing
    // caller predates it.
    this.pumps = const [],
    this.meds = const [],
    this.sleeps = const [],
    this.units = UnitSystem.us,
  });

  final Baby baby;

  /// Inclusive start, exclusive end.
  final DateTime start;
  final DateTime end;

  final List<FeedingEvent> feedings;
  final List<DiaperEvent> diapers;
  final List<GrowthMeasurement> growth;

  /// Pump sessions in the window. Empty for caregivers who don't pump.
  final List<PumpingEvent> pumps;

  /// Doses of medicine in the window (#37). Empty for most.
  final List<MedicationEvent> meds;

  /// Sleeps in the window, and the one that ran into its first morning: the
  /// report counts each day's part of every sleep, and that first morning's
  /// part began the day before. [sleepsInWindow] is the rows to list.
  final List<SleepEvent> sleeps;

  /// The sleeps that began inside the window: the ones that are rows.
  List<SleepEvent> get sleepsInWindow => [
    for (final s in sleeps)
      if (!s.start.isBefore(start) && s.start.isBefore(end)) s,
  ];

  /// Units the report is rendered in; storage stays metric.
  final UnitSystem units;

  bool get isEmpty =>
      feedings.isEmpty &&
      diapers.isEmpty &&
      growth.isEmpty &&
      pumps.isEmpty &&
      meds.isEmpty &&
      sleepsInWindow.isEmpty;
}
