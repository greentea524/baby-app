import 'milk_mix.dart';
import 'range_stats.dart';

/// What a week's or a month's charts are about, one at a time.
///
/// The range used to be one long scroll of up to thirteen cards — sleep,
/// then feeding, then diapers, then feeding again, with pumping split across
/// the end — and the one wanted had to be found among the rest. A tab per
/// topic keeps each one to a few charts, and nothing is more than a tap away.
enum InsightsTopic {
  /// The week against the last, the headline figures, and the checklist.
  overview('Overview'),
  sleep('Sleep'),
  feeds('Feeds'),
  diapers('Diapers'),
  pumping('Pumping');

  const InsightsTopic(this.label);

  final String label;

  /// The topics with something to show over [stats], in order.
  ///
  /// A topic with nothing logged in the range has no tab: a Pumping tab for
  /// a household that does not pump would be a tab of empty charts.
  /// Pumping also counts the breast milk fed while [pumpingShown] is
  /// switched on, since "pumped vs fed" has something to say with only one
  /// side.
  static List<InsightsTopic> available(
    RangeStats stats, {
    required bool pumpingShown,
  }) {
    final breastMilk = MilkMix.of(stats.totalBottleMlByMilk).breastMilkMl;
    return [
      overview,
      if (stats.hasSleep) sleep,
      if (stats.totalFeeds > 0) feeds,
      if (stats.totalDiapers > 0) diapers,
      if (stats.totalPumpedMl > 0 || (pumpingShown && breastMilk > 0)) pumping,
    ];
  }
}

/// What the feeds chart counts: feeds, bottle volume, or breastfeeding
/// minutes. One chart with a switch, where there used to be three charts of
/// the same days one under another.
enum FeedMeasure {
  count('Count'),
  bottle('Bottle'),
  breast('Breast');

  const FeedMeasure(this.label);

  final String label;

  /// The measures with something in them over [stats]. The count always;
  /// the other two only when there were bottles, or breastfeeds.
  static List<FeedMeasure> available(RangeStats stats) => [
    count,
    if (stats.totalBottleMl > 0) bottle,
    if (stats.totalBreastMinutes > 0) breast,
  ];
}
