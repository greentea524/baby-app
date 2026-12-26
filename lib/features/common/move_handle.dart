import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// The handle at the end of a row that can be moved: drag it, or tap it for
/// "Move up" and "Move down".
///
/// Dragging was the only way, which left out anyone on a keyboard or a
/// screen reader, or who finds a drag hard to do. For use inside a
/// [ReorderableListView] with `buildDefaultDragHandles: false`.
class MoveHandle extends StatelessWidget {
  const MoveHandle({
    super.key,
    required this.label,
    required this.index,
    required this.count,
    required this.onMove,
  });

  /// What is being moved, as the row says it.
  final String label;
  final int index;
  final int count;

  /// The same as [ReorderableListView.onReorderItem].
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) {
    return ReorderableDragStartListener(
      index: index,
      child: PopupMenuButton<int>(
        tooltip: 'Move $label',
        icon: const Icon(Icons.drag_handle),
        onSelected: (to) {
          onMove(index, to);
          // The row moving is all there is to see, so it has to be said.
          SemanticsService.sendAnnouncement(
            View.of(context),
            '$label is now ${to + 1} of $count',
            Directionality.of(context),
          );
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: index - 1,
            enabled: index > 0,
            child: const _Choice(Icons.arrow_upward, 'Move up'),
          ),
          PopupMenuItem(
            value: index + 1,
            enabled: index < count - 1,
            child: const _Choice(Icons.arrow_downward, 'Move down'),
          ),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon),
      const SizedBox(width: 12),
      Flexible(child: Text(text)),
    ],
  );
}
