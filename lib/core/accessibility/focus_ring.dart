import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Draws a clear ring round whatever the keyboard is on.
///
/// Material marks it with a faint tint, about 1.2:1 against the page, where
/// 3:1 is the least that can be relied on to be seen. Every control has its
/// own focus styling to override, and the ones built from an `InkWell` have
/// nowhere to put an outline, so the ring is drawn once, over the whole app,
/// round whichever control has the focus.
///
/// Only while moving about by keyboard, as a browser does it: a tap or a
/// click puts it away, so nobody using a phone ever sees it. Text boxes are
/// left out, since they already draw a thick border of their own.
class FocusRing extends StatefulWidget {
  const FocusRing({super.key, required this.child});

  final Widget child;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  /// Where the ring goes, in this widget's own coordinates.
  final _at = ValueNotifier<Rect?>(null);
  bool _keyboard = false;
  bool _following = false;

  /// The keys that move the focus. Typing in a text box is not among them.
  static final _movers = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    SemanticsBinding.instance.addSemanticsActionListener(_onAction);
    FocusManager.instance.addListener(_measure);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
    SemanticsBinding.instance.removeSemanticsActionListener(_onAction);
    FocusManager.instance.removeListener(_measure);
    _at.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && _movers.contains(event.logicalKey)) {
      _keyboard = true;
      _follow();
    }
    return false;
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _putAway();
  }

  /// On the web a quick tap arrives as this instead of as a pointer.
  void _onAction(SemanticsActionEvent event) {
    if (event.type == SemanticsAction.tap) _putAway();
  }

  void _putAway() {
    _keyboard = false;
    _at.value = null;
  }

  /// Keeps up with the control as the page scrolls or moves under it. Asks
  /// for no frames of its own: it only looks again after one that was drawn
  /// anyway.
  void _follow() {
    if (_following) return;
    _following = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _following = false;
      if (!mounted || !_keyboard) return;
      _measure();
      _follow();
    });
  }

  void _measure() {
    if (mounted) _at.value = _keyboard ? _focused() : null;
  }

  Rect? _focused() {
    final node = FocusManager.instance.primaryFocus;
    final target = node?.context;
    if (target == null || node is FocusScopeNode || !target.mounted) {
      return null;
    }
    if (target.widget is EditableText ||
        target.findAncestorWidgetOfExactType<EditableText>() != null) {
      return null;
    }
    final area = context.findRenderObject();
    final box = target.findRenderObject();
    if (area is! RenderBox || box is! RenderBox) return null;
    if (!area.hasSize || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(area),
      Offset.zero & box.size,
    );
    // Round the control, but never off the edge of the screen: a list row
    // runs the full width, and its ring has to sit just inside.
    final ring = rect
        .inflate(_FocusRingPainter.gap)
        .intersect((Offset.zero & area.size).deflate(_FocusRingPainter.halo));
    return ring.width > 0 && ring.height > 0 ? ring : null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      foregroundPainter: _FocusRingPainter(
        at: _at,
        ring: scheme.primary,
        behind: scheme.surface,
      ),
      child: widget.child,
    );
  }
}

class _FocusRingPainter extends CustomPainter {
  _FocusRingPainter({
    required this.at,
    required this.ring,
    required this.behind,
  }) : super(repaint: at);

  /// Between the control and the middle of the ring.
  static const double gap = 2;
  static const double width = 3;

  /// How far the ring and its surround reach from the middle of the ring.
  static const double halo = 3;

  final ValueNotifier<Rect?> at;
  final Color ring;

  /// Drawn a little wider under the ring, so that it shows up on a filled
  /// button of the same colour as well as on the page.
  final Color behind;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = at.value;
    if (rect == null) return;
    // Buttons are pills or circles; anything taller is a row or a card.
    final radius = rect.shortestSide <= 60 ? rect.shortestSide / 2 : 14.0;
    final outline = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final paint = Paint()..style = PaintingStyle.stroke;
    canvas
      ..drawRRect(
        outline,
        paint
          ..color = behind
          ..strokeWidth = halo * 2,
      )
      ..drawRRect(
        outline,
        paint
          ..color = ring
          ..strokeWidth = width,
      );
  }

  @override
  bool shouldRepaint(_FocusRingPainter old) =>
      old.ring != ring || old.behind != behind || old.at != at;

  @override
  bool? hitTest(Offset position) => false;
}
