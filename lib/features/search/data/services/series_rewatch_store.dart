import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Owns the SharedPreferences keys that record the start of a series rewatch
/// cycle: one `series_rewatch_start_<tmdbId>` key (an ISO-8601 string) per
/// series in an active cycle.
///
/// A rewatch cycle is viewed-state, so its starts are exported in
/// `rewatch.csv` (see `lib/core/utils/export_import_serializer.dart`); the
/// store is the single place that touches its raw keys.
class SeriesRewatchStore {
  SeriesRewatchStore(this._prefs);

  /// Prefix of every rewatch start key, followed by the series TMDB id.
  static const String keyPrefix = 'series_rewatch_start_';

  final SharedPreferences? _prefs;

  /// Start of the active rewatch cycle of [tmdbId], or `null` when the series
  /// is not being rewatched. An unreadable stored date is ignored.
  DateTime? get(int tmdbId) {
    final str = _prefs?.getString('$keyPrefix$tmdbId');
    if (str == null) return null;
    return DateTime.tryParse(str);
  }

  /// Starts (or restarts) the rewatch cycle of [tmdbId] at [start].
  Future<void> set(int tmdbId, DateTime start) async {
    await _prefs?.setString('$keyPrefix$tmdbId', start.toIso8601String());
  }

  /// Ends the rewatch cycle of [tmdbId], if any.
  Future<void> clear(int tmdbId) async {
    await _prefs?.remove('$keyPrefix$tmdbId');
  }

  /// Every rewatch start currently stored, keyed by series id. Entries whose
  /// id or date cannot be parsed are skipped.
  Map<int, DateTime> getAll() {
    final prefs = _prefs;
    if (prefs == null) return <int, DateTime>{};
    final starts = <int, DateTime>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(keyPrefix)) continue;
      final tmdbId = int.tryParse(key.substring(keyPrefix.length));
      if (tmdbId == null) continue;
      final start = DateTime.tryParse(prefs.getString(key) ?? '');
      if (start == null) continue;
      starts[tmdbId] = start;
    }
    return starts;
  }

  /// Replaces or merges the stored rewatch starts with [starts], according to
  /// [mode]:
  ///
  /// - [ImportMode.replace] removes every stored key with the prefix, then
  ///   writes exactly the given entries;
  /// - [ImportMode.append] and [ImportMode.merge] keep, per series, the most
  ///   recent of the stored and the imported start.
  Future<void> importAll(
    Map<int, DateTime> starts, {
    required ImportMode mode,
  }) async {
    final prefs = _prefs;
    if (prefs == null) return;
    if (mode == ImportMode.replace) {
      for (final key
          in prefs
              .getKeys()
              .where((key) => key.startsWith(keyPrefix))
              .toList()) {
        await prefs.remove(key);
      }
      final combined = starts;
      for (final entry in combined.entries) {
        await prefs.setString(
          '$keyPrefix${entry.key}',
          entry.value.toIso8601String(),
        );
      }
      return;
    }

    final combined = getAll();
    for (final entry in starts.entries) {
      final existing = combined[entry.key];
      if (existing == null || entry.value.isAfter(existing)) {
        combined[entry.key] = entry.value;
      }
    }
    for (final entry in combined.entries) {
      await prefs.setString(
        '$keyPrefix${entry.key}',
        entry.value.toIso8601String(),
      );
    }
  }
}
