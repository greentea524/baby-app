import 'package:material_ui/material_ui.dart';

import '../../core/accessibility/arrow_keys.dart';
import '../../core/format/unit_system.dart';
import '../common/chart_semantics.dart';
import '../common/chart_text.dart';
import '../timeline/timeline_format.dart';
import 'growth_metric.dart';
import 'who_percentiles.dart';

/// A line chart of the baby's measurements for one [metric] over age in
/// months (KAN-163), optionally overlaid with WHO percentile reference
/// curves ([curves], 3rd–97th) when the baby's sex is known.
///
/// Announces itself and each measurement to a screen reader, and its axis
/// labels follow the reader's text size (#24).
///
/// Tapping it picks the nearest measurement and reads it out underneath —
/// date, value, age and percentile — as the trend charts do (#46). By keyboard
/// the arrow keys go from one measurement to the next, reading each out.
class GrowthChart extends StatefulWidget {
  const GrowthChart({
    super.key,
    required this.points,
    required this.metric,
    required this.units,
    this.curves = const [],
    this.height = 240,
    this.birthDate,
    this.percentileOf,
  });

  final List<GrowthPoint> points;
  final GrowthMetric metric;
  final UnitSystem units;
  final List<PercentileCurve> curves;
  final double height;

  /// For the readout's date; without it the readout gives the age only.
  final DateTime? birthDate;

  /// A stored point's WHO percentile, or null when it has none (no sex set).
  final double? Function(GrowthPoint point)? percentileOf;

  @override
  State<GrowthChart> createState() => _GrowthChartState();
}

class _GrowthChartState extends State<GrowthChart> {
  int? _selected;

  @override
  void didUpdateWidget(GrowthChart old) {
    super.didUpdateWidget(old);
    // Another metric, or a measurement added or removed: the index no
    // longer means the same point.
    if (old.metric != widget.metric ||
        old.points.length != widget.points.length) {
      _selected = null;
    }
  }

  String _readout(int i, String unit, List<GrowthPoint> shown) {
    final stored = widget.points[i];
    final p = shown[i];
    final value = p.value.toStringAsFixed(1);
    final age = p.ageMonths < 1
        ? '${(p.ageMonths * 30.4375).round()} days'
        : '${p.ageMonths.toStringAsFixed(1)} mo';
    final percentile = widget.percentileOf?.call(stored);
    return [
      if (widget.birthDate case final b?)
        TimelineFormat.shortDate(dateAtAge(b, p.ageMonths)),
      '$value $unit',
      age,
      if (percentile != null) percentileLabel(percentile),
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final metric = widget.metric;
    final units = widget.units;
    final curves = widget.curves;
    final height = widget.height;
    final theme = Theme.of(context);
    if (points.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            'Log a ${metric.label.toLowerCase()} measurement to see the chart.',
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    // Convert stored (metric) values to US-customary units for the axis.
    List<GrowthPoint> toDisplay(List<GrowthPoint> pts) => [
      for (final p in pts)
        (ageMonths: p.ageMonths, value: metric.toDisplay(p.value, units)),
    ];

    final shown = toDisplay(points);
    final unit = metric.displayUnit(units);
    final text = ChartText.of(
      context,
      style: TextStyle(fontSize: 10, color: theme.colorScheme.onSurfaceVariant),
    );

    final painter = _GrowthChartPainter(
      points: shown,
      curves: [
        for (final c in curves) (label: c.label, points: toDisplay(c.points)),
      ],
      unit: unit,
      line: theme.colorScheme.primary,
      band: theme.colorScheme.tertiary,
      grid: theme.colorScheme.outlineVariant,
      text: text,
      // The percentile labels sit inside the plot against the curves,
      // so they stay a size down from the axis.
      small: ChartText(
        style: text.style.copyWith(fontSize: 8),
        scaler: text.scaler,
      ),
      selected: _selected,
    );

    final selected = _selected;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => GestureDetector(
            behavior: HitTestBehavior.opaque,
            // Each point is read out by itself below. As a control this has no
            // name, and on the web a tap given to it comes without saying
            // where it was, which picks the wrong point.
            excludeFromSemantics: true,
            onTapDown: (d) => setState(() {
              final i = painter.nearest(
                Size(box.maxWidth, height),
                d.localPosition,
              );
              // Tapping the picked point again puts the readout away.
              _selected = i == _selected ? null : i;
            }),
            child: _chart(
              painter,
              points,
              unit,
              shown,
              curves,
              Size(box.maxWidth, height),
            ),
          ),
        ),
        // Always there, so picking a point does not shift the page.
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Text(
            selected == null || selected >= shown.length
                ? 'Tap the chart to read a measurement'
                : _readout(selected, unit, shown),
            key: const ValueKey('growth-readout'),
            textAlign: TextAlign.center,
            style: selected == null
                ? theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  )
                : theme.textTheme.titleSmall,
          ),
        ),
      ],
    );
  }

  Widget _chart(
    _GrowthChartPainter painter,
    List<GrowthPoint> points,
    String unit,
    List<GrowthPoint> shown,
    List<PercentileCurve> curves,
    Size size,
  ) {
    final metric = widget.metric;
    final spots = painter.spots(size);
    void read(int i) => setState(() => _selected = i);
    return SizedBox(
      height: size.height,
      child: Semantics(
        label: growthChartSummary(
          metric: metric.label,
          unit: unit,
          points: shown,
          hasPercentiles: curves.length >= 2,
        ),
        explicitChildNodes: true,
        child: CustomPaint(
          painter: painter,
          child: ArrowKeyGroup(
            count: spots.length,
            // In a line, so up and down are left to scroll the page.
            columns: spots.length,
            onMove: read,
            builder: (context, nodes) => Stack(
              children: [
                for (final (i, node) in nodes.indexed)
                  Positioned.fromRect(
                    rect: spots[i],
                    child: ArrowKeyPoint(
                      order: i,
                      semanticLabel: growthPointLabel(
                        ageMonths: shown[i].ageMonths,
                        value: shown[i].value,
                        unit: unit,
                      ),
                      focusNode: node,
                      onPress: () => read(i),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GrowthChartPainter extends CustomPainter {
  _GrowthChartPainter({
    required this.points,
    required this.curves,
    required this.unit,
    required this.line,
    required this.band,
    required this.grid,
    required this.text,
    required this.small,
    this.selected,
  });

  /// The measurement picked by a tap, ringed and ruled.
  final int? selected;

  final List<GrowthPoint> points;
  final List<PercentileCurve> curves;
  final String unit;
  final Color line;
  final Color band;
  final Color grid;
  final ChartText text;
  final ChartText small;

  static const _yTicks = 4;
  static const _xTicks = 4;

  /// Room above the plot for the "mo · unit" caption, which sits there rather
  /// than on the x-axis. It used to be drawn anchored to the bottom-right
  /// corner — the same spot the last x tick is centred on, so the two were
  /// always overlapping and a larger text size only made it more obvious.
  double get _topPad => text.lineHeight + 6;

  /// The plot rectangle, with gutters sized to the labels that go in them
  /// rather than to constants — at a larger text size the old fixed 40px
  /// left gutter clipped the axis (#24).
  Rect _plot(Size size, _Bounds b) {
    final leftPad = text.widest(_yLabels(b)) + 10;
    // The right edge carries the percentile labels, which are drawn just
    // inside it, plus the "mo · unit" caption.
    final rightPad = curves.isEmpty
        ? 8.0
        : small.widest(curves.map((c) => c.label)) + 8;
    return Rect.fromLTRB(
      leftPad,
      _topPad,
      size.width - rightPad,
      size.height - (text.lineHeight + 12),
    );
  }

  List<String> _yLabels(_Bounds b) => [
    for (var i = 0; i <= _yTicks; i++)
      (b.minY + (b.maxY - b.minY) * i / _yTicks).toStringAsFixed(1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final b = _Bounds.of(points, curves);
    final plot = _plot(size, b);

    Offset toPixel(double x, double y) => Offset(
      plot.left + (x - b.minX) / (b.maxX - b.minX) * plot.width,
      plot.bottom - (y - b.minY) / (b.maxY - b.minY) * plot.height,
    );

    // Shaded band between the outermost percentiles (3rd–97th).
    if (curves.length >= 2) {
      final low = curves.first.points;
      final high = curves.last.points;
      final fill = Path()
        ..moveTo(
          toPixel(high.first.ageMonths, high.first.value).dx,
          toPixel(high.first.ageMonths, high.first.value).dy,
        );
      for (final p in high.skip(1)) {
        final o = toPixel(p.ageMonths, p.value);
        fill.lineTo(o.dx, o.dy);
      }
      for (final p in low.reversed) {
        final o = toPixel(p.ageMonths, p.value);
        fill.lineTo(o.dx, o.dy);
      }
      fill.close();
      canvas.drawPath(fill, Paint()..color = band.withValues(alpha: 0.08));
    }

    // Gridlines + y labels.
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final yLabels = _yLabels(b);
    for (var i = 0; i <= _yTicks; i++) {
      final y = plot.bottom - plot.height * i / _yTicks;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      text.paint(
        canvas,
        yLabels[i],
        Offset(plot.left - 6, y),
        anchorRight: true,
      );
    }
    for (var i = 0; i <= _xTicks; i++) {
      final value = b.minX + (b.maxX - b.minX) * i / _xTicks;
      final x = plot.left + plot.width * i / _xTicks;
      text.paint(
        canvas,
        value.toStringAsFixed(value >= 10 ? 0 : 1),
        Offset(x, plot.bottom + 4),
        centerX: true,
      );
    }
    text.paint(
      canvas,
      'mo · $unit',
      Offset(plot.right, plot.top - text.lineHeight / 2 - 3),
      anchorRight: true,
    );

    // Percentile reference lines + right-edge labels.
    final curvePaint = Paint()
      ..color = band.withValues(alpha: 0.5)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final c in curves) {
      final path = Path();
      for (var i = 0; i < c.points.length; i++) {
        final o = toPixel(c.points[i].ageMonths, c.points[i].value);
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, curvePaint);
      final last = c.points.last;
      small.paint(
        canvas,
        c.label,
        toPixel(last.ageMonths, last.value) + const Offset(3, 0),
      );
    }

    // Child line + dots on top.
    final linePaint = Paint()
      ..color = line
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final o = toPixel(points[i].ageMonths, points[i].value);
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, linePaint);
    final dotPaint = Paint()..color = line;
    for (final p in points) {
      canvas.drawCircle(toPixel(p.ageMonths, p.value), 3.5, dotPaint);
    }

    if (selected case final i? when i < points.length) {
      final o = toPixel(points[i].ageMonths, points[i].value);
      canvas.drawLine(
        Offset(o.dx, plot.top),
        Offset(o.dx, plot.bottom),
        Paint()
          ..color = line.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(
        o,
        7,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  /// The measurement nearest across to [at], in a chart of [size].
  int? nearest(Size size, Offset at) {
    if (points.isEmpty) return null;
    final b = _Bounds.of(points, curves);
    final plot = _plot(size, b);
    double xOf(GrowthPoint p) =>
        plot.left + (p.ageMonths - b.minX) / (b.maxX - b.minX) * plot.width;
    var best = 0;
    for (var i = 1; i < points.length; i++) {
      if ((xOf(points[i]) - at.dx).abs() < (xOf(points[best]) - at.dx).abs()) {
        best = i;
      }
    }
    return best;
  }

  /// Where each measurement is, for a keyboard or a screen reader to land on:
  /// a comfortable size around the dot rather than the 3.5px dot itself.
  List<Rect> spots(Size size) {
    final b = _Bounds.of(points, curves);
    final plot = _plot(size, b);
    return [
      for (final p in points)
        Rect.fromCenter(
          center: Offset(
            plot.left + (p.ageMonths - b.minX) / (b.maxX - b.minX) * plot.width,
            plot.bottom - (p.value - b.minY) / (b.maxY - b.minY) * plot.height,
          ),
          width: 24,
          height: 24,
        ),
    ];
  }

  @override
  bool shouldRepaint(_GrowthChartPainter old) =>
      old.points != points ||
      old.curves != curves ||
      old.line != line ||
      old.selected != selected ||
      old.text != text;
}

/// The value ranges the plot has to cover, padded so the line is not drawn
/// against the edges.
class _Bounds {
  const _Bounds(this.minX, this.maxX, this.minY, this.maxY);

  factory _Bounds.of(List<GrowthPoint> points, List<PercentileCurve> curves) {
    final allX = <double>[
      for (final p in points) p.ageMonths,
      for (final c in curves) ...c.points.map((p) => p.ageMonths),
    ];
    final allY = <double>[
      for (final p in points) p.value,
      for (final c in curves) ...c.points.map((p) => p.value),
    ];
    var minX = allX.reduce((a, b) => a < b ? a : b);
    var maxX = allX.reduce((a, b) => a > b ? a : b);
    var minY = allY.reduce((a, b) => a < b ? a : b);
    var maxY = allY.reduce((a, b) => a > b ? a : b);

    if (maxX - minX < 0.5) {
      minX -= 1;
      maxX += 1;
    }
    if (maxY - minY < 0.5) {
      minY -= 1;
      maxY += 1;
    } else {
      final margin = (maxY - minY) * 0.08;
      minY -= margin;
      maxY += margin;
    }
    if (minX < 0) minX = 0;
    return _Bounds(minX, maxX, minY, maxY);
  }

  final double minX;
  final double maxX;
  final double minY;
  final double maxY;
}
