import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/theme_mode_provider.dart';
import '../fridge/fridge_order.dart';

/// What Home's activity list covers.
///
/// Two different questions, and the list can only answer one at a time.
/// "What has been happening" wants the last few entries whenever they were;
/// "how has today gone" wants today's record, complete, with yesterday's
/// late-evening feeds kept out of it.
enum HomeActivityScope {
  /// The most recent entries, whatever day they fall on.
  recent('Recent', 'The last few entries, whenever they were'),

  /// Today's entries only, from midnight.
  today('Today', "Today's entries only, from midnight");

  const HomeActivityScope(this.label, this.description);

  final String label;
  final String description;

  static HomeActivityScope fromName(String? name) =>
      values.asNameMap()[name] ?? HomeActivityScope.recent;
}

const _activityScopeKey = 'home_activity_scope';

/// Persisted, unlike the activity *filter* next to it.
///
/// The filter is deliberately in-memory, because a kind filter still applied
/// days later reads as missing data. This does not have that problem: both
/// options are labelled on screen, and "Today" showing only today is what it
/// says it does.
final homeActivityScopeProvider =
    NotifierProvider<HomeActivityScopeNotifier, HomeActivityScope>(
      HomeActivityScopeNotifier.new,
    );

class HomeActivityScopeNotifier extends Notifier<HomeActivityScope> {
  @override
  HomeActivityScope build() => HomeActivityScope.fromName(
    ref.read(sharedPreferencesProvider).getString(_activityScopeKey),
  );

  Future<void> setScope(HomeActivityScope scope) async {
    state = scope;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_activityScopeKey, scope.name);
  }
}

const _bottleShortcutKey = 'feed_button_bottle';

/// Whether Home's feed button opens the bottle form instead of asking which
/// kind of feed it is.
///
/// On by default. A household that mostly gives bottles was paying a tap
/// every single feed to answer a question with the same answer.
///
/// Straight to the form, the way nursery mode has always done it — no way
/// back to the chooser from inside. That does mean solids and breastfeeding
/// are only reachable with this switched off, which is why the setting says
/// so rather than leaving it to be discovered.
final bottleShortcutProvider = NotifierProvider<BottleShortcutNotifier, bool>(
  BottleShortcutNotifier.new,
);

class BottleShortcutNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(sharedPreferencesProvider).getBool(_bottleShortcutKey) ?? true;

  Future<void> set(bool value) async {
    state = value;
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_bottleShortcutKey, value);
  }
}

const _showPumpingKey = 'show_pumping_action';

/// Whether Home has a pump row, whose icon logs a session (KAN-181).
///
/// On by default, because that icon is the only way to *create* a pump
/// entry — the activity list can edit existing sessions but not start new
/// ones. Defaulting it off would silently make pump logging unreachable, so
/// hiding it is a deliberate choice the caregiver makes rather than one they
/// discover the hard way.
final showPumpingActionProvider =
    NotifierProvider<ShowPumpingActionNotifier, bool>(
      ShowPumpingActionNotifier.new,
    );

class ShowPumpingActionNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(sharedPreferencesProvider).getBool(_showPumpingKey) ?? true;

  Future<void> set(bool value) async {
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_showPumpingKey, value);
  }
}

const _showSleepKey = 'show_sleep';

/// Whether Home has a sleep row, with its one-tap start and stop.
///
/// On by default, for the same reason as pumping: the row is the way a
/// sleep gets started at all. Off hides the row and the activity filter,
/// and leaves every sleep already logged where it is.
final showSleepProvider = NotifierProvider<ShowSleepNotifier, bool>(
  ShowSleepNotifier.new,
);

class ShowSleepNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(sharedPreferencesProvider).getBool(_showSleepKey) ?? true;

  Future<void> set(bool value) async {
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_showSleepKey, value);
  }
}

/// A switch kept in this device's preferences, defaulting to [initial].
class _PrefSwitch extends Notifier<bool> {
  _PrefSwitch(this._key, this._initial);

  final String _key;
  final bool _initial;

  @override
  bool build() => ref.read(sharedPreferencesProvider).getBool(_key) ?? _initial;

  Future<void> set(bool value) async {
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_key, value);
  }
}

/// Whether the sleep row says when the next sleep is likely due, from the
/// usual wake window for the baby's age.
///
/// On by default: it is a line on a row that is already there, and it says
/// nothing until the baby has woken from a logged sleep.
final showWakeWindowProvider = NotifierProvider<_PrefSwitch, bool>(
  () => _PrefSwitch('show_wake_window', true),
);

/// Whether a feed that comes due while the baby is asleep waits for them to
/// wake: amber on Home and in nursery mode rather than red, worded as
/// "when they wake".
///
/// Off by default. Whether to wake a baby for a feed is a question for the
/// family and whoever advises them, and for a newborn the answer is often
/// yes, so nothing quietens a reminder until someone asks it to. A timer
/// that looks forgotten is never held (`SleepFormat.looksForgotten`).
final holdFeedWhileAsleepProvider = NotifierProvider<_PrefSwitch, bool>(
  () => _PrefSwitch('hold_feed_while_asleep', false),
);

/// Whether Home shows the drop-off button in the app bar (#53).
///
/// On by default so families using sitters or daycare see it at a glance;
/// households that never use drop-off can switch it off to declutter Home's
/// app bar. Existing stays and banners are unaffected.
final showDropOffProvider = NotifierProvider<_PrefSwitch, bool>(
  () => _PrefSwitch('show_drop_off', true),
);

const _showFridgeKey = 'show_fridge';

/// Whether the app offers the fridge at all: the shelf of bottles, the way
/// to it from the pump rows, fridge bottles among a feed's suggested
/// amounts, and the pump sheet's "Add to the fridge".
///
/// On by default, since it is how anyone finds out the fridge exists. Off
/// hides it without touching it: bottles already on the shelf are kept, and
/// are all there again when it is turned back on. Per device, like the other
/// switches here.
final showFridgeProvider = NotifierProvider<ShowFridgeNotifier, bool>(
  ShowFridgeNotifier.new,
);

class ShowFridgeNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.read(sharedPreferencesProvider).getBool(_showFridgeKey) ?? true;

  Future<void> set(bool value) async {
    state = value;
    await ref.read(sharedPreferencesProvider).setBool(_showFridgeKey, value);
  }
}

const _bottleSmallKey = 'bottle_small_ml';
const _bottleLargeKey = 'bottle_large_ml';

/// The household's two bottle sizes (see [BottleSizes]): how full each
/// bottle in the fridge is drawn, and what a top-up fills it to. Per device,
/// like the fridge's other settings.
final bottleSizesProvider = NotifierProvider<BottleSizesNotifier, BottleSizes>(
  BottleSizesNotifier.new,
);

class BottleSizesNotifier extends Notifier<BottleSizes> {
  @override
  BottleSizes build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final small = prefs.getDouble(_bottleSmallKey);
    final large = prefs.getDouble(_bottleLargeKey);
    if (small == null || large == null || small <= 0 || large <= small) {
      return defaultBottleSizes;
    }
    return (smallMl: small, largeMl: large);
  }

  /// Saves [small] and [large], in millilitres. Refused unless the large is
  /// bigger than the small: a pair the other way round would draw every
  /// bottle as the wrong one.
  Future<bool> set({required double small, required double large}) async {
    if (small <= 0 || large <= small) return false;
    state = (smallMl: small, largeMl: large);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setDouble(_bottleSmallKey, small);
    await prefs.setDouble(_bottleLargeKey, large);
    return true;
  }
}

const _homeStyleKey = 'home_style';

/// How Home lays out its feed, diaper, pump, fridge and sleep readings.
///
/// The same readings either way, from the same rows: only the drawing
/// differs, so the two cannot drift apart.
enum HomeStyle {
  /// One card, a row each: the original Home.
  list('List', 'One card, a row for each'),

  /// A card for each, two to a line.
  tiles('Tiles', 'A card for each, two to a line');

  const HomeStyle(this.label, this.description);

  final String label;
  final String description;
}

/// Per device, like the display mode: a phone and a nursery iPad can want
/// different Homes.
final homeStyleProvider = NotifierProvider<HomeStyleNotifier, HomeStyle>(
  HomeStyleNotifier.new,
);

class HomeStyleNotifier extends Notifier<HomeStyle> {
  @override
  HomeStyle build() =>
      HomeStyle.values.asNameMap()[ref
          .read(sharedPreferencesProvider)
          .getString(_homeStyleKey)] ??
      HomeStyle.list;

  Future<void> set(HomeStyle style) async {
    state = style;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_homeStyleKey, style.name);
  }
}

const _displayModeKey = 'display_mode';

/// Whether the app is being held or propped up (#29).
///
/// An iPad on a nursery shelf is read from across the room and tapped while
/// holding a baby; a phone is held at arm's length and read closely. Those
/// want different amounts on screen, and no default can tell which one a
/// device is — which is exactly what a preference is for.
///
/// Per-device on purpose, and here that is right: the iPad wants nursery mode
/// and the phone does not. The feed interval was the opposite case and had to
/// follow the account instead (#27).
enum DisplayMode {
  /// The whole app: five tabs, lists, charts.
  normal('Normal', 'The full app'),

  /// Last fed, last changed, and three big buttons. Nothing else.
  nursery('Nursery', 'Big text and three buttons, for a propped-up tablet');

  const DisplayMode(this.label, this.description);

  final String label;
  final String description;

  static DisplayMode fromName(String? name) =>
      values.asNameMap()[name] ?? DisplayMode.normal;
}

final displayModeProvider = NotifierProvider<DisplayModeNotifier, DisplayMode>(
  DisplayModeNotifier.new,
);

class DisplayModeNotifier extends Notifier<DisplayMode> {
  @override
  DisplayMode build() => DisplayMode.fromName(
    ref.read(sharedPreferencesProvider).getString(_displayModeKey),
  );

  Future<void> setMode(DisplayMode mode) async {
    state = mode;
    await ref
        .read(sharedPreferencesProvider)
        .setString(_displayModeKey, mode.name);
  }
}

/// The rows of Home's status card, each one that can be moved.
///
/// Solids is not here: when it shows, it follows the feed row wherever that
/// goes, since the two are one question (what did they eat).
enum HomeRow {
  feed('Feed', Icons.local_drink_outlined),
  diaper('Diaper', Icons.baby_changing_station),
  pump('Pump', Icons.opacity),
  fridge('Fridge', Icons.kitchen_outlined),
  sleep('Sleep', Icons.bedtime_outlined);

  const HomeRow(this.label, this.icon);

  final String label;
  final IconData icon;
}

const _homeRowOrderKey = 'home_row_order';

/// The order of the rows on Home's status card, top to bottom.
///
/// Every row is always in the list, shown or not: hiding pumping and later
/// bringing it back puts it where it was, not at the bottom.
///
/// Sleep comes last by default. It is the newest row, and it is the one row
/// that is often fine to leave alone for hours, where the feed and diaper
/// rows above it are the ones checked at every visit.
final homeRowOrderProvider =
    NotifierProvider<HomeRowOrderNotifier, List<HomeRow>>(
      HomeRowOrderNotifier.new,
    );

class HomeRowOrderNotifier extends Notifier<List<HomeRow>> {
  static const defaultOrder = HomeRow.values;

  @override
  List<HomeRow> build() {
    final stored = ref
        .read(sharedPreferencesProvider)
        .getStringList(_homeRowOrderKey);
    return normalize(stored);
  }

  /// [names] as an order of rows: names it does not know are dropped, and any
  /// row missing from it — one added in a later version — goes where the
  /// default order has it, after the row it follows there.
  static List<HomeRow> normalize(List<String>? names) {
    if (names == null) return List.unmodifiable(defaultOrder);
    final byName = HomeRow.values.asNameMap();
    final order = <HomeRow>[];
    for (final n in names) {
      final row = byName[n];
      if (row != null && !order.contains(row)) order.add(row);
    }
    for (final row in defaultOrder) {
      if (order.contains(row)) continue;
      final i = defaultOrder.indexOf(row);
      final before = i == 0 ? null : defaultOrder[i - 1];
      order.insert(before == null ? 0 : order.indexOf(before) + 1, row);
    }
    return List.unmodifiable(order);
  }

  Future<void> set(List<HomeRow> order) async {
    state = normalize([for (final r in order) r.name]);
    await ref.read(sharedPreferencesProvider).setStringList(_homeRowOrderKey, [
      for (final r in state) r.name,
    ]);
  }

  /// Moves the row at [from] to [to], [to] counted with it already lifted
  /// out, as [ReorderableListView.onReorderItem] reports it.
  Future<void> move(int from, int to) async {
    final order = [...state];
    final row = order.removeAt(from);
    order.insert(to.clamp(0, order.length), row);
    await set(order);
  }

  Future<void> reset() async {
    state = List.unmodifiable(defaultOrder);
    await ref.read(sharedPreferencesProvider).remove(_homeRowOrderKey);
  }
}
