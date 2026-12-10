import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../../../core/storage/shared_prefs.dart';
import '../../../core/storage/sqlite_db.dart';

/// Returns [d] formatted as `YYYY-MM-DD` in its calendar timezone.
String formatWeightDateOnly(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Whether [a] and [b] fall on the same calendar year, month, and day.
bool isSameWeightDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Thrown when attempting to log a weight on a date that already has an entry.
class WeightAlreadyLoggedException implements Exception {
  final String dateStr;

  WeightAlreadyLoggedException(this.dateStr);

  @override
  String toString() => 'Weight already logged for $dateStr';
}

class BodyWeightEntry {
  final int? id;
  final double weight;
  final DateTime date;

  BodyWeightEntry({this.id, required this.weight, required this.date});
}

class BodyWeightRepository {
  final Future<Database> Function() _getDb;

  BodyWeightRepository({Future<Database> Function()? dbProvider})
      : _getDb = dbProvider ?? (() => SqliteDb.instance);

  /// Logs a weight entry for [date].
  ///
  /// Throws [WeightAlreadyLoggedException] if an entry already exists for that
  /// calendar date rather than overwriting it.
  Future<BodyWeightEntry> log(double weight, DateTime date) async {
    final db = await _getDb();
    final dateStr = formatWeightDateOnly(date);
    return db.transaction((txn) async {
      final existing = await _queryDate(txn, dateStr);
      if (existing != null) {
        throw WeightAlreadyLoggedException(dateStr);
      }
      final id = await txn.insert(
        'body_weight',
        {'weight': weight, 'date': dateStr},
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      return BodyWeightEntry(
        id: id,
        weight: weight,
        date: DateTime.parse(dateStr),
      );
    });
  }

  Future<BodyWeightEntry?> getForDate(DateTime date) async {
    final db = await _getDb();
    return _queryDate(db, formatWeightDateOnly(date));
  }

  /// Deletes the entry for [date] and returns it, or `null` if none existed.
  Future<BodyWeightEntry?> deleteForDate(DateTime date) async {
    final db = await _getDb();
    final dateStr = formatWeightDateOnly(date);
    return db.transaction((txn) async {
      final existing = await _queryDate(txn, dateStr);
      if (existing == null) return null;
      if (existing.id != null) {
        await txn.delete('body_weight', where: 'id = ?', whereArgs: [existing.id]);
      } else {
        await txn.delete(
          'body_weight',
          where: 'date = ? OR date LIKE ?',
          whereArgs: [dateStr, '$dateStr%'],
        );
      }
      return existing;
    });
  }

  Future<List<BodyWeightEntry>> getAll() async {
    final db = await _getDb();
    final maps = await db.query('body_weight', orderBy: 'date ASC');
    return maps.map(_fromMap).toList();
  }

  Future<BodyWeightEntry?> getLatest() async {
    final db = await _getDb();
    final maps = await db.query('body_weight', orderBy: 'date DESC', limit: 1);
    if (maps.isEmpty) return null;
    return _fromMap(maps.first);
  }

  Future<void> delete(int id) async {
    final db = await _getDb();
    await db.delete('body_weight', where: 'id = ?', whereArgs: [id]);
  }

  Future<BodyWeightEntry?> _queryDate(DatabaseExecutor db, String dateStr) async {
    final maps = await db.query(
      'body_weight',
      where: 'date = ? OR date LIKE ?',
      whereArgs: [dateStr, '$dateStr%'],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return _fromMap(maps.first);
  }

  BodyWeightEntry _fromMap(Map<String, Object?> e) => BodyWeightEntry(
        id: e['id'] as int?,
        weight: (e['weight'] as num).toDouble(),
        date: DateTime.parse(e['date'] as String),
      );
}

/// Undone weight entry cached for potential redo on the same calendar date.
class WeightRedoCandidate {
  final String dateStr;
  final double weight;

  const WeightRedoCandidate({required this.dateStr, required this.weight});
}

abstract class WeightRedoStore {
  WeightRedoCandidate? load(String todayDateStr);
  Future<void> save(WeightRedoCandidate? candidate);
}

/// Persists today's redo candidate in [SharedPreferences] when initialized,
/// degrading cleanly to in-memory-only when prefs are unavailable (e.g. unit tests).
class PrefsWeightRedoStore implements WeightRedoStore {
  static const String _dateKey = 'weight_redo_date';
  static const String _weightKey = 'weight_redo_weight';

  final SharedPreferences? _overridePrefs;

  PrefsWeightRedoStore({SharedPreferences? prefs}) : _overridePrefs = prefs;

  SharedPreferences? get _prefs {
    if (_overridePrefs != null) return _overridePrefs;
    try {
      return SharedPrefsLogic.instance;
    } catch (_) {
      return null;
    }
  }

  @override
  WeightRedoCandidate? load(String todayDateStr) {
    final prefs = _prefs;
    if (prefs == null) return null;
    final savedDate = prefs.getString(_dateKey);
    final savedWeight = prefs.getDouble(_weightKey);
    if (savedDate == null || savedWeight == null || savedDate != todayDateStr) {
      return null;
    }
    return WeightRedoCandidate(dateStr: savedDate, weight: savedWeight);
  }

  @override
  Future<void> save(WeightRedoCandidate? candidate) async {
    final prefs = _prefs;
    if (prefs == null) return;
    if (candidate == null) {
      await prefs.remove(_dateKey);
      await prefs.remove(_weightKey);
    } else {
      await prefs.setString(_dateKey, candidate.dateStr);
      await prefs.setDouble(_weightKey, candidate.weight);
    }
  }
}

class WeightRedoNotifier extends Notifier<WeightRedoCandidate?> {
  @override
  WeightRedoCandidate? build() {
    final todayStr = formatWeightDateOnly(ref.watch(weightClockProvider)());
    return ref.watch(weightRedoStoreProvider).load(todayStr);
  }

  Future<void> setForDate(DateTime date, double weight) async {
    final candidate = WeightRedoCandidate(
      dateStr: formatWeightDateOnly(date),
      weight: weight,
    );
    state = candidate;
    await ref.read(weightRedoStoreProvider).save(candidate);
  }

  Future<void> clear() async {
    state = null;
    await ref.read(weightRedoStoreProvider).save(null);
  }

  WeightRedoCandidate? forDate(DateTime date) {
    final current = state;
    if (current == null) return null;
    return current.dateStr == formatWeightDateOnly(date) ? current : null;
  }
}

/// Coordinates logging, same-day enforcement, undo, and redo for today's weight.
class WeightTrackController {
  final Ref _ref;

  WeightTrackController(this._ref);

  DateTime get _now => _ref.read(weightClockProvider)();
  BodyWeightRepository get _repo => _ref.read(bodyWeightRepoProvider);
  WeightRedoNotifier get _redo => _ref.read(weightRedoProvider.notifier);

  Future<BodyWeightEntry> logToday(double weight) async {
    if (!weight.isFinite || weight <= 0) {
      throw ArgumentError.value(weight, 'weight', 'Weight must be positive');
    }
    final now = _now;
    final entry = await _repo.log(weight, now);
    await _redo.clear();
    _ref.invalidate(bodyWeightEntriesProvider);
    await _ref.read(bodyWeightEntriesProvider.future);
    return entry;
  }

  Future<BodyWeightEntry?> undoToday() async {
    final now = _now;
    final deleted = await _repo.deleteForDate(now);
    if (deleted == null) return null;
    await _redo.setForDate(now, deleted.weight);
    _ref.invalidate(bodyWeightEntriesProvider);
    await _ref.read(bodyWeightEntriesProvider.future);
    return deleted;
  }

  Future<BodyWeightEntry?> redoToday() async {
    final now = _now;
    final candidate = _redo.forDate(now);
    if (candidate == null) return null;
    final existing = await _repo.getForDate(now);
    if (existing != null) {
      await _redo.clear();
      throw WeightAlreadyLoggedException(formatWeightDateOnly(now));
    }
    final restored = await _repo.log(candidate.weight, now);
    await _redo.clear();
    _ref.invalidate(bodyWeightEntriesProvider);
    await _ref.read(bodyWeightEntriesProvider.future);
    return restored;
  }
}

final weightClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

final weightRedoStoreProvider = Provider<WeightRedoStore>((ref) => PrefsWeightRedoStore());

final bodyWeightRepoProvider = Provider<BodyWeightRepository>((ref) => BodyWeightRepository());

final bodyWeightEntriesProvider = FutureProvider<List<BodyWeightEntry>>((ref) {
  return ref.watch(bodyWeightRepoProvider).getAll();
});

final weightRedoProvider = NotifierProvider<WeightRedoNotifier, WeightRedoCandidate?>(
  WeightRedoNotifier.new,
);

final weightTrackControllerProvider = Provider<WeightTrackController>(
  (ref) => WeightTrackController(ref),
);
