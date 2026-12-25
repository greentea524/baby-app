import 'dart:convert';

import 'package:baby_app/core/auth/auth_providers.dart';
import 'package:baby_app/core/format/unit_system.dart';
import 'package:baby_app/core/local_mode.dart';
import 'package:baby_app/core/theme/theme_mode_provider.dart';
import 'package:baby_app/data/local/local_cloud_migration.dart';
import 'package:baby_app/data/local/local_document_store.dart';
import 'package:baby_app/data/local/local_persistence.dart';
import 'package:baby_app/data/local/local_repositories.dart';
import 'package:baby_app/data/models/appointment.dart';
import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/models/care_stay.dart';
import 'package:baby_app/data/models/daily_check.dart';
import 'package:baby_app/data/models/diaper_event.dart';
import 'package:baby_app/data/models/feeding_event.dart';
import 'package:baby_app/data/models/fridge_bottle.dart';
import 'package:baby_app/data/models/growth_measurement.dart';
import 'package:baby_app/data/models/medication_event.dart';
import 'package:baby_app/data/models/notification_prefs.dart';
import 'package:baby_app/data/models/pumping_event.dart';
import 'package:baby_app/data/models/sleep_event.dart';
import 'package:baby_app/data/repositories/repository_providers.dart';
import 'package:baby_app/features/auth/login_screen.dart';
import 'package:baby_app/features/caregivers/caregivers_screen.dart';
import 'package:baby_app/features/export/csv_export.dart';
import 'package:baby_app/features/export/export_data.dart';
import 'package:baby_app/features/export/pdf_export.dart';
import 'package:baby_app/features/home/home_screen.dart';
import 'package:baby_app/features/settings/settings_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalDocumentStore persistence & local repositories (#85)', () {
    test(
      'persists babies, events, nested Timestamps, and prefs across reloads',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final store1 = LocalDocumentStore(
          SharedPreferencesLocalPersistence(prefs),
        );
        await store1.ensureLoaded();

        final babiesRepo = LocalBabiesRepository(store1, localCaregiverUid);
        final birth = DateTime(2026, 3, 15);
        final created = babiesRepo.addBaby(
          name: 'Milo',
          birthDate: birth,
          sex: BabySex.male,
          avatar: BabyAvatar.fox,
        );
        await created.written;
        await babiesRepo.updateChecklist(created.id, const [
          ChecklistItem(id: 'vitd', label: 'Vitamin D'),
        ]);

        final feedRepo = LocalFeedingRepository(
          store1,
          created.id,
          localCaregiverUid,
        );
        final t1 = DateTime(2026, 5, 10, 8, 30);
        final t2 = DateTime(2026, 5, 10, 11, 45);
        final f1Id = await feedRepo.add(
          FeedingEvent(
            id: '',
            type: FeedingType.bottle,
            startTime: t1,
            amountMl: 120,
            milk: MilkKind.expressed,
          ),
        );
        final addedNow = feedRepo.addNow(
          FeedingEvent(
            id: '',
            type: FeedingType.solids,
            startTime: t2,
            notes: 'Avocado',
          ),
        );
        await addedNow.written;

        // Update + delete + putBack (undo).
        await feedRepo.update(
          FeedingEvent(
            id: f1Id,
            type: FeedingType.bottle,
            startTime: t1,
            amountMl: 135,
            milk: MilkKind.expressed,
          ),
        );
        await feedRepo.delete(addedNow.id);
        await feedRepo.putBack(
          FeedingEvent(
            id: addedNow.id,
            type: FeedingType.solids,
            startTime: t2,
            notes: 'Avocado',
          ),
        );

        // Fridge split & combine exercise nested MilkPart timestamps + log.
        final fridgeRepo = LocalFridgeRepository(
          store1,
          created.id,
          localCaregiverUid,
        );
        final b1Id = await fridgeRepo.add(
          FridgeBottle(
            id: '',
            filledAt: DateTime(2026, 5, 10, 6, 0),
            amountMl: 150,
            kind: MilkKind.expressed,
          ),
        );
        final shelfBeforeSplit = await fridgeRepo.watchAll().first;
        await fridgeRepo.split(shelfBeforeSplit.single, 90);
        final shelfAfterSplit = await fridgeRepo.watchAll().first;
        expect(shelfAfterSplit.length, 2);
        expect(shelfAfterSplit.map((b) => b.amountMl).toList()..sort(), [
          60,
          90,
        ]);

        final sleepRepo = LocalSleepRepository(
          store1,
          created.id,
          localCaregiverUid,
        );
        final sleepId = await sleepRepo.add(
          SleepEvent(id: '', start: DateTime(2026, 5, 10, 9, 0)),
        );
        await sleepRepo.setEnd(sleepId, DateTime(2026, 5, 10, 10, 15));

        final staysRepo = LocalStaysRepository(
          store1,
          created.id,
          localCaregiverUid,
        );
        final stayId = await staysRepo.add(
          CareStay(
            id: '',
            droppedAt: DateTime(2026, 5, 10, 13, 0),
            carer: 'Grandma',
            autoFeed: true,
            intervalMinutes: 180,
            amountMl: 120,
            milk: MilkKind.expressed,
          ),
        );
        await staysRepo.setPickedUp(stayId, DateTime(2026, 5, 10, 17, 0));

        final prefsRepo = LocalNotificationPrefsRepository(
          store1,
          localCaregiverUid,
        );
        await prefsRepo.saveReminderCadence(
          intervalMinutes: 210,
          remindersOff: false,
        );
        await store1.flush();

        // Reload into a fresh store instance from the same SharedPreferences.
        final store2 = LocalDocumentStore(
          SharedPreferencesLocalPersistence(prefs),
        );
        await store2.ensureLoaded();

        final reloadedBabies = await LocalBabiesRepository(
          store2,
          localCaregiverUid,
        ).watchBabies().first;
        expect(reloadedBabies.length, 1);
        expect(reloadedBabies.single.name, 'Milo');
        expect(reloadedBabies.single.checklist.single.label, 'Vitamin D');
        expect(reloadedBabies.single.isOwner(localCaregiverUid), isTrue);

        final reloadedFeeds = await LocalFeedingRepository(
          store2,
          created.id,
          localCaregiverUid,
        ).watchRecent().first;
        expect(reloadedFeeds.length, 2);
        // Most recent first.
        expect(reloadedFeeds.first.notes, 'Avocado');
        expect(reloadedFeeds.last.amountMl, 135);

        final reloadedSleeps = await LocalSleepRepository(
          store2,
          created.id,
          localCaregiverUid,
        ).watchRecent().first;
        expect(reloadedSleeps.single.end, DateTime(2026, 5, 10, 10, 15));

        final reloadedStays = await LocalStaysRepository(
          store2,
          created.id,
          localCaregiverUid,
        ).watchRecent().first;
        expect(reloadedStays.single.pickedUpAt, DateTime(2026, 5, 10, 17, 0));

        final reloadedLog = await LocalFridgeRepository(
          store2,
          created.id,
          localCaregiverUid,
        ).watchLog().first;
        expect(reloadedLog.length, 2);
        expect(b1Id, isNotEmpty);

        final reloadedPrefs = await LocalNotificationPrefsRepository(
          store2,
          localCaregiverUid,
        ).watch().first;
        expect(reloadedPrefs.reminderIntervalMinutes, 210);

        // BabyData counts and deletes every local subcollection + baby.
        final babyData = LocalBabyData(store2);
        final counts = await babyData.countAll(created.id);
        expect(counts['feedings'], 2);
        expect(counts['bottles'], 2);
        expect(counts['sleeps'], 1);
        expect(counts['stays'], 1);

        await babyData.deleteAll(created.id);
        expect(store2.hasData, isFalse);
        expect(await babyData.countAll(created.id), isEmpty);

        store1.dispose();
        store2.dispose();
      },
    );

    test(
      'CSV and PDF export work identically from local repositories',
      () async {
        final store = LocalDocumentStore(MemoryLocalPersistence());
        await store.ensureLoaded();

        final babiesRepo = LocalBabiesRepository(store, localCaregiverUid);
        final added = babiesRepo.addBaby(
          name: 'Ada',
          birthDate: DateTime(2026, 1, 1),
        );
        await added.written;
        final baby = (await babiesRepo.watchBabies().first).single;

        final feedRepo = LocalFeedingRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final diaperRepo = LocalDiaperRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final growthRepo = LocalGrowthRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final pumpRepo = LocalPumpingRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final medRepo = LocalMedicationRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final sleepRepo = LocalSleepRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final checksRepo = LocalChecksRepository(
          store,
          baby.id,
          localCaregiverUid,
        );
        final apptRepo = LocalAppointmentsRepository(
          store,
          baby.id,
          localCaregiverUid,
        );

        final day = DateTime(2026, 5, 10);
        await feedRepo.add(
          FeedingEvent(
            id: '',
            type: FeedingType.bottle,
            startTime: DateTime(2026, 5, 10, 9, 0),
            amountMl: 120,
            milk: MilkKind.formula,
          ),
        );
        await diaperRepo.add(
          DiaperEvent(
            id: '',
            type: DiaperType.both,
            time: DateTime(2026, 5, 10, 9, 30),
          ),
        );
        await growthRepo.add(
          GrowthMeasurement(id: '', date: day, weightKg: 6.4, heightCm: 62.5),
        );
        await pumpRepo.add(
          PumpingEvent(
            id: '',
            time: DateTime(2026, 5, 10, 10, 0),
            amountMl: 95,
            durationMinutes: 15,
          ),
        );
        await medRepo.add(
          MedicationEvent(
            id: '',
            time: DateTime(2026, 5, 10, 10, 30),
            name: 'Vitamin D',
            dose: 1,
            unit: DoseUnit.drops,
          ),
        );
        await sleepRepo.add(
          SleepEvent(
            id: '',
            start: DateTime(2026, 5, 10, 11, 0),
            end: DateTime(2026, 5, 10, 12, 0),
          ),
        );
        await checksRepo.add(
          DailyCheck(
            id: '',
            itemId: 'tummy',
            time: DateTime(2026, 5, 10, 12, 30),
            label: 'Tummy time',
          ),
        );
        await apptRepo.add(
          Appointment(
            id: '',
            at: DateTime(2026, 5, 20, 14, 0),
            kind: AppointmentKind.checkup,
            title: '4-month visit',
          ),
        );

        final start = DateTime(2026, 5, 1);
        final end = DateTime(2026, 5, 12);
        final exportData = ExportData(
          baby: baby,
          start: start,
          end: end,
          feedings: await feedRepo.fetchRange(start, end),
          diapers: await diaperRepo.fetchRange(start, end),
          growth: await growthRepo.fetchAll(),
          pumps: await pumpRepo.fetchRange(start, end),
          meds: await medRepo.fetchRange(start, end),
          sleeps: await sleepRepo.fetchRange(start, end),
          units: UnitSystem.metric,
        );

        final csv = buildCsv(exportData);
        expect(csv, contains('120'));
        expect(csv, contains('Vitamin D'));
        expect(csv, contains('6.4'));

        final pdfBytes = await buildPdfReport(exportData);
        expect(utf8.decode(pdfBytes.sublist(0, 5)), '%PDF-');
        expect((await apptRepo.watchAll().first).single.title, '4-month visit');
        expect(
          (await checksRepo.watchForDay(day).first).single.itemId,
          'tummy',
        );

        store.dispose();
      },
    );
  });

  group('migrateLocalDataToCloud (#85)', () {
    test('preserves local data on error, deduplicates fridgeLog, and clears '
        'after full upload', () async {
      final store = LocalDocumentStore(MemoryLocalPersistence());
      await store.ensureLoaded();

      final babiesRepo = LocalBabiesRepository(store, localCaregiverUid);
      final added = babiesRepo.addBaby(
        name: 'Ada',
        birthDate: DateTime(2026, 2, 1),
      );
      await added.written;
      final feedRepo = LocalFeedingRepository(
        store,
        added.id,
        localCaregiverUid,
      );
      await feedRepo.add(
        FeedingEvent(
          id: '',
          type: FeedingType.breast,
          startTime: DateTime(2026, 5, 1, 7, 0),
          durationMinutes: 15,
        ),
      );
      final fridgeRepo = LocalFridgeRepository(
        store,
        added.id,
        localCaregiverUid,
      );
      await fridgeRepo.add(
        FridgeBottle(
          id: '',
          filledAt: DateTime(2026, 5, 1, 8, 0),
          amountMl: 110,
          kind: MilkKind.expressed,
        ),
      );
      await LocalNotificationPrefsRepository(
        store,
        localCaregiverUid,
      ).save(const NotificationPrefs(reminderIntervalMinutes: 240));

      final failingSink = _RecordingCloudSink(failOnCollection: 'feedings');
      await expectLater(
        migrateLocalDataToCloud(
          store: store,
          sink: failingSink,
          targetUid: 'cloud-uid-1',
          caregiverName: 'Parent',
        ),
        throwsStateError,
      );
      // Local store must remain untouched after a partial error.
      expect(store.hasData, isTrue);

      // Simulate retry where the fridgeLog entry was already written earlier.
      final existingLogId = store
          .getCollection('babies/${added.id}/fridgeLog')
          .single
          .id;
      final sink = _RecordingCloudSink(
        preExistingIds: {
          '${added.id}/fridgeLog': {existingLogId},
        },
      );
      final result = await migrateLocalDataToCloud(
        store: store,
        sink: sink,
        targetUid: 'cloud-uid-1',
        caregiverName: 'Parent',
      );

      expect(result.babiesMigrated, 1);
      expect(result.entriesMigrated, 2); // 1 feeding + 1 fridge bottle
      expect(result.firstBabyId, added.id);
      expect(store.hasData, isFalse);

      final uploadedBaby = sink.babies[added.id]!;
      expect(uploadedBaby['ownerUid'], 'cloud-uid-1');
      expect(uploadedBaby['memberUids'], ['cloud-uid-1']);
      expect(uploadedBaby['members'], {'cloud-uid-1': 'owner'});
      expect(uploadedBaby['memberNames'], {'cloud-uid-1': 'Parent'});

      final uploadedFeeds = sink.subcollections['${added.id}/feedings']!;
      expect(uploadedFeeds.length, 1);
      expect(uploadedFeeds.single.data['createdBy'], 'cloud-uid-1');
      expect(uploadedFeeds.single.data['createdAt'], isA<Timestamp>());
      expect(uploadedFeeds.single.data['updatedBy'], 'cloud-uid-1');

      // Already-existing fridgeLog entry was skipped cleanly.
      expect(sink.subcollections['${added.id}/fridgeLog'], isNull);

      expect(
        sink.notificationPrefs['cloud-uid-1']?['reminderIntervalMinutes'],
        240,
      );

      store.dispose();
    });
  });

  group('Local-only mode UI flows (#85)', () {
    testWidgets('LoginScreen enables local-only mode on tap', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sp = await SharedPreferences.getInstance();
      final store = LocalDocumentStore(MemoryLocalPersistence());
      addTearDown(store.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(sp),
            localDocumentStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(home: LoginScreen()),
        ),
      );

      final btn = find.byKey(const ValueKey('local-mode-button'));
      expect(btn, findsOneWidget);
      expect(find.text('Use on this device only (no account)'), findsOneWidget);

      await tester.tap(btn);
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(LoginScreen)),
      );
      expect(container.read(localModeProvider), isTrue);
      expect(sp.getBool('local_only_mode'), isTrue);
    });

    testWidgets('Home, Settings, and Caregivers adapt cleanly in local mode', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'local_only_mode': true});
      final sp = await SharedPreferences.getInstance();
      final store = LocalDocumentStore(MemoryLocalPersistence());
      await store.ensureLoaded();
      addTearDown(store.dispose);

      final added = LocalBabiesRepository(
        store,
        localCaregiverUid,
      ).addBaby(name: 'Ada', birthDate: DateTime(2026, 2, 1));
      await added.written;

      // Home renders local baby with zero Firestore access and no offline banner.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(sp),
            localDocumentStoreProvider.overrideWithValue(store),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ada'), findsOneWidget);
      expect(find.textContaining('Offline'), findsNothing);

      // Settings shows on-device storage status, cloud sync upgrade, and local delete.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(sp),
            localDocumentStoreProvider.overrideWithValue(store),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-local-mode')),
        300,
      );
      expect(find.byKey(const ValueKey('settings-local-mode')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-enable-cloud-sync')),
        300,
      );
      expect(
        find.byKey(const ValueKey('settings-enable-cloud-sync')),
        findsOneWidget,
      );
      expect(find.text('Sign out'), findsNothing);
      await tester.scrollUntilVisible(find.text('Delete local data'), 300);
      expect(find.text('Delete local data'), findsOneWidget);

      // Caregivers explains that sharing needs cloud sync.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(sp),
            localDocumentStoreProvider.overrideWithValue(store),
            authStateProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(home: CaregiversScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Caregiver sharing needs cloud sync'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('caregivers-enable-cloud-sync')),
        findsOneWidget,
      );
    });

    testWidgets('LocalMigrationBanner uploads local data when user signs in', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'local_only_mode': true});
      final sp = await SharedPreferences.getInstance();
      final store = LocalDocumentStore(MemoryLocalPersistence());
      await store.ensureLoaded();
      addTearDown(store.dispose);

      final added = LocalBabiesRepository(
        store,
        localCaregiverUid,
      ).addBaby(name: 'Ada', birthDate: DateTime(2026, 2, 1));
      await added.written;
      await LocalFeedingRepository(store, added.id, localCaregiverUid).add(
        FeedingEvent(
          id: '',
          type: FeedingType.bottle,
          startTime: DateTime(2026, 5, 1, 9, 0),
          amountMl: 100,
        ),
      );

      final sink = _RecordingCloudSink();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(sp),
            localDocumentStoreProvider.overrideWithValue(store),
            cloudMigrationSinkProvider.overrideWithValue(sink),
            mayStartHouseholdProvider.overrideWith((ref) async => true),
            authStateProvider.overrideWith(
              (ref) => Stream.value(_FakeSignedInUser()),
            ),
            babiesStreamProvider.overrideWith((ref) => Stream.value(const [])),
            incomingInvitesProvider.overrideWith(
              (ref) => Stream.value(const []),
            ),
            recentStaysProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('local-migration-banner')),
        findsOneWidget,
      );
      expect(find.textContaining('1 baby and 1 entry'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('migrate-local-to-cloud')));
      await tester.pumpAndSettle();

      expect(sink.babies.containsKey(added.id), isTrue);
      expect(sink.subcollections['${added.id}/feedings']?.length, 1);
      expect(store.hasData, isFalse);
      expect(
        find.byKey(const ValueKey('local-migration-banner')),
        findsNothing,
      );
      expect(
        find.text('Moved 1 baby and 1 entry to cloud sync.'),
        findsOneWidget,
      );
    });
  });
}

class _RecordingCloudSink implements CloudMigrationSink {
  _RecordingCloudSink({
    this.failOnCollection,
    Map<String, Set<String>>? preExistingIds,
  }) : _preExistingIds = preExistingIds ?? const {};

  final String? failOnCollection;
  final Map<String, Set<String>> _preExistingIds;

  final Map<String, Map<String, dynamic>> babies = {};
  final Map<String, List<({String id, Map<String, dynamic> data})>>
  subcollections = {};
  final Map<String, Map<String, dynamic>> notificationPrefs = {};

  @override
  Future<void> writeBaby(String babyId, Map<String, dynamic> data) async {
    babies[babyId] = data;
  }

  @override
  Future<Set<String>> existingDocIds(String babyId, String collection) async =>
      _preExistingIds['$babyId/$collection'] ?? const {};

  @override
  Future<void> writeSubcollectionDocs(
    String babyId,
    String collection,
    List<({String id, Map<String, dynamic> data})> docs,
  ) async {
    if (collection == failOnCollection) {
      throw StateError('Simulated network error on $collection');
    }
    subcollections.putIfAbsent('$babyId/$collection', () => []).addAll(docs);
  }

  @override
  Future<void> writeNotificationPrefs(
    String uid,
    Map<String, dynamic> data,
  ) async {
    notificationPrefs[uid] = data;
  }
}

class _FakeSignedInUser implements User {
  @override
  String get uid => 'signed-in-uid';

  @override
  String? get displayName => 'Alex';

  @override
  String? get email => 'alex@example.com';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
