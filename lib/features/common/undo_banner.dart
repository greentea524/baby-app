import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// How long a [showUndoBanner] stays if nobody touches it.
const Duration undoBannerDuration = Duration(seconds: 4);

/// Kept clear at either end of the top bar: the back button on one side, and
/// the icon at the corner on the other.
const double _cornersClear = 56;

/// How far up a swipe has to go to put the banner away.
const double _swipeAway = 12;

OverlayEntry? _current;

/// Says that something was logged, with a one-tap way to take it back, in a
/// small banner at the top of the screen.
///
/// It was a snack bar along the bottom once. Forms opened from Home sit
/// inside the page, and a snack bar is drawn over the page, so logging one
/// thing and then opening the form for the next put the bar right on that
/// form's Save button. Nothing in the app is saved from the top of the
/// screen. The banner covers only the middle of the top bar for a moment: a
/// page's title, or on Home the drop-off icon. The back button and whatever
/// is at the corners stay free to tap.
///
/// It goes by itself after [undoBannerDuration], with its ✕, or with a swipe
/// upwards. One at a time: a new one takes the place of the last.
///
/// Takes the [overlay] rather than a context because the sheet asking for it
/// is usually about to close: read `Overlay.of(context, rootOverlay: true)`
/// first. The root one, so the banner is over whatever is opened next.
///
/// Returns a way to take this banner down early, for a save that then fails.
/// Safe to call after it has gone.
VoidCallback showUndoBanner(
  OverlayState overlay, {
  required String message,
  required VoidCallback onUndo,
}) {
  _remove(_current);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _UndoBanner(
      message: message,
      onUndo: onUndo,
      onGone: () => _remove(entry),
    ),
  );
  _current = entry;
  overlay.insert(entry);
  return () => _remove(entry);
}

void _remove(OverlayEntry? entry) {
  if (entry == null || !identical(entry, _current)) return;
  _current = null;
  entry
    ..remove()
    ..dispose();
}

class _UndoBanner extends StatefulWidget {
  const _UndoBanner({
    required this.message,
    required this.onUndo,
    required this.onGone,
  });

  final String message;
  final VoidCallback onUndo;
  final VoidCallback onGone;

  @override
  State<_UndoBanner> createState() => _UndoBannerState();
}

class _UndoBannerState extends State<_UndoBanner>
    with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  Timer? _timer;
  bool _leaving = false;
  double _swiped = 0;

  @override
  void initState() {
    super.initState();
    _slide.forward();
    _timer = Timer(undoBannerDuration, _leave);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slide.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_leaving) return;
    _leaving = true;
    _timer?.cancel();
    await _slide.reverse();
    if (mounted) widget.onGone();
  }

  void _undo() {
    // Once only: a second tap while it slides away would undo it again.
    if (_leaving) return;
    widget.onUndo();
    unawaited(_leave());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final curve = CurvedAnimation(parent: _slide, curve: Curves.easeOut);
    return Positioned(
      top: 0,
      left: _cornersClear,
      right: _cornersClear,
      child: SafeArea(
        bottom: false,
        // Off the very edge, and level with the top bar's buttons.
        minimum: const EdgeInsets.only(top: 4),
        // Only the banner itself takes taps, not the width it could fill.
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, -1),
              end: Offset.zero,
            ).animate(curve),
            child: FadeTransition(
              opacity: curve,
              child: GestureDetector(
                // By distance, not speed: a slow swipe means it as much as
                // a quick one.
                onVerticalDragStart: (_) => _swiped = 0,
                onVerticalDragUpdate: (drag) {
                  _swiped += drag.primaryDelta ?? 0;
                  if (_swiped < -_swipeAway) unawaited(_leave());
                },
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  child: Material(
                    key: const ValueKey('undo-banner'),
                    color: scheme.inverseSurface,
                    elevation: 3,
                    borderRadius: BorderRadius.circular(24),
                    clipBehavior: Clip.antiAlias,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 16),
                        Flexible(
                          child: Text(
                            widget.message,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: scheme.onInverseSurface,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _undo,
                          style: TextButton.styleFrom(
                            foregroundColor: scheme.inversePrimary,
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Text('Undo'),
                        ),
                        IconButton(
                          onPressed: _leave,
                          tooltip: 'Close',
                          color: scheme.onInverseSurface,
                          iconSize: 18,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
