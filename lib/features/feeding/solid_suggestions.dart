import '../../data/models/feeding_event.dart';

/// Quick-pick food suggestions derived from past solids entries (#71).
///
/// Splits comma- or newline-separated food notes, deduplicates
/// case-insensitively (keeping the most recent capitalization), and returns
/// up to [max] foods ordered by frequency, then recency.
List<String> recentSolidFoods(List<FeedingEvent> feedings, {int max = 8}) {
  if (max <= 0) return const [];
  final stats = <String, _FoodStats>{};
  for (final feed in feedings) {
    if (feed.type != FeedingType.solids) continue;
    final notes = feed.notes;
    if (notes == null || notes.trim().isEmpty) continue;
    final seenInFeed = <String>{};
    for (final raw in notes.split(RegExp(r'[\r\n,]+'))) {
      final clean = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (clean.isEmpty) continue;
      final key = clean.toLowerCase();
      if (!seenInFeed.add(key)) continue;
      final existing = stats[key];
      if (existing == null) {
        stats[key] = _FoodStats(clean, feed.startTime);
      } else {
        existing.count++;
        if (feed.startTime.isAfter(existing.latest)) {
          existing.latest = feed.startTime;
          existing.label = clean;
        }
      }
    }
  }
  final ranked = stats.values.toList()
    ..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      return b.latest.compareTo(a.latest);
    });
  return [for (final item in ranked.take(max)) item.label];
}

class _FoodStats {
  _FoodStats(this.label, this.latest);

  String label;
  DateTime latest;
  int count = 1;
}
