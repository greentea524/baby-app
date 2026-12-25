import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/format/volume_entry.dart';

/// A ruler to drag for an amount, under an amount field.
///
/// The field is still there to type into, but at a night feed with the
/// baby in one arm a thumb along a ruler beats a keyboard: it snaps to 5 ml
/// (a quarter ounce in fl oz), clicks at each step, and shows the amount in
/// a pill over the centre line as it goes.
///
/// [controller] is the field's own, so the two stay one amount: typing moves
/// the ruler, dragging rewrites the field. [onChanged] is called with the
/// new text whenever a drag changes it, just as typing would.
class VolumeRuler extends StatefulWidget {
  const VolumeRuler({
    super.key,
    required this.controller,
    required this.unit,
    required this.onChanged,
    this.maxMl = 400,
  });

  final TextEditingController controller;
  final VolumeUnit unit;
  final ValueChanged<String> onChanged;

  /// Where the ruler stops. A typed amount past it is kept; the ruler just
  /// rests at its end.
  final double maxMl;

  /// The space between two steps on screen.
  static const double spacing = 10;

  static const double _height = 64;

  @override
  State<VolumeRuler> createState() => _VolumeRulerState();
}

class _VolumeRulerState extends State<VolumeRuler> {
  late final ScrollController _scroll;
  late int _index;

  /// While a finger is on the ruler, the field follows the ruler and not
  /// the other way round.
  bool _dragging = false;

  double get _step => widget.unit == VolumeUnit.ml ? 5 : 0.25;

  /// Steps between labelled ticks: every 50 ml, every ounce.
  int get _major => widget.unit == VolumeUnit.ml ? 10 : 4;

  int get _emptyStart =>
      (widget.unit.fromMl(100) / _step).round().clamp(0, _count);

  int get _count => (widget.unit.fromMl(widget.maxMl) / _step).floor();

  String _text(int index) {
    final v = index * _step;
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    // Quarter ounces: "4.25", "4.5" — never "4.50".
    return v.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
  }

  /// The step the field's text is at, or null with nothing typed.
  int? _indexOfText() {
    final typed = double.tryParse(widget.controller.text.trim());
    if (typed == null) return null;
    return (typed / _step).round().clamp(0, _count);
  }

  @override
  void initState() {
    super.initState();
    // With nothing set, start mid-way along a usual bottle rather than at
    // zero, where half the ruler would be empty space. The pill still says
    // nothing is set until it is dragged.
    _index = _indexOfText() ?? _emptyStart;
    _scroll = ScrollController(
      initialScrollOffset: _index * VolumeRuler.spacing,
    );
    widget.controller.addListener(_followText);
  }

  @override
  void didUpdateWidget(VolumeRuler old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_followText);
      widget.controller.addListener(_followText);
    }
    // Another unit is another scale: put the ruler where the (converted)
    // text now says.
    if (old.unit != widget.unit) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _followText());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_followText);
    _scroll.dispose();
    super.dispose();
  }

  /// Typed, picked from a suggestion, or converted: move to match.
  void _followText() {
    if (_dragging || !mounted) return;
    final i = _indexOfText();
    if (i == null) {
      setState(() {});
      return;
    }
    if (i != _index) setState(() => _index = i);
    if (_scroll.hasClients) _scroll.jumpTo(i * VolumeRuler.spacing);
  }

  void _set(int i) {
    if (i == _index && widget.controller.text.isNotEmpty) return;
    _index = i;
    final text = _text(i);
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    HapticFeedback.selectionClick();
    widget.onChanged(text);
    setState(() {});
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _dragging = true;
    } else if (n is ScrollUpdateNotification && _dragging) {
      final i = (n.metrics.pixels / VolumeRuler.spacing).round().clamp(
        0,
        _count,
      );
      _set(i);
    } else if (n is ScrollEndNotification && _dragging) {
      _dragging = false;
      // Come to rest on the step, not between two.
      final target = _index * VolumeRuler.spacing;
      if ((n.metrics.pixels - target).abs() > 0.5) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.animateTo(
              target,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
            );
          }
        });
      }
    }
    return false;
  }

  void _nudge(int by) {
    final i = ((_indexOfText() ?? _index) + by).clamp(0, _count);
    _set(i);
    if (_scroll.hasClients) _scroll.jumpTo(i * VolumeRuler.spacing);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final empty = _indexOfText() == null;
    final label = empty
        ? 'Slide to set'
        : '${widget.controller.text.trim()} ${widget.unit.label}';
    final textScaler = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.4);

    return Semantics(
      slider: true,
      label: 'Amount',
      value: empty ? 'not set' : label,
      increasedValue:
          '${_text((_index + 1).clamp(0, _count))} '
          '${widget.unit.label}',
      decreasedValue:
          '${_text((_index - 1).clamp(0, _count))} '
          '${widget.unit.label}',
      onIncrease: () => _nudge(1),
      onDecrease: () => _nudge(-1),
      child: ExcludeSemantics(
        child: Column(
          key: const ValueKey('volume-ruler'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            DecoratedBox(
              decoration: BoxDecoration(
                color: empty ? scheme.surfaceContainerHighest : scheme.primary,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Text(
                  label,
                  key: const ValueKey('volume-ruler-value'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: empty ? scheme.onSurfaceVariant : scheme.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                final half = box.maxWidth / 2;
                return SizedBox(
                  height: VolumeRuler._height * textScaler.scale(1),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ShaderMask(
                          // Softly fade ticks into whatever background holds
                          // the ruler, in both light and dark themes (#56).
                          shaderCallback: (bounds) {
                            final fade = bounds.width <= 0
                                ? 0.0
                                : (28.0 / bounds.width).clamp(0.0, 0.35);
                            return LinearGradient(
                              colors: const [
                                Colors.transparent,
                                Colors.black,
                                Colors.black,
                                Colors.transparent,
                              ],
                              stops: [0.0, fade, 1.0 - fade, 1.0],
                            ).createShader(bounds);
                          },
                          blendMode: BlendMode.dstIn,
                          child: ScrollConfiguration(
                            // Desktop web mouse and trackpad pointers drag the
                            // ruler as smoothly as touch (#56).
                            behavior: ScrollConfiguration.of(context).copyWith(
                              dragDevices: PointerDeviceKind.values.toSet(),
                            ),
                            child: NotificationListener<ScrollNotification>(
                              onNotification: _onScroll,
                              child: SingleChildScrollView(
                                controller: _scroll,
                                scrollDirection: Axis.horizontal,
                                physics: const ClampingScrollPhysics(),
                                padding: EdgeInsets.symmetric(horizontal: half),
                                child: CustomPaint(
                                  size: Size(
                                    _count * VolumeRuler.spacing + 1,
                                    VolumeRuler._height * textScaler.scale(1),
                                  ),
                                  painter: _RulerPainter(
                                    count: _count,
                                    major: _major,
                                    label: (i) => _text(i),
                                    tick: scheme.outline,
                                    text: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                    textScaler: textScaler,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // The centre line, over the ruler, from the pill down.
                      Positioned(
                        left: half - 1,
                        top: 0,
                        bottom: 0,
                        child: IgnorePointer(
                          child: Container(width: 2, color: scheme.primary),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _RulerPainter extends CustomPainter {
  _RulerPainter({
    required this.count,
    required this.major,
    required this.label,
    required this.tick,
    required this.text,
    required this.textScaler,
  });

  final int count;
  final int major;
  final String Function(int) label;
  final Color tick;
  final TextStyle text;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tick
      ..strokeWidth = 1.5;
    final bottom = size.height;
    for (var i = 0; i <= count; i++) {
      final x = i * VolumeRuler.spacing;
      final isMajor = i % major == 0;
      final isMid = !isMajor && i % 2 == 0;
      final h = isMajor ? 22.0 : (isMid ? 14.0 : 8.0);
      canvas.drawLine(Offset(x, bottom), Offset(x, bottom - h), paint);
      if (isMajor) {
        final tp = TextPainter(
          text: TextSpan(text: label(i), style: text),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, bottom - h - 4 - tp.height));
      }
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) =>
      old.count != count ||
      old.major != major ||
      old.tick != tick ||
      old.text != text ||
      old.textScaler != textScaler;
}
