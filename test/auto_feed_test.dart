import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/milk_kind.dart';
import 'package:baby_app/features/away/auto_feed.dart';

/// When the app logs a feed by itself while the baby is in someone else's
/// care.
void main() {
  final drop = DateTime(2026, 11, 26, 8, 0);
  DateTime at(int h, [int m = 0]) => DateTime(2026, 11, 26, h, m);

  CareStay stay({
    DateTime? pickedUp,
    DateTime? autoUntil,
    bool auto = true,
    int interval = 180,
  }) => CareStay(
    id: 's1',
    droppedAt: drop,
    pickedUpAt: pickedUp,
    carer: 'Grandparents',
    autoFeed: auto,
    amountMl: 120,
    milk: MilkKind.expressed,
    intervalMinutes: interval,
    autoUntil: autoUntil,
  );

  test('one each interval after the last feed, up to now', () {
    // Fed at 7, dropped off at 8: due at 10, 1 and 4.
    expect(autoFeedTimes(stay: stay(), lastFeed: at(7), until: at(17)), [
      at(10),
      at(13),
      at(16),
    ]);
  });

  test('nothing before the first is due', () {
    expect(
      autoFeedTimes(stay: stay(), lastFeed: at(7), until: at(9, 59)),
      isEmpty,
    );
  });

  test('a feed logged by hand while away moves the next one', () {
    // Grandma texted that she fed at 10:30.
    expect(autoFeedTimes(stay: stay(), lastFeed: at(10, 30), until: at(14)), [
      at(13, 30),
    ]);
  });

  test('a baby overdue at drop-off has the first at drop-off', () {
    expect(autoFeedTimes(stay: stay(), lastFeed: at(3), until: at(9)), [drop]);
  });

  test('none after pick-up', () {
    expect(
      autoFeedTimes(
        stay: stay(pickedUp: at(12)),
        lastFeed: at(7),
        until: at(20),
      ),
      [at(10)],
    );
  });

  test('a feed deleted by hand is not put back', () {
    // The 10 o'clock one was logged, then deleted: the last feed is 7 again,
    // but the stay has already got as far as 10.
    expect(
      autoFeedTimes(
        stay: stay(autoUntil: at(10)),
        lastFeed: at(7),
        until: at(14),
      ),
      [at(13)],
    );
  });

  test('nothing when automatic feeds are off', () {
    expect(
      autoFeedTimes(stay: stay(auto: false), lastFeed: at(7), until: at(20)),
      isEmpty,
    );
  });

  test('a stay left open for days fills in a bounded amount at a time', () {
    final times = autoFeedTimes(
      stay: stay(interval: 60),
      lastFeed: at(7),
      until: drop.add(const Duration(days: 7)),
    );
    expect(times, hasLength(autoFeedCap));
  });

  test(
    'each is a bottle of the amount and milk chosen, marked as automatic',
    () {
      final feed = autoFeedAt(stay(), at(10));
      expect(feed.type, FeedingType.bottle);
      expect(feed.amountMl, 120);
      expect(feed.milk, MilkKind.expressed);
      expect(feed.notes, 'Auto-logged · with Grandparents');
      expect(feed.drivesFeedClock, isTrue);
      expect(isAutoFeed(feed), isTrue);
      // The same id on every device, so two filling it in write one feed.
      expect(feed.id, autoFeedId(stay(), at(10)));
      expect(
        isAutoFeed(
          FeedingEvent(id: 'abc', type: FeedingType.bottle, startTime: at(9)),
        ),
        isFalse,
      );
    },
  );

  group('a feed logged late moves the automatic ones', () {
    FeedingEvent hand(DateTime t, {bool snack = false}) => FeedingEvent(
      id: 'h${t.hour}${t.minute}',
      type: FeedingType.bottle,
      startTime: t,
      amountMl: 120,
      isSnack: snack,
    );
    FeedingEvent auto(DateTime t) => autoFeedAt(stay(), t);

    test('the 7:00 feed logged after an 8:00 drop-off removes the feed '
        'logged at the door', () {
      // The app knew only of a 3:00 feed, so logged one at drop-off.
      final feeds = [auto(drop), hand(at(7)), hand(at(3))];
      expect(supersededAutoFeeds(feeds, stay()), [autoFeedId(stay(), drop)]);
      // With it gone, the next is planned from 7:00: 10:00, not 11:00.
      expect(
        autoFeedTimes(
          stay: stay(autoUntil: drop),
          lastFeed: at(7),
          until: at(10, 30),
        ),
        [at(10)],
      );
    });

    test('Grandma feeding at 10:30 removes an automatic 10:45', () {
      final feeds = [auto(at(10, 45)), hand(at(10, 30))];
      expect(supersededAutoFeeds(feeds, stay()), hasLength(1));
    });

    test('but not automatic feeds before it, or a full interval after', () {
      final feeds = [auto(at(13)), hand(at(10)), auto(at(9))];
      expect(supersededAutoFeeds(feeds, stay()), isEmpty);
    });

    test('a top-up moves nothing', () {
      final feeds = [auto(drop), hand(at(7, 30), snack: true)];
      expect(supersededAutoFeeds(feeds, stay()), isEmpty);
    });

    test('automatic feeds a full interval apart all stay', () {
      expect(supersededAutoFeeds([auto(at(11)), auto(drop)], stay()), isEmpty);
    });

    test('one planned from a feed since removed goes (the 10:16 after '
        '9:29)', () {
      // 2h30 interval. 6:59 by hand; 9:29 planned from it; 10:16 planned
      // by a device that still had a 7:46 feed at the door.
      final s = stay(interval: 150);
      FeedingEvent a(DateTime t) => autoFeedAt(s, t);
      final feeds = [a(at(10, 16)), a(at(9, 29)), hand(at(6, 59))];
      expect(supersededAutoFeeds(feeds, s), [autoFeedId(s, at(10, 16))]);
    });

    test('a feed that goes is not counted against the next', () {
      // 7:00 by hand; 8:00 is too soon and goes; 10:00 is a full interval
      // after 7:00, so it stays even though it is two hours after 8:00.
      final feeds = [auto(at(10)), auto(at(8)), hand(at(7))];
      expect(supersededAutoFeeds(feeds, stay()), [autoFeedId(stay(), at(8))]);
    });

    test('feeds logged by hand are never removed', () {
      final feeds = [hand(at(9)), auto(at(8, 30)), hand(at(8))];
      expect(supersededAutoFeeds(feeds, stay()), [
        autoFeedId(stay(), at(8, 30)),
      ]);
    });
  });

  group('the first automatic feed, as the drop-off sheet says it', () {
    test('an interval after the last feed', () {
      expect(firstAutoFeed(stay(), at(7)), at(10));
    });
    test('at drop-off when the last feed is too long ago', () {
      expect(firstAutoFeed(stay(), at(3)), drop);
    });
    test('an interval after drop-off with no feed at all', () {
      expect(firstAutoFeed(stay(), null), at(11));
    });
  });
}
