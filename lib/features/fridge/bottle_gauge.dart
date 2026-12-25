import 'package:material_ui/material_ui.dart';

import '../../data/models/fridge_bottle.dart';
import 'fridge_order.dart';

/// A feeding bottle, drawn filled to how much is in it.
///
/// Standing at an open fridge, "how full is it" is answered faster by a
/// picture of a bottle than by a number: the eye compares levels across a
/// row of bottles before it has read any of their labels. The number stays on
/// the card beside it for the record.
///
/// Full means the bottle's own size ([bottleCapacity]): the household's
/// small bottle, or its large one for more than a small one holds. Quarter
/// marks up the side, so a level can be read to the nearest 30 ml of a
/// 120 ml bottle the way the real bottle's own markings are read.
///
/// With [beside] a large bottle, a small one is drawn shorter and narrower,
/// standing on the same line, so the two sizes look like two sizes.
///
/// Coloured by kind, from the theme rather than chosen by hand, so it follows
/// the accent and the dark theme like everything else: breast milk in the
/// primary colours, formula in the tertiary, whole milk in the secondary.
///
/// A bottle combined from milk of different ages is drawn in bands, one per
/// age, oldest at the bottom and in the strongest shade: how much of what
/// age is in it, at a glance. See [mixShades].
class BottleGauge extends StatelessWidget {
  const BottleGauge({
    super.key,
    required this.amountMl,
    required this.kind,
    this.layers = const [],
    this.vessel = Vessel.bottle,
    this.sizes = defaultBottleSizes,
    this.beside = false,
  });

  final double amountMl;

  /// The household's bottle sizes: which size this is, and how full.
  final BottleSizes sizes;

  /// Whether a large bottle stands next to this one, so a small one is
  /// drawn smaller. Without one, every bottle fills its space as before.
  final bool beside;

  /// How a small bottle is drawn next to a large one: its share of the
  /// large one's height and width.
  static const double smallHeight = 0.72;
  static const double smallWidth = 0.86;
  final MilkKind kind;

  /// A feeding bottle, or a storage container: drawn as what is on the
  /// shelf, filled the same way.
  final Vessel vessel;

  /// What is in it, oldest first ([FridgeBottle.layers]). Fewer than two is
  /// one age, drawn in one colour.
  final List<MilkPart> layers;

  /// Width to height: a feeding bottle, tall and narrow.
  static const aspectRatio = 0.5;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final level = fullness(amountMl, sizes);
    final large = isLargeBottle(amountMl, sizes);
    final (milk, surface) = milkColors(scheme, kind);
    final total = layers.fold<double>(0, (acc, p) => acc + p.amountMl);
    final shades = mixShades(scheme, kind, layers.length);
    final bands = layers.length < 2 || total <= 0
        ? [(1.0, milk)]
        : [
            for (var i = 0; i < layers.length; i++)
              (layers[i].amountMl / total, shades[i]),
          ];

    // The drawing carries nothing a screen reader could use, so it says the
    // one thing it adds to the card: the level. The amount is read out from
    // the text beside it.
    return Semantics(
      label: [
        if (large) 'Large',
        if (vessel == Vessel.container) vessel.label,
        '${(level * 100).round()}% full',
      ].join(', '),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: _Sized(
          small: beside && !large,
          child: CustomPaint(
            painter: BottlePainter(
              level: level,
              bands: bands,
              vessel: vessel,
              surface: surface,
              glass: scheme.surfaceContainerLowest,
              outline: scheme.outline,
              teat: scheme.surfaceContainerHighest,
              collar: scheme.outlineVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// A small bottle's drawing next to a large one: shorter and narrower,
/// standing on the shelf with it.
class _Sized extends StatelessWidget {
  const _Sized({required this.small, required this.child});

  final bool small;
  final Widget child;

  @override
  Widget build(BuildContext context) => small
      ? Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            key: const ValueKey('bottle-small'),
            heightFactor: BottleGauge.smallHeight,
            widthFactor: BottleGauge.smallWidth,
            child: child,
          ),
        )
      : child;
}

/// The milk's colour and its surface line's, for [kind]: breast milk in the
/// primary colours, formula in the tertiary, whole milk in the secondary.
(Color milk, Color surface) milkColors(ColorScheme scheme, MilkKind kind) =>
    switch (kind) {
      MilkKind.expressed => (scheme.primaryContainer, scheme.primary),
      MilkKind.formula => (scheme.tertiaryContainer, scheme.tertiary),
      MilkKind.wholeMilk => (scheme.secondaryContainer, scheme.secondary),
    };

/// The shades of [count] ages of [kind]'s milk, oldest first: the oldest
/// the strongest, the newest the plain milk colour, and the rest between.
///
/// Shades of the one colour rather than colours of their own, so it still
/// reads as one kind of milk; strength for age, so the eye goes to the
/// oldest first, which is the milk whose age the bottle is counted from.
List<Color> mixShades(ColorScheme scheme, MilkKind kind, int count) {
  final (milk, surface) = milkColors(scheme, kind);
  if (count < 2) return [milk];
  return [
    for (var i = 0; i < count; i++)
      Color.lerp(milk, surface, 0.75 * (count - 1 - i) / (count - 1))!,
  ];
}

/// The bottle itself: teat, collar and body, with the milk inside the body.
///
/// Public for its [shouldRepaint] and for tests, which check the level it is
/// asked to draw rather than pixels.
class BottlePainter extends CustomPainter {
  const BottlePainter({
    required this.level,
    required this.bands,
    this.vessel = Vessel.bottle,
    required this.surface,
    required this.glass,
    required this.outline,
    required this.teat,
    required this.collar,
  });

  /// How full, 0 to 1.
  final double level;

  /// What to draw: a teat and collar on a bottle, a screw lid on a
  /// straight-sided container.
  final Vessel vessel;

  /// The milk, bottom up: each band's share of it, and its colour. One band
  /// for a bottle of one age.
  final List<(double, Color)> bands;

  /// The colour of the milk at the bottom: the only one, for a bottle of one
  /// age.
  Color get milk => bands.first.$2;

  /// The line across the top of the milk. Its own colour, darker than the
  /// milk, because a level is read off an edge.
  final Color surface;
  final Color glass;
  final Color outline;
  final Color teat;
  final Color collar;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final stroke = (w * 0.035).clamp(1.2, 3.0);
    final half = stroke / 2;
    final cx = w / 2;

    final container = vessel == Vessel.container;
    final teatBottom = h * 0.2;
    // A container's lid sits low and flat on it, where a bottle has its
    // teat and collar, so it stands a little shorter than a bottle.
    final collarBottom = container ? h * 0.24 : h * 0.3;
    final lidTop = h * 0.12;

    final lines = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = outline;

    // The body: squared-off shoulders under the collar, a rounded base. A
    // container's is a straight-sided cup, barely rounded at all.
    final body = container
        ? RRect.fromLTRBAndCorners(
            half,
            collarBottom,
            w - half,
            h - half,
            bottomLeft: Radius.circular(w * 0.08),
            bottomRight: Radius.circular(w * 0.08),
          )
        : RRect.fromLTRBAndCorners(
            half,
            collarBottom,
            w - half,
            h - half,
            topLeft: Radius.circular(w * 0.1),
            topRight: Radius.circular(w * 0.1),
            bottomLeft: Radius.circular(w * 0.22),
            bottomRight: Radius.circular(w * 0.22),
          );
    canvas.drawRRect(body, Paint()..color = glass);

    // The milk, clipped to the body so it takes the shape of the base.
    if (level > 0) {
      final top = body.bottom - body.height * level;
      canvas
        ..save()
        ..clipRRect(body);
      var bottom = body.bottom;
      for (final (i, (share, colour)) in bands.indexed) {
        final bandTop = i == bands.length - 1
            ? top
            : bottom - body.height * level * share;
        canvas.drawRect(
          Rect.fromLTRB(body.left, bandTop, body.right, bottom),
          Paint()..color = colour,
        );
        bottom = bandTop;
      }
      // A full bottle's surface would sit on the shoulder line, where it only
      // thickens the outline.
      if (level < 1) {
        canvas.drawLine(
          Offset(body.left, top),
          Offset(body.right, top),
          Paint()
            ..color = surface
            ..strokeWidth = stroke,
        );
      }
      canvas.restore();
    }

    // Quarter marks down the left, like the printed scale on a real bottle.
    final ticks = Paint()
      ..color = outline.withValues(alpha: 0.6)
      ..strokeWidth = (stroke * 0.7).clamp(1.0, 2.0);
    for (final quarter in const [0.25, 0.5, 0.75]) {
      final y = body.bottom - body.height * quarter;
      canvas.drawLine(
        Offset(body.left, y),
        Offset(body.left + w * (quarter == 0.5 ? 0.26 : 0.16), y),
        ticks,
      );
    }
    canvas.drawRRect(body, lines);

    if (container) {
      // The screw lid: flat, a touch wider than the body, ridged for grip.
      final lid = RRect.fromLTRBR(
        half,
        lidTop,
        w - half,
        collarBottom,
        Radius.circular(w * 0.06),
      );
      canvas
        ..drawRRect(lid, Paint()..color = collar)
        ..drawRRect(lid, lines);
      final ridges = Paint()
        ..color = outline.withValues(alpha: 0.6)
        ..strokeWidth = (stroke * 0.7).clamp(1.0, 2.0);
      for (var i = 1; i < 6; i++) {
        final x = w * i / 6;
        canvas.drawLine(
          Offset(x, lidTop + stroke),
          Offset(x, collarBottom - stroke),
          ridges,
        );
      }
      return;
    }

    // The collar screwed on over the shoulders, narrower than the body.
    final collarRect = RRect.fromLTRBR(
      cx - w * 0.36,
      teatBottom,
      cx + w * 0.36,
      collarBottom,
      Radius.circular(w * 0.06),
    );
    canvas
      ..drawRRect(collarRect, Paint()..color = collar)
      ..drawRRect(collarRect, lines);

    // The teat: a rounded dome on the collar.
    final teatHalf = w * 0.17;
    final teatRect = RRect.fromLTRBAndCorners(
      cx - teatHalf,
      half,
      cx + teatHalf,
      teatBottom,
      topLeft: Radius.circular(teatHalf),
      topRight: Radius.circular(teatHalf),
    );
    canvas
      ..drawRRect(teatRect, Paint()..color = teat)
      ..drawRRect(teatRect, lines);
  }

  @override
  bool shouldRepaint(BottlePainter old) =>
      old.level != level ||
      old.vessel != vessel ||
      !_sameBands(old.bands, bands) ||
      old.surface != surface ||
      old.glass != glass ||
      old.outline != outline ||
      old.teat != teat ||
      old.collar != collar;
}

bool _sameBands(List<(double, Color)> a, List<(double, Color)> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
