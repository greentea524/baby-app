import 'package:material_ui/material_ui.dart';

/// Snapshot sync metadata shared across Home and Fridge (#58): whether data
/// came only from the local cache (`fromCache`) and whether local writes have
/// not yet been acknowledged by the server (`pending`).
typedef SyncStatus = ({bool fromCache, bool pending});

/// Combines multiple stream sync statuses into one summary. Returns null when
/// no stream has reported status yet.
SyncStatus? combineSyncStatuses(Iterable<SyncStatus?> statuses) {
  var hasAny = false;
  var fromCache = false;
  var pending = false;
  for (final s in statuses) {
    if (s == null) continue;
    hasAny = true;
    fromCache = fromCache || s.fromCache;
    pending = pending || s.pending;
  }
  return hasAny ? (fromCache: fromCache, pending: pending) : null;
}

/// Subtle, calm indicator shown only when offline or waiting on unsent writes
/// (#58), and zero height otherwise.
class SyncNotice extends StatelessWidget {
  const SyncNotice({
    super.key,
    required this.sync,
    required this.pendingText,
    required this.offlineText,
    this.padding = const EdgeInsets.only(top: 2),
    this.style,
  });

  final SyncStatus? sync;
  final String pendingText;
  final String offlineText;
  final EdgeInsetsGeometry padding;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final status = sync;
    if (status == null) return const SizedBox.shrink();
    final (icon, text) = switch (status) {
      (pending: true, fromCache: _) => (
        Icons.cloud_upload_outlined,
        pendingText,
      ),
      (pending: false, fromCache: true) => (
        Icons.cloud_off_outlined,
        offlineText,
      ),
      _ => (null, null),
    };
    if (icon == null || text == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style:
                  style ??
                  theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
