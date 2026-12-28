import 'dart:math' as math;
import 'dart:ui' show clampDouble, lerpDouble;

import 'package:material_ui/material_ui.dart';

/// A [SegmentedButton] that stacks its choices when a word in one of them does
/// not fit side by side.
///
/// The plain one gives every choice the same share of the width whatever is
/// in it. On a small phone, or at a large text size, that broke words in the
/// middle: "Syste / m", or "Week" a letter to a line. One under another, each
/// has the whole width. For labels of one word: stacked, a longer one would
/// have only the one line.
///
/// Not for inside an [AlertDialog], which asks its content for a size before
/// laying it out: a [LayoutBuilder] cannot answer that.
class FittedSegments<T> extends StatelessWidget {
  const FittedSegments({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
    this.emptySelectionAllowed = false,
    this.filled = false,
  });

  /// Each with a [Text] for its label.
  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>>? onSelectionChanged;
  final bool emptySelectionAllowed;

  /// The chosen one in the app's own colour, and no tick on it: four choices
  /// across a phone leave no room for one beside "Medium". The colour is a
  /// strong one, so that it is as plain which is chosen as a tick made it.
  final bool filled;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = box.maxWidth / segments.length;
      if (filled) return _filled(context, room);
      final (words, usual) = _needs(context);
      final fits = words + usual <= room;
      final tight = !fits && words + _tightGap + _tight.horizontal <= room;
      return SegmentedButton<T>(
        direction: fits || tight ? Axis.horizontal : Axis.vertical,
        // A few pixels short is no reason to stack them: "Month" with its
        // tick is, on an ordinary phone.
        style: tight
            ? const ButtonStyle(padding: WidgetStatePropertyAll(_tight))
            : null,
        showSelectedIcon: !tight,
        segments: tight ? [for (final s in segments) _tightened(s)] : segments,
        selected: selected,
        emptySelectionAllowed: emptySelectionAllowed,
        onSelectionChanged: onSelectionChanged,
      );
    },
  );

  Widget _filled(BuildContext context, double room) {
    final scheme = Theme.of(context).colorScheme;
    WidgetStateProperty<Color?> chosen(Color colour) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? colour : null,
        );
    final words = _longestWord(context).ceilToDouble() + 1;
    return SegmentedButton<T>(
      direction: words + _tight.horizontal <= room
          ? Axis.horizontal
          : Axis.vertical,
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(_tight),
        backgroundColor: chosen(scheme.primary),
        foregroundColor: chosen(scheme.onPrimary),
      ),
      showSelectedIcon: false,
      segments: segments,
      selected: selected,
      emptySelectionAllowed: emptySelectionAllowed,
      onSelectionChanged: onSelectionChanged,
    );
  }

  static const _tight = EdgeInsets.symmetric(horizontal: 6);
  static const double _tightGap = 4;

  /// With its icon, or its tick, as part of the label. SegmentedButton puts
  /// its own padding round one that has an icon, whatever it is told.
  ButtonSegment<T> _tightened(ButtonSegment<T> segment) {
    final icon = selected.contains(segment.value)
        ? const Icon(Icons.check, size: _icon)
        : segment.icon;
    return ButtonSegment(
      value: segment.value,
      enabled: segment.enabled,
      tooltip: segment.tooltip,
      label: icon == null
          ? segment.label
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: _tightGap,
              children: [
                icon,
                Flexible(child: segment.label!),
              ],
            ),
    );
  }

  static const double _icon = 18;

  /// The width the longest word needs with an icon, since whichever choice is
  /// made has its tick, and what usually goes between and round the two.
  (double, double) _needs(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final words = _longestWord(context);

    // What SegmentedButton itself puts round a label with an icon.
    final scale = scaler.scale(14) / 14;
    final gap = lerpDouble(8, 4, clampDouble(scale, 1, 2) - 1)!;
    final padding = ButtonStyleButton.scaledPadding(
      const EdgeInsetsDirectional.fromSTEB(12, 8, 16, 8),
      const EdgeInsets.symmetric(horizontal: 4),
      const EdgeInsets.symmetric(horizontal: 4),
      scale,
    ).horizontal;
    // Rounded up, so that a fraction of a pixel does not break the line.
    return (words.ceilToDouble() + 1 + _icon, gap + padding);
  }

  double _longestWord(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var words = 0.0;
    for (final segment in segments) {
      final painter = TextPainter(
        text: TextSpan(text: (segment.label! as Text).data, style: style),
        textDirection: direction,
        textScaler: scaler,
      )..layout();
      words = math.max(words, painter.minIntrinsicWidth);
      painter.dispose();
    }
    return words;
  }
}
