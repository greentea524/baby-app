import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../home/home_prefs.dart';

/// Where the household puts Home's rows, top to bottom.
///
/// Every row is listed, shown on Home or not, so one switched off keeps its
/// place for when it comes back; those are marked as hidden rather than left
/// out. Dragged by a handle, not by a long press anywhere on the row: a
/// handle says that the rows move, where a long press has to be known about.
class HomeRowOrderScreen extends ConsumerWidget {
  const HomeRowOrderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref.watch(homeRowOrderProvider);
    final notifier = ref.read(homeRowOrderProvider.notifier);
    final theme = Theme.of(context);

    bool shown(HomeRow row) => switch (row) {
      HomeRow.feed || HomeRow.diaper => true,
      HomeRow.pump => ref.watch(showPumpingActionProvider),
      HomeRow.fridge => ref.watch(showFridgeProvider),
      HomeRow.sleep => ref.watch(showSleepProvider),
    };

    final isDefault = _same(order, HomeRowOrderNotifier.defaultOrder);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Home rows'),
        actions: [
          TextButton(
            key: const ValueKey('home-rows-reset'),
            onPressed: isDefault ? null : notifier.reset,
            child: const Text('Reset'),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Drag a row by its handle to move it. The top of this list is '
              'the top of Home.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView(
              buildDefaultDragHandles: false,
              onReorderItem: notifier.move,
              children: [
                for (final (i, row) in order.indexed)
                  ListTile(
                    key: ValueKey('home-row-${row.name}'),
                    leading: Icon(row.icon),
                    title: Text(row.label),
                    subtitle: !shown(row)
                        ? const Text('Hidden — switched off in Settings')
                        : row == HomeRow.feed
                        ? const Text('Solids, when there are any, sit under it')
                        : null,
                    enabled: shown(row),
                    trailing: ReorderableDragStartListener(
                      index: i,
                      child: Semantics(
                        label: 'Move ${row.label}',
                        child: const Padding(
                          padding: EdgeInsets.all(8),
                          child: Icon(Icons.drag_handle),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static bool _same(List<HomeRow> a, List<HomeRow> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
