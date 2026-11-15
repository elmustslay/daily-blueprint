import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'shared_prefs.dart';
import 'sqlite_db.dart';

/// Thrown when a backup file is malformed, from another app, or from a newer
/// app version. Nothing is modified when this is thrown.
class BackupFormatException implements Exception {
  final String message;
  BackupFormatException(this.message);
  @override
  String toString() => message;
}

/// Human-readable overview of a snapshot, shown before importing.
class BackupSummary {
  final DateTime? createdAt;
  final Map<String, int> tableRowCounts;
  final int prefsCount;
  final int srsCardCount;
  final int bookProgressCount;

  const BackupSummary({
    required this.createdAt,
    required this.tableRowCounts,
    required this.prefsCount,
    required this.srsCardCount,
    required this.bookProgressCount,
  });
}

/// Full-image backup & restore of all local app data.
///
/// A snapshot contains every row of every SQLite table plus every
/// SharedPreferences entry (with its exact type). Restoring a snapshot
/// **replaces** all local data so the app ends up in exactly the state that
/// was exported.
///
/// File format (JSON):
/// ```
/// {
///   "app": "com.el.blueprint.app",
///   "formatVersion": 1,
///   "createdAt": "2026-11-01T14:00:00.000",
///   "tables": { "logs": [ {row}, ... ], "body_weight": [ ... ] },
///   "prefs":  { "key": {"t": "int|double|bool|string|stringList", "v": ...} }
/// }
/// ```
class BackupService {
  static const String appId = 'com.el.blueprint.app';
  static const int formatVersion = 1;

  /// Every SQLite table that holds user data.
  static const List<String> tables = ['logs', 'body_weight'];

  static const String _safetyFileName = 'pre_import_snapshot.json';

  // ---------------------------------------------------------------------------
  // Snapshot creation
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>> createSnapshot({
    Database? db,
    SharedPreferences? prefs,
  }) async {
    db ??= await SqliteDb.instance;
    prefs ??= SharedPrefsLogic.instance;

    final tableData = <String, dynamic>{};
    for (final table in tables) {
      tableData[table] = await db.query(table, orderBy: 'id ASC');
    }

    final prefsData = <String, dynamic>{};
    final keys = prefs.getKeys().toList()..sort();
    for (final key in keys) {
      final value = prefs.get(key);
      if (value is bool) {
        prefsData[key] = {'t': 'bool', 'v': value};
      } else if (value is int) {
        prefsData[key] = {'t': 'int', 'v': value};
      } else if (value is double) {
        // Stored as a string so NaN/Infinity survive JSON and doubles never
        // get mistaken for ints.
        prefsData[key] = {'t': 'double', 'v': value.toString()};
      } else if (value is String) {
        prefsData[key] = {'t': 'string', 'v': value};
      } else if (value is List) {
        prefsData[key] = {'t': 'stringList', 'v': prefs.getStringList(key) ?? <String>[]};
      }
    }

    return {
      'app': appId,
      'formatVersion': formatVersion,
      'createdAt': DateTime.now().toIso8601String(),
      'tables': tableData,
      'prefs': prefsData,
    };
  }

  static Future<String> exportToJsonString() async => jsonEncode(await createSnapshot());

  /// Writes a snapshot to a temp file (for the share sheet) and returns it.
  static Future<File> exportToFile() async {
    final json = await exportToJsonString();
    final dir = await getTemporaryDirectory();
    final stamp = DateFormat('yyyy-MM-dd_HHmm').format(DateTime.now());
    final file = File('${dir.path}/el_app_backup_$stamp.json');
    await file.writeAsString(json, flush: true);
    return file;
  }

  // ---------------------------------------------------------------------------
  // Parsing & validation (pure; never touches storage)
  // ---------------------------------------------------------------------------

  /// Decodes and fully validates a backup. Throws [BackupFormatException].
  static Map<String, dynamic> parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text.trim());
    } on FormatException {
      throw BackupFormatException('This is not a valid backup file (bad JSON).');
    }
    if (decoded is! Map<String, dynamic>) {
      throw BackupFormatException('This is not a valid backup file.');
    }
    _validate(decoded);
    return decoded;
  }

  static void _validate(Map<String, dynamic> snap) {
    if (snap['app'] != appId) {
      throw BackupFormatException('This backup is not from El App.');
    }
    final version = snap['formatVersion'];
    if (version is! int) {
      throw BackupFormatException('Backup is missing its format version.');
    }
    if (version > formatVersion) {
      throw BackupFormatException(
          'This backup was made by a newer version of the app (format $version). Update the app first.');
    }

    final tablesData = snap['tables'];
    if (tablesData is! Map) {
      throw BackupFormatException('Backup is missing table data.');
    }
    for (final entry in tablesData.entries) {
      final rows = entry.value;
      if (rows is! List) {
        throw BackupFormatException('Table "${entry.key}" is corrupted.');
      }
      for (final row in rows) {
        if (row is! Map) {
          throw BackupFormatException('Table "${entry.key}" has a corrupted row.');
        }
        for (final v in row.values) {
          if (v != null && v is! num && v is! String) {
            throw BackupFormatException('Table "${entry.key}" has an invalid value.');
          }
        }
      }
    }

    final prefsData = snap['prefs'];
    if (prefsData is! Map) {
      throw BackupFormatException('Backup is missing settings data.');
    }
    for (final entry in prefsData.entries) {
      final e = entry.value;
      if (e is! Map || !e.containsKey('t') || !e.containsKey('v')) {
        throw BackupFormatException('Setting "${entry.key}" is corrupted.');
      }
      final t = e['t'];
      final v = e['v'];
      final ok = switch (t) {
        'bool' => v is bool,
        'int' => v is int,
        'double' => v is String && double.tryParse(v) != null,
        'string' => v is String,
        'stringList' => v is List && v.every((x) => x is String),
        _ => false,
      };
      if (!ok) {
        throw BackupFormatException('Setting "${entry.key}" has an invalid value.');
      }
    }
  }

  static BackupSummary summarize(Map<String, dynamic> snap) {
    final tablesData = snap['tables'] as Map;
    final prefsData = snap['prefs'] as Map;
    final keys = prefsData.keys.cast<String>();
    return BackupSummary(
      createdAt: DateTime.tryParse(snap['createdAt']?.toString() ?? ''),
      tableRowCounts: {
        for (final t in tables) t: (tablesData[t] as List?)?.length ?? 0,
      },
      prefsCount: prefsData.length,
      srsCardCount: keys.where((k) => k.startsWith('srs_') && k != 'srs_index').length,
      bookProgressCount: keys.where((k) => k.startsWith('book_prog_')).length,
    );
  }

  // ---------------------------------------------------------------------------
  // Restore (destructive)
  // ---------------------------------------------------------------------------

  /// Replaces ALL local data with [snap]. Validates first, so a bad snapshot
  /// never wipes anything. The SQLite part is a single transaction.
  static Future<void> restoreSnapshot(
    Map<String, dynamic> snap, {
    Database? db,
    SharedPreferences? prefs,
  }) async {
    _validate(snap);
    db ??= await SqliteDb.instance;
    prefs ??= SharedPrefsLogic.instance;

    final tablesData = snap['tables'] as Map;
    final prefsData = (snap['prefs'] as Map).cast<String, dynamic>();

    // 1. Database: all-or-nothing.
    await db.transaction((txn) async {
      for (final table in tables) {
        final columns = (await txn.rawQuery('PRAGMA table_info($table)'))
            .map((r) => r['name'] as String)
            .toSet();
        await txn.delete(table);
        // Reset AUTOINCREMENT so it re-seeds from the imported max id.
        await txn.delete('sqlite_sequence', where: 'name = ?', whereArgs: [table]);

        final rows = (tablesData[table] as List?) ?? const [];
        for (final row in rows) {
          final filtered = <String, Object?>{
            for (final e in (row as Map).entries)
              if (columns.contains(e.key)) e.key as String: e.value,
          };
          await txn.insert(table, filtered);
        }
      }
    });

    // 2. Preferences: wipe and rewrite with exact types.
    await prefs.clear();
    for (final entry in prefsData.entries) {
      final e = entry.value as Map;
      final v = e['v'];
      switch (e['t']) {
        case 'bool':
          await prefs.setBool(entry.key, v as bool);
        case 'int':
          await prefs.setInt(entry.key, v as int);
        case 'double':
          await prefs.setDouble(entry.key, double.parse(v as String));
        case 'string':
          await prefs.setString(entry.key, v as String);
        case 'stringList':
          await prefs.setStringList(entry.key, (v as List).cast<String>());
      }
    }
  }

  /// Saves the current state as a safety net, then restores [snap].
  static Future<void> importWithSafetyNet(Map<String, dynamic> snap) async {
    _validate(snap);
    final safety = await _safetyFile();
    await safety.writeAsString(await exportToJsonString(), flush: true);
    await restoreSnapshot(snap);
  }

  // ---------------------------------------------------------------------------
  // Undo last import
  // ---------------------------------------------------------------------------

  static Future<File> _safetyFile() async {
    final dir = await getApplicationSupportDirectory();
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}/$_safetyFileName');
  }

  static Future<bool> hasUndoSnapshot() async => (await _safetyFile()).exists();

  /// Restores the state from right before the last import.
  static Future<void> undoLastImport() async {
    final file = await _safetyFile();
    if (!await file.exists()) {
      throw BackupFormatException('No previous import to undo.');
    }
    final snap = parse(await file.readAsString());
    await restoreSnapshot(snap);
    await file.delete();
  }
}
