import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/core/storage/shared_prefs.dart';
import 'package:my_app/core/storage/sqlite_db.dart';
import 'package:my_app/features/weight_track/data/weight_data.dart';
import 'package:my_app/features/weight_track/presentation/weight_track_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _openInMemoryDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: SqliteDb.createSchema,
        singleInstance: false,
      ),
    );

/// Pure in-memory fake for widget tests (avoids sqflite FFI isolate stalls in FakeAsync).
class FakeBodyWeightRepository implements BodyWeightRepository {
  final List<BodyWeightEntry> _entries = [];
  int _nextId = 1;

  @override
  Future<BodyWeightEntry> log(double weight, DateTime date) async {
    final dateStr = formatWeightDateOnly(date);
    final existing = await getForDate(date);
    if (existing != null) {
      throw WeightAlreadyLoggedException(dateStr);
    }
    final entry = BodyWeightEntry(
      id: _nextId++,
      weight: weight,
      date: DateTime.parse(dateStr),
    );
    _entries.add(entry);
    return entry;
  }

  @override
  Future<BodyWeightEntry?> getForDate(DateTime date) async {
    final dateStr = formatWeightDateOnly(date);
    for (final e in _entries) {
      if (formatWeightDateOnly(e.date) == dateStr) return e;
    }
    return null;
  }

  @override
  Future<BodyWeightEntry?> deleteForDate(DateTime date) async {
    final dateStr = formatWeightDateOnly(date);
    final idx = _entries.indexWhere((e) => formatWeightDateOnly(e.date) == dateStr);
    if (idx == -1) return null;
    return _entries.removeAt(idx);
  }

  @override
  Future<List<BodyWeightEntry>> getAll() async {
    final sorted = List<BodyWeightEntry>.from(_entries)
      ..sort((a, b) => a.date.compareTo(b.date));
    return sorted;
  }

  @override
  Future<BodyWeightEntry?> getLatest() async {
    final all = await getAll();
    return all.isEmpty ? null : all.last;
  }

  @override
  Future<void> delete(int id) async {
    _entries.removeWhere((e) => e.id == id);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('SQLite BodyWeightRepository and WeightTrackController', () {
    late Database db;
    late BodyWeightRepository repo;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPrefsLogic.init();
      prefs = SharedPrefsLogic.instance;
      db = await _openInMemoryDb();
      repo = BodyWeightRepository(dbProvider: () async => db);
    });

    tearDown(() async {
      await db.close();
    });

    test('allows one log per calendar date and disallows duplicate same-day logs', () async {
      final morning = DateTime(2026, 11, 30, 7, 30);
      final evening = DateTime(2026, 11, 30, 21, 15);

      final created = await repo.log(180.5, morning);
      expect(created.weight, 180.5);
      expect(created.date, DateTime(2026, 11, 30));

      await expectLater(
        repo.log(181.2, evening),
        throwsA(isA<WeightAlreadyLoggedException>()),
      );

      final all = await repo.getAll();
      expect(all, hasLength(1));
      expect(all.single.weight, 180.5);
    });

    test('allows logging on different calendar dates and deletes only targeted date', () async {
      await repo.log(182.0, DateTime(2026, 11, 29));
      await repo.log(180.5, DateTime(2026, 11, 30));

      final deleted = await repo.deleteForDate(DateTime(2026, 11, 30));
      expect(deleted?.weight, 180.5);

      expect(await repo.deleteForDate(DateTime(2026, 11, 30)), isNull);

      final remaining = await repo.getAll();
      expect(remaining, hasLength(1));
      expect(remaining.single.weight, 182.0);

      // Re-logging on the undone date is allowed again.
      await repo.log(179.8, DateTime(2026, 11, 30));
      final updated = await repo.getForDate(DateTime(2026, 11, 30));
      expect(updated?.weight, 179.8);
    });

    ProviderContainer makeContainer(DateTime Function() clock) {
      return ProviderContainer(
        overrides: [
          bodyWeightRepoProvider.overrideWithValue(repo),
          weightClockProvider.overrideWithValue(clock),
          weightRedoStoreProvider.overrideWithValue(PrefsWeightRedoStore(prefs: prefs)),
        ],
      );
    }

    test('supports log -> disallow same-day -> undo -> redo cycle', () async {
      final now = DateTime(2026, 11, 30, 8, 0);
      final container = makeContainer(() => now);
      addTearDown(container.dispose);

      final controller = container.read(weightTrackControllerProvider);

      await controller.logToday(180.5);
      expect((await container.read(bodyWeightEntriesProvider.future)).single.weight, 180.5);
      expect(container.read(weightRedoProvider), isNull);

      await expectLater(
        controller.logToday(181.0),
        throwsA(isA<WeightAlreadyLoggedException>()),
      );

      final undone = await controller.undoToday();
      expect(undone?.weight, 180.5);
      expect(await container.read(bodyWeightEntriesProvider.future), isEmpty);
      expect(container.read(weightRedoProvider)?.weight, 180.5);

      // Repeated undo returns null without wiping the redo candidate.
      expect(await controller.undoToday(), isNull);
      expect(container.read(weightRedoProvider)?.weight, 180.5);

      final redone = await controller.redoToday();
      expect(redone?.weight, 180.5);
      expect((await container.read(bodyWeightEntriesProvider.future)).single.weight, 180.5);
      expect(container.read(weightRedoProvider), isNull);

      // Same-day logging remains disallowed after redo.
      await expectLater(
        controller.logToday(179.0),
        throwsA(isA<WeightAlreadyLoggedException>()),
      );
      expect(await controller.redoToday(), isNull);
    });

    test('logging a new weight after undo clears old redo and updates redo target', () async {
      final now = DateTime(2026, 11, 30, 8, 0);
      final container = makeContainer(() => now);
      addTearDown(container.dispose);

      final controller = container.read(weightTrackControllerProvider);

      await controller.logToday(180.5);
      await controller.undoToday();
      expect(container.read(weightRedoProvider)?.weight, 180.5);

      await controller.logToday(179.2);
      expect(container.read(weightRedoProvider), isNull);

      await controller.undoToday();
      expect(container.read(weightRedoProvider)?.weight, 179.2);

      final restored = await controller.redoToday();
      expect(restored?.weight, 179.2);
    });

    test('persists today redo across container rebuilds and expires on next day', () async {
      var currentTime = DateTime(2026, 11, 30, 9, 0);

      final first = makeContainer(() => currentTime);
      await first.read(weightTrackControllerProvider).logToday(180.0);
      await first.read(weightTrackControllerProvider).undoToday();
      first.dispose();

      // Re-opening later on the same day restores the redo option.
      final sameDayReopen = makeContainer(() => currentTime.add(const Duration(hours: 3)));
      expect(sameDayReopen.read(weightRedoProvider)?.weight, 180.0);
      await sameDayReopen.read(weightTrackControllerProvider).redoToday();
      expect((await sameDayReopen.read(bodyWeightEntriesProvider.future)).single.weight, 180.0);

      // Undo again before midnight, then advance to the next day.
      await sameDayReopen.read(weightTrackControllerProvider).undoToday();
      sameDayReopen.dispose();

      currentTime = DateTime(2026, 12, 1, 7, 30);
      final nextDay = makeContainer(() => currentTime);
      addTearDown(nextDay.dispose);

      expect(nextDay.read(weightRedoProvider), isNull);
      expect(await nextDay.read(weightTrackControllerProvider).redoToday(), isNull);
      await nextDay.read(weightTrackControllerProvider).logToday(179.4);
      expect((await nextDay.read(bodyWeightEntriesProvider.future)).single.date, DateTime(2026, 12, 1));
    });

    test('undoToday does not delete previous days logs', () async {
      await repo.log(182.0, DateTime(2026, 11, 29));
      final container = makeContainer(() => DateTime(2026, 11, 30, 8, 0));
      addTearDown(container.dispose);

      final deleted = await container.read(weightTrackControllerProvider).undoToday();
      expect(deleted, isNull);
      final entries = await container.read(bodyWeightEntriesProvider.future);
      expect(entries, hasLength(1));
      expect(entries.single.weight, 182.0);
    });
  });

  group('WeightTrackScreen UI', () {
    late FakeBodyWeightRepository fakeRepo;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await SharedPrefsLogic.init();
      prefs = SharedPrefsLogic.instance;
      fakeRepo = FakeBodyWeightRepository();
    });

    Widget buildScreen({required DateTime Function() clock}) {
      return ProviderScope(
        overrides: [
          bodyWeightRepoProvider.overrideWithValue(fakeRepo),
          weightClockProvider.overrideWithValue(clock),
          weightRedoStoreProvider.overrideWithValue(PrefsWeightRedoStore(prefs: prefs)),
        ],
        child: const MaterialApp(
          home: WeightTrackScreen(),
        ),
      );
    }

    testWidgets('enforces same-day disallow, undo, redo, and re-log in UI', (tester) async {
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await fakeRepo.log(182.0, DateTime(2026, 11, 29));
      final morningNow = DateTime(2026, 11, 30, 8, 15);

      await tester.pumpWidget(buildScreen(clock: () => morningNow));
      await tester.pumpAndSettle();

      // Morning reminder and input are active before logging today.
      expect(find.text('Good morning — time to weigh in!'), findsOneWidget);
      final inputFieldBefore = tester.widget<TextField>(find.byKey(const ValueKey('weight_input_field')));
      final logBtnBefore = tester.widget<ElevatedButton>(find.byKey(const ValueKey('weight_log_button')));
      final undoBtnBefore = tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_undo_button')));
      final redoBtnBefore = tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_redo_button')));
      expect(inputFieldBefore.enabled, isTrue);
      expect(logBtnBefore.onPressed, isNotNull);
      expect(undoBtnBefore.onPressed, isNull);
      expect(redoBtnBefore.onPressed, isNull);

      // Log today's weight.
      await tester.enterText(find.byKey(const ValueKey('weight_input_field')), '180.5');
      await tester.tap(find.byKey(const ValueKey('weight_log_button')));
      await tester.pumpAndSettle();

      expect(find.text('Good morning — time to weigh in!'), findsNothing);
      expect(find.byKey(const ValueKey('weight_logged_today_banner')), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('180.5 lbs'), findsAtLeastNWidgets(2)); // header + history

      final inputAfterLog = tester.widget<TextField>(find.byKey(const ValueKey('weight_input_field')));
      final logBtnAfterLog = tester.widget<ElevatedButton>(find.byKey(const ValueKey('weight_log_button')));
      final undoBtnAfterLog = tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_undo_button')));
      final redoBtnAfterLog = tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_redo_button')));
      expect(inputAfterLog.enabled, isFalse);
      expect(logBtnAfterLog.onPressed, isNull);
      expect(find.text('Logged'), findsOneWidget);
      expect(undoBtnAfterLog.onPressed, isNotNull);
      expect(redoBtnAfterLog.onPressed, isNull);

      // Undo today's log.
      await tester.tap(find.byKey(const ValueKey('weight_undo_button')));
      await tester.pumpAndSettle();

      expect(find.text('Good morning — time to weigh in!'), findsOneWidget);
      expect(find.byKey(const ValueKey('weight_logged_today_banner')), findsNothing);
      expect(find.text('Today'), findsNothing);
      expect(find.text('182.0 lbs'), findsAtLeastNWidgets(2)); // reverted header + history

      final inputAfterUndo = tester.widget<TextField>(find.byKey(const ValueKey('weight_input_field')));
      final logBtnAfterUndo = tester.widget<ElevatedButton>(find.byKey(const ValueKey('weight_log_button')));
      final undoBtnAfterUndo = tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_undo_button')));
      final redoBtnAfterUndo = tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_redo_button')));
      expect(inputAfterUndo.enabled, isTrue);
      expect(logBtnAfterUndo.onPressed, isNotNull);
      expect(undoBtnAfterUndo.onPressed, isNull);
      expect(redoBtnAfterUndo.onPressed, isNotNull);
      expect(find.text('Redo (180.5)'), findsOneWidget);

      // Redo restores the undone log and re-locks today.
      await tester.tap(find.byKey(const ValueKey('weight_redo_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('weight_logged_today_banner')), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.byKey(const ValueKey('weight_log_button'))).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_undo_button'))).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(const ValueKey('weight_redo_button'))).onPressed,
        isNull,
      );

      // Undo again and log a corrected weight instead.
      await tester.tap(find.byKey(const ValueKey('weight_undo_button')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('weight_input_field')), '179.4');
      await tester.tap(find.byKey(const ValueKey('weight_log_button')));
      await tester.pumpAndSettle();

      expect(find.text('179.4 lbs'), findsAtLeastNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('weight_undo_button')));
      await tester.pumpAndSettle();
      expect(find.text('Redo (179.4)'), findsOneWidget);
    });

    testWidgets('rejects invalid input without locking today', (tester) async {
      await tester.pumpWidget(buildScreen(clock: () => DateTime(2026, 11, 30, 12, 0)));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('weight_input_field')), '-10');
      await tester.tap(find.byKey(const ValueKey('weight_log_button')));
      await tester.pumpAndSettle();

      expect(find.text('Enter a valid weight'), findsOneWidget);
      expect(
        tester.widget<ElevatedButton>(find.byKey(const ValueKey('weight_log_button'))).onPressed,
        isNotNull,
      );
      expect(await fakeRepo.getAll(), isEmpty);
    });

    testWidgets('preserves today redo state when leaving and reopening screen on narrow viewport', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final now = DateTime(2026, 11, 30, 14, 0);
      await tester.pumpWidget(buildScreen(clock: () => now));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('weight_input_field')), '181.2');
      await tester.tap(find.byKey(const ValueKey('weight_log_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('weight_undo_button')));
      await tester.pumpAndSettle();

      // Simulate navigating away and reopening a fresh ProviderScope with persisted prefs.
      await tester.pumpWidget(buildScreen(clock: () => now));
      await tester.pumpAndSettle();

      expect(find.text('Redo (181.2)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('weight_redo_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('weight_logged_today_banner')), findsOneWidget);
      expect((await fakeRepo.getForDate(now))?.weight, 181.2);
    });
  });
}
