import 'package:material_ui/material_ui.dart';

import '../../core/accessibility/arrow_keys.dart';
import '../../data/models/sleep_event.dart';
import '../sleep/sleep_format.dart';
import '../sleep/sleep_stats.dart';
import '../timeline/timeline_format.dart';
import 'chart_palette.dart';
import 'feed_pattern_data.dart';

/// One stretch of sleep on a day's row: hours since midnight, and whether it
/// was night sleep or a nap.
typedef SleepPatternBand = ({double from, double to, bool night});

/// The sleep on [day], clipped to it and to [now], night or nap by
/// [SleepEvent.isNight]. In time order.
List<SleepPatternBand> sleepPatternBands({
  required DateTime day,
  required List<SleepEvent> sleeps,
  required DateTime now,
}) {
  final start = DateTime(day.year, day.month, day.day);
  final end = DateTime(day.year, day.month, day.day + 1);
  double hours(DateTime t) => t.difference(start).inSeconds / 3600;

  final bands = <SleepPatternBand>[];
  for (final s in sleeps) {
    var to = s.end ?? now;
    if (to.isAfter(end)) to = end;
    if (to.isAfter(now)) to = now;
    final from = s.start.isBefore(start) ? start : s.start;
    if (!to.isAfter(from)) continue;
    bands.add((from: hours(from), to: hours(to), night: s.isNight(now)));
  }
  return bands..sort((a, b) => a.from.compareTo(b.from));
}

/// Each day of the range as a row from midnight to midnight, with its sleep
/// drawn on it: the sleep diary a health visitor asks for, and the one
/// picture that shows a rhythm settling.
///
/// "Sleep per day" above it says how much; this says when. Whether bedtime
/// is drifting later, whether the morning nap has become two, whether last
/// week's long nights have broken up — all of it is a shape here, and a
/// column of numbers anywhere else.
///
/// A row is a day, not a night. A night therefore ends one row and begins
/// the next, which is how every other figure on this screen counts it; the
/// two halves sit one above the other at the row ends, where the eye joins
/// them easily.
///
/// Tap a row to open that day on the timeline, as the bars above do.
class SleepPatternChart extends StatelessWidget {
  const SleepPatternChart({
    super.key,
    required this.days,
    required this.sleeps,
    required this.now,
    this.onOpenDay,
  });

  /// The days to draw, oldest first, one row each.
  final List<DateTime> days;

  /// Every sleep that might touch them: one list serves every row.
  final List<SleepEvent> sleeps;
  final DateTime now;
  final ValueChanged<DateTime>? onOpenDay;

  /// A week fits a label on every row; a month is too many rows for that,
  /// so its rows are thinner and only Mondays are named.
  bool get _dense => days.length > 14;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours = DayColours.of(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final rowHeight = _dense ? 10.0 : 20.0;
    final gutter = scaler.scale(44);

    List<Widget> rows(List<FocusNode> nodes) => [
      for (final (i, day) in days.indexed)
        _Row(
          key: ValueKey('sleep-pattern-${day.month}-${day.day}'),
          height: rowHeight,
          gutter: gutter,
          label: !_dense || day.weekday == DateTime.monday
              ? (_dense
                    ? TimelineFormat.shortDate(day)
                    : _weekdayShort[day.weekday - 1])
              : null,
          labelStyle: labelStyle,
          scaler: scaler,
          bands: sleepPatternBands(day: day, sleeps: sleeps, now: now),
          // Today's row stops at now; the rest of it is not yet a day.
          endsAt: TimelineFormat.isSameDay(day, now)
              ? (now.hour + now.minute / 60) / 24
              : null,
          colours: colours,
          semanticLabel: _describe(day),
          onTap: onOpenDay == null ? null : () => onOpenDay!(day),
          focusNode: i < nodes.length ? nodes[i] : null,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArrowKeyGroup(
          count: onOpenDay == null ? 0 : days.length,
          builder: (context, nodes) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _dense ? 2 : 4,
            children: rows(nodes),
          ),
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.only(left: gutter),
            child: _HourAxis(style: labelStyle, scaler: scaler),
          ),
        ),
        const SizedBox(height: 8),
        ExcludeSemantics(
          child: Wrap(
            spacing: 16,
            children: [
              _Key(colour: colours.sleepNight, label: 'Night'),
              _Key(colour: colours.sleep, label: 'Naps'),
            ],
          ),
        ),
      ],
    );
  }

  /// "Mon, Nov 30: 13h 20m asleep, 3 naps".
  String _describe(DateTime day) {
    final d = SleepDay.of(sleeps, day, now: now);
    final when = TimelineFormat.weekdayDate(day);
    if (d.total == Duration.zero) return '$when: no sleep logged';
    final naps = d.napCount == 0
        ? ''
        : d.napCount == 1
        ? ', 1 nap'
        : ', ${d.napCount} naps';
    return '$when: ${SleepFormat.length(d.total)} asleep$naps';
  }

  static const _weekdayShort = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.height,
    required this.gutter,
    required this.label,
    required this.labelStyle,
    required this.scaler,
    required this.bands,
    required this.endsAt,
    required this.colours,
    required this.semanticLabel,
    required this.onTap,
    required this.focusNode,
  });

  final double height;
  final double gutter;
  final String? label;
  final TextStyle? labelStyle;
  final TextScaler scaler;
  final List<SleepPatternBand> bands;
  final double? endsAt;
  final DayColours colours;
  final String semanticLabel;
  final VoidCallback? onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final row = SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: gutter,
            // A month's label is taller than its row: let it hang over the
            // gaps either side rather than be cut to a sliver.
            child: OverflowBox(
              maxHeight: double.infinity,
              alignment: Alignment.centerLeft,
              child: label == null
                  ? const SizedBox.shrink()
                  : Text(
                      label!,
                      style: labelStyle,
                      textScaler: scaler,
                      maxLines: 1,
                    ),
            ),
          ),
          Expanded(
            child: CustomPaint(
              painter: _RowPainter(
                bands: bands,
                endsAt: endsAt,
                track: scheme.onSurface.withValues(alpha: 0.06),
                grid: scheme.outlineVariant.withValues(alpha: 0.6),
                night: colours.sleepNight,
                nap: colours.sleep,
              ),
            ),
          ),
        ],
      ),
    );
    return ArrowKeyButton(
      semanticLabel: semanticLabel,
      onTap: onTap,
      focusNode: focusNode,
      child: row,
    );
  }
}

class _RowPainter extends CustomPainter {
  _RowPainter({
    required this.bands,
    required this.endsAt,
    required this.track,
    required this.grid,
    required this.night,
    required this.nap,
  });

  final List<SleepPatternBand> bands;
  final double? endsAt;
  final Color track;
  final Color grid;
  final Color night;
  final Color nap;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 4);
    final trackWidth = size.width * (endsAt ?? 1);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, trackWidth, size.height),
        radius,
      ),
      Paint()..color = track,
    );
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final h in const [6, 12, 18]) {
      final x = size.width * h / 24;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (final b in bands) {
      final left = size.width * b.from / 24;
      // Never thinner than a hairline: a twenty-minute catnap on a month's
      // row is barely a pixel, and it happened.
      final width = (size.width * (b.to - b.from) / 24).clamp(1.5, size.width);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, 0, width, size.height),
          radius,
        ),
        Paint()..color = b.night ? night : nap,
      );
    }
  }

  @override
  bool shouldRepaint(_RowPainter old) =>
      old.bands != bands ||
      old.endsAt != endsAt ||
      old.track != track ||
      old.grid != grid ||
      old.night != night ||
      old.nap != nap;
}

/// "12a 6a 12p 6p 12a" under the rows, each centred on its hour, the ends
/// held inside the chart.
class _HourAxis extends StatelessWidget {
  const _HourAxis({required this.style, required this.scaler});

  final TextStyle? style;
  final TextScaler scaler;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        return SizedBox(
          height: scaler.scale((style?.fontSize ?? 11) * 1.4),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final h in const [0, 6, 12, 18, 24])
                Positioned(
                  left: h == 24 ? null : (h == 0 ? 0 : w * h / 24 - 20),
                  right: h == 24 ? 0 : null,
                  width: h == 0 || h == 24 ? null : 40,
                  child: Text(
                    hourLabel(h % 24),
                    style: style,
                    textScaler: scaler,
                    maxLines: 1,
                    textAlign: h == 0
                        ? TextAlign.left
                        : h == 24
                        ? TextAlign.right
                        : TextAlign.center,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.colour, required this.label});

  final Color colour;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            color: colour,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
