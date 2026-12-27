import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Many small buttons of one kind, such as the days of a month or the bars of
/// a chart, as a single stop for the Tab key with the arrow keys moving
/// between them.
///
/// A stop for every day would be sixty presses of Tab to get past a
/// checklist's calendar. This is how a calendar works elsewhere: Tab in,
/// arrows about, Tab out. Home and End go to the first and the last.
///
/// Tab arrives on the last button at first, which in every use here is the
/// latest day, and after that on whichever was used last.
class ArrowKeyGroup extends StatefulWidget {
  const ArrowKeyGroup({
    super.key,
    required this.count,
    this.columns = 1,
    this.onMove,
    required this.builder,
  });

  /// How many buttons there are.
  final int count;

  /// How many sit side by side, which is how far up and down go.
  final int columns;

  /// Told which one an arrow, Home or End went to, for a chart that reads
  /// each out as it is reached. Not told of Tab arriving, nor of a tap.
  final ValueChanged<int>? onMove;

  /// Builds the buttons, each an [ArrowKeyButton] or an [ArrowKeyPoint] with
  /// its own node.
  final Widget Function(BuildContext context, List<FocusNode> nodes) builder;

  @override
  State<ArrowKeyGroup> createState() => _ArrowKeyGroupState();
}

class _ArrowKeyGroupState extends State<ArrowKeyGroup> {
  final _nodes = <_ArrowKeyNode>[];

  /// The one that Tab stops at.
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _resize();
  }

  @override
  void didUpdateWidget(ArrowKeyGroup old) {
    super.didUpdateWidget(old);
    if (old.count != widget.count) _resize();
  }

  @override
  void dispose() {
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  void _resize() {
    final inUse = _nodes.any((n) => n.hasFocus);
    while (_nodes.length > widget.count) {
      // Let go of after this frame, once its button has let go of it.
      final gone = _nodes.removeLast();
      WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
    }
    while (_nodes.length < widget.count) {
      final node = _ArrowKeyNode(this);
      node.addListener(() {
        if (node.hasPrimaryFocus) _current = _nodes.indexOf(node);
      });
      _nodes.add(node);
    }
    if (!inUse || _current >= widget.count) _current = widget.count - 1;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    // Alt and an arrow is the browser's Back, and the rest are its own too.
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed ||
        keys.isControlPressed ||
        keys.isMetaPressed ||
        keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final at = _nodes.indexWhere((n) => n.hasPrimaryFocus);
    if (at < 0) return KeyEventResult.ignored;

    final last = _nodes.length - 1;
    final key = event.logicalKey;
    final int to;
    if (key == LogicalKeyboardKey.arrowLeft) {
      to = at == 0 ? 0 : at - 1;
    } else if (key == LogicalKeyboardKey.arrowRight) {
      to = at == last ? last : at + 1;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      to = at - widget.columns;
    } else if (key == LogicalKeyboardKey.arrowDown) {
      to = at + widget.columns;
    } else if (key == LogicalKeyboardKey.home) {
      to = 0;
    } else if (key == LogicalKeyboardKey.end) {
      to = last;
    } else {
      return KeyEventResult.ignored;
    }
    // Off the top or the bottom, the page scrolls as it would anywhere else.
    if (to < 0 || to > last) return KeyEventResult.ignored;
    if (to != at) {
      FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
        _nodes[to],
        alignmentPolicy: to > at
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
    widget.onMove?.call(to);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: _onKey,
    child: widget.builder(context, _nodes),
  );
}

/// Passed over by Tab unless it is the one its group stops at.
///
/// Worked out when asked rather than set on each as the focus moves: that
/// happens while Flutter is still telling the buttons about the move, and
/// changing one of them then is an error.
class _ArrowKeyNode extends FocusNode {
  _ArrowKeyNode(this._group) : super(debugLabel: 'ArrowKeyGroup');

  final _ArrowKeyGroupState _group;

  @override
  bool get skipTraversal =>
      super.skipTraversal || _group._nodes.indexOf(this) != _group._current;

  /// Left alone: a [Focus] reads the answer above and hands it back to be
  /// kept, and a button passed over once would be passed over for good.
  @override
  set skipTraversal(bool value) {}
}

/// One button in an [ArrowKeyGroup]: drawn as [child], and pressed by touch,
/// mouse, Enter, the space bar or a screen reader alike.
class ArrowKeyButton extends StatelessWidget {
  const ArrowKeyButton({
    super.key,
    required this.semanticLabel,
    required this.onTap,
    required this.focusNode,
    required this.child,
  });

  /// What a screen reader says for it, in place of anything in [child].
  final String semanticLabel;

  /// Null for one that is only a picture, such as a day still to come. It is
  /// read out, and the keyboard passes it by.
  final VoidCallback? onTap;

  /// From the group. Not needed without an [onTap].
  final FocusNode? focusNode;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    if (tap == null) {
      return Semantics(
        label: semanticLabel,
        excludeSemantics: true,
        child: child,
      );
    }
    return Semantics(
      container: true,
      button: true,
      label: semanticLabel,
      onTap: tap,
      child: _KeyPress(
        focusNode: focusNode,
        onPress: tap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: tap,
          child: ExcludeSemantics(child: child),
        ),
      ),
    );
  }
}

/// One bar or dot of a painted chart, in an [ArrowKeyGroup] laid over it.
///
/// Draws nothing, and takes no touch of its own: a chart is tapped as a
/// whole and works out what was meant, since its dots can sit closer
/// together than a finger is wide.
class ArrowKeyPoint extends StatelessWidget {
  const ArrowKeyPoint({
    super.key,
    required this.order,
    required this.semanticLabel,
    required this.focusNode,
    required this.onPress,
    this.onTap,
    this.selected,
  });

  /// Its place in the chart, which is the order it is read out in.
  final int order;

  final String semanticLabel;
  final FocusNode focusNode;

  /// Enter or the space bar.
  final VoidCallback onPress;

  /// What a screen reader's press does. Without it this is read out as a
  /// value, not a button.
  final VoidCallback? onTap;

  final bool? selected;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    sortKey: OrdinalSortKey(order.toDouble()),
    button: onTap != null,
    selected: selected,
    label: semanticLabel,
    onTap: onTap,
    child: _KeyPress(
      focusNode: focusNode,
      onPress: onPress,
      child: const SizedBox.expand(),
    ),
  );
}

/// Takes the keyboard's focus, and its Enter and space bar.
class _KeyPress extends StatelessWidget {
  const _KeyPress({
    required this.focusNode,
    required this.onPress,
    required this.child,
  });

  final FocusNode? focusNode;
  final VoidCallback onPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void press(Intent _) => onPress();
    return FocusableActionDetector(
      focusNode: focusNode,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: press),
        // What Enter sends on the web.
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: press,
        ),
      },
      child: child,
    );
  }
}
