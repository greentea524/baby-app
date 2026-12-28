import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/unit_system.dart';
import '../../core/format/volume_format.dart';
import '../../data/models/feeding_event.dart';
import '../../data/models/fridge_bottle.dart';
import '../../data/models/fridge_log_entry.dart';
import '../../data/repositories/fridge_repository.dart';
import '../../data/repositories/repository_providers.dart';
import '../common/save_and_close.dart';
import '../feeding/feeding_format.dart';
import '../feeding/feeding_quick_log.dart';
import '../home/home_prefs.dart';

/// Logs a finished bottle as a feed, and takes it off the shelf.
///
/// Opens the bottle form with this bottle in it rather than removing it on
/// the spot: a bottle out of the fridge is a feed, and removing it without
/// logging one meant logging it again by hand from Home. The bottle leaves
/// the shelf when the feed is saved, and stays if the sheet is closed — so
/// a mistaken press costs nothing. A bottle poured away rather than fed
/// is removed from its own sheet, under the card.
///
/// The removal is not through `saveAndClose`, which is the feed sheet's to
/// call. Otherwise the same shape: started at once, the shelf updates from the
/// local cache, and only a failure says anything, on this screen, which is
/// still underneath when the sheet has gone.
void finishBottle(
  BuildContext context,
  WidgetRef ref,
  FridgeBottle bottle,
  DateTime now,
) {
  final shelf = _shelfMoves(context, ref, bottle);
  final when = FeedingFormat.clockStamp(context, bottle.filledAt, now: now);
  final notes = bottle.notes?.trim() ?? '';

  showFeedingQuickLog(
    context,
    draft: BottleDraft(
      amountMl: bottle.amountMl,
      source:
          'From the fridge, ${bottle.kind.filledLabel.toLowerCase()} $when. '
          'Saving takes it off the shelf.',
      notes: notes.isEmpty ? null : notes,
      milk: bottle.kind,
      onSaved: shelf.takeOff,
      onUndo: shelf.putBack,
    ),
  );
}

/// Taking [bottle] off the shelf as fed, and putting it back, each reporting
/// its own failure on this screen. Looked up now, as whatever was pressed may
/// be gone by the time either is called.
({VoidCallback takeOff, VoidCallback putBack}) _shelfMoves(
  BuildContext context,
  WidgetRef ref,
  FridgeBottle bottle, {
  VoidCallback? onStillThere,
}) {
  final repo = ref.read(fridgeRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  void start(Future<void> Function(FridgeRepository repo) write, String no) {
    if (repo == null) return;
    unawaited(
      Future.sync(() => write(repo)).catchError((Object e) {
        onStillThere?.call();
        messenger.showSnackBar(SnackBar(content: Text('$no: $e')));
      }),
    );
  }

  return (
    takeOff: () => start(
      (repo) => repo.finish(bottle),
      'The feed is logged, but the bottle could not be taken off the shelf',
    ),
    putBack: () => start(
      (repo) => repo.restore(
        FridgeLogEntry.of(FridgeAction.fed, bottle, at: DateTime.now()),
      ),
      'Could not put the bottle back in the fridge',
    ),
  );
}

/// Feeds [bottle], the one up next, on the spot: logged as a feed of all of
/// it, now, and off the shelf, with Undo to take both back.
///
/// Exactly what [finishBottle] saves when nothing in its form is changed. It
/// used to open that form, which asked for a second tap to agree with what
/// the button already said. A bottle that was not all drunk is corrected in
/// the Timeline, or finished from the shelf, where the form still opens.
void feedUpNext(BuildContext context, WidgetRef ref, FridgeBottle bottle) {
  final feeds = ref.read(feedingRepositoryProvider);
  if (feeds == null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('No baby selected.')));
    return;
  }
  // The button is there until the shelf has caught up, a moment later. A
  // second tap in that moment is on the very same bottle, and not a second
  // feed of it. One put back since is read from the shelf afresh.
  final last = ref.read(_lastFedProvider);
  if (identical(last.bottle, bottle)) return;
  void forget() => last.bottle = null;

  final shelf = _shelfMoves(context, ref, bottle, onStillThere: forget);
  final notes = bottle.notes?.trim() ?? '';
  addWithUndo(
    context,
    write: () {
      final added = feeds.addNow(
        FeedingEvent(
          id: '',
          type: FeedingType.bottle,
          startTime: DateTime.now(),
          amountMl: bottle.amountMl,
          notes: notes.isEmpty ? null : notes,
          milk: bottle.kind,
        ),
      );
      last.bottle = bottle;
      shelf.takeOff();
      return added;
    },
    undo: (id) {
      forget();
      shelf.putBack();
      return feeds.delete(id);
    },
    // The amount, as no form has shown it.
    saved: 'Fed ${formatVolume(bottle.amountMl, ref.read(unitSystemProvider))}',
    failure: 'Could not save the feed',
    undoFailure: 'Could not take the feed back',
  );
}

/// The bottle last fed by [feedUpNext], so that a double tap feeds it once.
final _lastFedProvider = Provider<_LastFed>((ref) => _LastFed());

class _LastFed {
  FridgeBottle? bottle;
}

/// "Finished · 90 ml": the bottle up next, fed, in one tap from
/// wherever the feed is being given, which is Home; the nursery has its own.
/// See [feedUpNext]. Nothing while none is up next, or with the fridge
/// switched off.
class UpNextButton extends ConsumerWidget {
  const UpNextButton({super.key, this.short = false});

  /// "Fed 90 ml" instead, for a card half a phone wide: the longer words were
  /// cut off there, and the amount with them.
  final bool short;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(showFridgeProvider)) return const SizedBox.shrink();
    final next = upNext(ref.watch(fridgeShelfProvider));
    if (next == null) return const SizedBox.shrink();
    final units = ref.watch(unitSystemProvider);
    final amount = formatVolume(next.amountMl, UnitSystem.metric);
    final inFull = formatVolume(next.amountMl, units);
    // Short enough to stand beside the bottles, where a bar marks the one it
    // is about: millilitres only, as the row's headline has them. What the
    // bar and the short amount leave out is said in full to a screen reader.
    //
    // Filled in the app's colour and only as wide as its words: in the
    // countdowns' pale tint and at their full width, as it was, it read as
    // one more of them and not as something to press.
    return FilledButton.icon(
      key: const ValueKey('up-next-finished'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      onPressed: () => feedUpNext(context, ref, next),
      icon: const Icon(Icons.check, size: 18),
      label: Text(
        short ? 'Fed $amount' : 'Finished · $amount',
        semanticsLabel: short
            ? 'Fed $inFull · up next'
            : 'Finished up next · $inFull',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
