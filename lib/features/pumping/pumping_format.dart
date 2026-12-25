import 'package:material_ui/material_ui.dart';

import '../../core/format/unit_system.dart';
import '../../core/format/volume_format.dart';
import '../../data/models/pumping_event.dart';
import '../feeding/feeding_format.dart';

/// Display helpers for pump sessions (KAN-145).
abstract final class PumpingFormat {
  static const label = 'Pumping';
  static const icon = Icons.opacity;

  /// e.g. "18 min · Both · 120 ml".
  static String details(PumpingEvent e, UnitSystem units) {
    final parts = <String>[
      if (e.durationMinutes != null) '${e.durationMinutes} min',
      if (e.side != null) FeedingFormat.sideLabel(e.side!),
      if (e.amountMl != null) formatVolume(e.amountMl!, units),
      if (e.notes != null && e.notes!.trim().isNotEmpty) e.notes!.trim(),
    ];
    return parts.join(' · ');
  }

  /// The measured part of a session on its own — the volume, or the time
  /// spent — and null when it carries neither.
  ///
  /// Narrower than [details] on purpose, and the counterpart of
  /// `FeedingFormat.measure`: nursery mode is read from across a room at
  /// boosted text size, and a note is a sentence. One would push the number
  /// it sits beside off the card entirely.
  static String? measure(PumpingEvent e, UnitSystem units) {
    if (e.amountMl != null) return formatVolume(e.amountMl!, units);
    if (e.durationMinutes != null) return '${e.durationMinutes} min';
    return null;
  }

  /// Everything [details] says but the side and the [measure]: the duration
  /// when an amount is the measure, and the notes.
  static String extras(PumpingEvent e) {
    final notes = e.notes?.trim() ?? '';
    return [
      if (e.durationMinutes != null && e.amountMl != null)
        '${e.durationMinutes} min',
      if (notes.isNotEmpty) notes,
    ].join(' · ');
  }
}
