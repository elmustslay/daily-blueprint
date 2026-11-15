import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/core/storage/backup_service.dart';
import 'package:my_app/core/storage/sqlite_db.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Database> _openFreshDb() => databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: SqliteDb.createSchema,
        singleInstance: false, // each call gets its own isolated DB
      ),
    );

Future<void> _seedSource(Database db, SharedPreferences prefs) async {
  await db.insert('logs', {'exercise_id': 'push_1', 'weight': 100.0, 'date': '2026-09-01T10:00:00', 'set_index': 1});
  await db.insert('logs', {'exercise_id': 'push_1', 'weight': 105.5, 'date': '2026-09-01T10:00:00', 'set_index': 2});
  await db.insert('logs', {'exercise_id': 'legs_1a', 'weight': 200.0, 'date': '2026-09-03T10:00:00', 'set_index': 1});
  await db.delete('logs', where: 'exercise_id = ?', whereArgs: ['legs_1a']); // leave an id gap
  await db.insert('logs', {'exercise_id': 'pull_1', 'weight': 150.0, 'date': '2026-09-05T10:00:00', 'set_index': 3});
  await db.insert('body_weight', {'weight': 210.4, 'date': '2026-09-01'});
  await db.insert('body_weight', {'weight': 208.0, 'date': '2026-09-08'});

  await prefs.setInt('book_prog_atomic_habits', 42);
  await prefs.setDouble('tigrinya_mastery_m1_present_teach', 1.0); // whole-number double
  await prefs.setDouble('tigrinya_mastery_m1_past_drill', 0.875);
  await prefs.setBool('tigrinya_auditor_mode', true);
  await prefs.setBool('shop_eggs', false);
  await prefs.setString('tip_push_1', 'Elbows at 45° — ቀስ ኢልካ');
  await prefs.setString('srs_p1_house_eat_present_', jsonEncode({'cardKey': 'p1_house_eat_present_', 'interval': 3}));
  await prefs.setStringList('srs_index', ['p1_house_eat_present_']);
  await prefs.setStringList('strike_mon', ['0', '3', '7']);
  await prefs.setStringList('empty_list', []);
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Database source;
  late Database target;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    source = await _openFreshDb();
    target = await _openFreshDb();
  });

  tearDown(() async {
    await source.close();
    await target.close();
  });

  test('full round trip reproduces DB rows and prefs exactly (types preserved)', () async {
    await _seedSource(source, prefs);
    final expectedLogs = await source.query('logs', orderBy: 'id');
    final expectedWeights = await source.query('body_weight', orderBy: 'id');
    final expectedPrefs = {for (final k in prefs.getKeys()) k: prefs.get(k)};

    // Export -> string (what travels between phones).
    final json = jsonEncode(await BackupService.createSnapshot(db: source, prefs: prefs));

    // The "new phone" has unrelated pre-existing data that must disappear.
    await target.insert('logs', {'exercise_id': 'junk', 'weight': 1.0, 'date': '2020-01-01', 'set_index': 1});
    await target.insert('body_weight', {'weight': 999.0, 'date': '2026-09-01'}); // would clash on UNIQUE date
    await prefs.clear();
    await prefs.setString('stale_key', 'should be gone');
    await prefs.setInt('book_prog_atomic_habits', 1);

    await BackupService.restoreSnapshot(BackupService.parse(json), db: target, prefs: prefs);

    expect(await target.query('logs', orderBy: 'id'), expectedLogs);
    expect(await target.query('body_weight', orderBy: 'id'), expectedWeights);

    final actualPrefs = {for (final k in prefs.getKeys()) k: prefs.get(k)};
    expect(actualPrefs.keys.toSet(), expectedPrefs.keys.toSet());
    expect(prefs.containsKey('stale_key'), isFalse);
    for (final k in expectedPrefs.keys) {
      expect(actualPrefs[k], expectedPrefs[k], reason: k);
      expect(actualPrefs[k].runtimeType, expectedPrefs[k].runtimeType, reason: 'type of $k');
    }
    expect(prefs.getDouble('tigrinya_mastery_m1_present_teach'), 1.0);
    expect(prefs.getInt('book_prog_atomic_habits'), 42);
    expect(prefs.getStringList('empty_list'), <String>[]);
  });

  test('AUTOINCREMENT continues after the highest imported id', () async {
    await _seedSource(source, prefs);
    final snap = await BackupService.createSnapshot(db: source, prefs: prefs);
    final maxId = (await source.rawQuery('SELECT MAX(id) AS m FROM logs')).first['m'] as int;

    // Target previously had far higher ids.
    for (var i = 0; i < 20; i++) {
      await target.insert('logs', {'exercise_id': 'x', 'weight': 1.0, 'date': '2020-01-01', 'set_index': 1});
    }
    await BackupService.restoreSnapshot(snap, db: target, prefs: prefs);

    final newId = await target.insert('logs', {'exercise_id': 'new', 'weight': 1.0, 'date': '2026-11-01', 'set_index': 1});
    expect(newId, maxId + 1);
  });

  test('summary counts what the user cares about', () async {
    await _seedSource(source, prefs);
    final snap = BackupService.parse(jsonEncode(await BackupService.createSnapshot(db: source, prefs: prefs)));
    final s = BackupService.summarize(snap);
    expect(s.tableRowCounts['logs'], 3);
    expect(s.tableRowCounts['body_weight'], 2);
    expect(s.srsCardCount, 1);
    expect(s.bookProgressCount, 1);
    expect(s.createdAt, isNotNull);
  });

  test('empty app exports and restores cleanly (wipes target)', () async {
    final snap = await BackupService.createSnapshot(db: source, prefs: prefs);
    await target.insert('body_weight', {'weight': 200.0, 'date': '2026-01-01'});
    await prefs.setBool('x', true);
    await BackupService.restoreSnapshot(BackupService.parse(jsonEncode(snap)), db: target, prefs: prefs);
    expect(await target.query('body_weight'), isEmpty);
    expect(prefs.getKeys(), isEmpty);
  });

  group('invalid backups are rejected and change nothing', () {
    Future<void> expectRejectedUntouched(String text) async {
      await target.insert('logs', {'exercise_id': 'keep', 'weight': 1.0, 'date': '2026-01-01', 'set_index': 1});
      await prefs.setString('keep', 'me');
      await expectLater(
        () async => BackupService.restoreSnapshot(BackupService.parse(text), db: target, prefs: prefs),
        throwsA(isA<BackupFormatException>()),
      );
      expect((await target.query('logs')).single['exercise_id'], 'keep');
      expect(prefs.getString('keep'), 'me');
    }

    Map<String, dynamic> valid() => {
          'app': BackupService.appId,
          'formatVersion': BackupService.formatVersion,
          'createdAt': '2026-11-01T10:00:00',
          'tables': {'logs': [], 'body_weight': []},
          'prefs': {},
        };

    test('garbage text', () => expectRejectedUntouched('hello there'));
    test('wrong app', () => expectRejectedUntouched(jsonEncode(valid()..['app'] = 'other.app')));
    test('newer format', () => expectRejectedUntouched(jsonEncode(valid()..['formatVersion'] = 99)));
    test('bad pref type', () => expectRejectedUntouched(jsonEncode(valid()
      ..['prefs'] = {'k': {'t': 'int', 'v': 'not an int'}})));
    test('bad table row', () => expectRejectedUntouched(jsonEncode(valid()
      ..['tables'] = {'logs': ['not a row']}))); 
  });

  test('a DB constraint failure rolls back the DB entirely', () async {
    await target.insert('body_weight', {'weight': 200.0, 'date': '2026-01-01'});
    final snap = {
      'app': BackupService.appId,
      'formatVersion': 1,
      'tables': {
        'logs': [],
        'body_weight': [
          {'id': 1, 'weight': 1.0, 'date': 'dup'},
          {'id': 2, 'weight': 2.0, 'date': 'dup'}, // violates UNIQUE(date)
        ],
      },
      'prefs': {},
    };
    await expectLater(BackupService.restoreSnapshot(snap, db: target, prefs: prefs), throwsA(anything));
    expect((await target.query('body_weight')).single['date'], '2026-01-01');
  });
}
