import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/domain/entities/seen_item.dart';
import 'package:mediavore/core/utils/genres.dart';
import 'package:mediavore/features/media_details/domain/entities/stats_types.dart';

/// Month keys 1-12 matching 'Jan'..'Dec'.
const statsMonthKeys = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String statsMonthKey(DateTime date) => statsMonthKeys[date.month - 1];

class WatchTimeResult {
  final int days;
  final int remainingHours;
  final int minutes;
  final int totalMinutes;

  const WatchTimeResult({
    required this.days,
    required this.remainingHours,
    required this.minutes,
    required this.totalMinutes,
  });
}

class MediaSplitResult {
  final int movieCount;
  final int tvCount;
  final int movieRuntime;
  final int tvRuntime;

  const MediaSplitResult({
    required this.movieCount,
    required this.tvCount,
    required this.movieRuntime,
    required this.tvRuntime,
  });

  double moviePercentage(StatsMetric metric) {
    if (metric == StatsMetric.entries) {
      final total = movieCount + tvCount;
      return total > 0 ? (movieCount / total) * 100 : 0.0;
    } else {
      final total = movieRuntime + tvRuntime;
      return total > 0 ? (movieRuntime / total) * 100 : 0.0;
    }
  }

  double tvPercentage(StatsMetric metric) {
    if (metric == StatsMetric.entries) {
      final total = movieCount + tvCount;
      return total > 0 ? (tvCount / total) * 100 : 0.0;
    } else {
      final total = movieRuntime + tvRuntime;
      return total > 0 ? (tvRuntime / total) * 100 : 0.0;
    }
  }
}

class GenreStatItem {
  final String genre;
  final double value;
  final double percentage;

  const GenreStatItem({
    required this.genre,
    required this.value,
    required this.percentage,
  });
}

class DecadeStatItem {
  final String decadeLabel;
  final int count;
  final double? averageRating;

  const DecadeStatItem({
    required this.decadeLabel,
    required this.count,
    this.averageRating,
  });
}

class SeriesProgressionItem {
  final int tmdbId;
  final String title;
  final String? posterPath;
  final int watchedEpisodes;
  final int? totalEpisodes;

  const SeriesProgressionItem({
    required this.tmdbId,
    required this.title,
    this.posterPath,
    required this.watchedEpisodes,
    this.totalEpisodes,
  });

  double? get progressRatio {
    if (totalEpisodes == null || totalEpisodes! <= 0) return null;
    return (watchedEpisodes / totalEpisodes!).clamp(0.0, 1.0);
  }
}

/// One ranked Hall of Fame entry: a movie, a series or an episode.
///
/// [title] is the display label (`Series S1E2` for an episode), while
/// [mediaTitle] holds the movie/series title used to open the detail page
/// (the series title for an episode).
class HallOfFameEntry {
  final String title;
  final int count;
  final int runtime;
  final int tmdbId;
  final MediaType mediaType;

  /// Poster of the most recent viewing of this key.
  final String? posterPath;

  /// Season/episode numbers, episodes only.
  final int? seasonNumber;
  final int? episodeNumber;

  /// Movie/series title, used to open the detail page (the series title for
  /// an episode).
  final String mediaTitle;

  /// 1-based competition rank on the chosen metric only (ties share a rank).
  final int rank;

  const HallOfFameEntry({
    required this.title,
    required this.count,
    required this.runtime,
    required this.tmdbId,
    required this.mediaType,
    this.posterPath,
    this.seasonNumber,
    this.episodeNumber,
    required this.mediaTitle,
    required this.rank,
  });

  HallOfFameEntry _withRank(int newRank) => HallOfFameEntry(
    title: title,
    count: count,
    runtime: runtime,
    tmdbId: tmdbId,
    mediaType: mediaType,
    posterPath: posterPath,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    mediaTitle: mediaTitle,
    rank: newRank,
  );
}

/// The three Hall of Fame rankings, each sorted top-down for the chosen
/// [StatsMetric] with deterministic tie-breaking.
class HallOfFameResult {
  final List<HallOfFameEntry> movies;
  final List<HallOfFameEntry> series;
  final List<HallOfFameEntry> episodes;

  const HallOfFameResult({
    this.movies = const [],
    this.series = const [],
    this.episodes = const [],
  });

  HallOfFameEntry? get topMovie => movies.isEmpty ? null : movies.first;
  HallOfFameEntry? get topTV => series.isEmpty ? null : series.first;
  HallOfFameEntry? get topEpisode => episodes.isEmpty ? null : episodes.first;

  List<HallOfFameEntry> entriesFor(HallOfFameCategory category) {
    switch (category) {
      case HallOfFameCategory.movie:
        return movies;
      case HallOfFameCategory.series:
        return series;
      case HallOfFameCategory.episode:
        return episodes;
    }
  }
}

/// Category of a Hall of Fame ranking.
enum HallOfFameCategory { movie, series, episode }

/// Mutable aggregation while building a [HallOfFameEntry].
class _HallAccumulator {
  _HallAccumulator({
    required this.title,
    required DateTime seenDate,
    String? mediaTitle,
    this.posterPath,
  }) : mediaTitle = mediaTitle ?? title,
       latestSeenDate = seenDate;

  /// Display title (for an episode: `Series S1E2`).
  final String title;

  /// Movie/series title used to open the detail page.
  final String mediaTitle;

  DateTime latestSeenDate;
  String? posterPath;
  int count = 0;
  int runtime = 0;
}

/// Pure static calculator extracting all statistical calculations from the UI.
class StatsCalculator {
  const StatsCalculator._();

  /// Filters [items] according to the selected [scope], [year], and [month].
  static List<SeenItem> filterItems(
    List<SeenItem> items, {
    required StatsScope scope,
    String? year,
    String? month,
  }) {
    return items.where((i) {
      if (scope == StatsScope.allTime) return true;

      final yearMatch = i.seenDate.year.toString() == year;
      if (scope == StatsScope.specificYear) return yearMatch;

      final monthMatch = statsMonthKey(i.seenDate) == month;
      return yearMatch && monthMatch;
    }).toList();
  }

  /// Extracts available sorted years (newest first).
  static List<String> getAvailableYears(List<SeenItem> items) {
    final years = items.map((i) => i.seenDate.year.toString()).toSet().toList();
    years.sort((a, b) => b.compareTo(a));
    return years;
  }

  /// Computes the total watch time breakdown.
  static WatchTimeResult calculateWatchTime(List<SeenItem> items) {
    final totalMinutes = items.fold<int>(
      0,
      (sum, item) => sum + (item.runtime ?? 0),
    );
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    final days = hours ~/ 24;
    final remainingHours = hours % 24;

    return WatchTimeResult(
      days: days,
      remainingHours: remainingHours,
      minutes: minutes,
      totalMinutes: totalMinutes,
    );
  }

  /// Computes the media split between movies and TV episodes.
  static MediaSplitResult calculateMediaSplit(List<SeenItem> items) {
    var movieCount = 0;
    var tvCount = 0;
    var movieRuntime = 0;
    var tvRuntime = 0;

    for (final item in items) {
      final runtime = item.runtime ?? 0;
      if (item.type == MediaType.movie) {
        movieCount++;
        movieRuntime += runtime;
      } else {
        tvCount++;
        tvRuntime += runtime;
      }
    }

    return MediaSplitResult(
      movieCount: movieCount,
      tvCount: tvCount,
      movieRuntime: movieRuntime,
      tvRuntime: tvRuntime,
    );
  }

  /// Computes the top genres according to [metric].
  static List<GenreStatItem> calculateTopGenres(
    List<SeenItem> items, {
    required StatsMetric metric,
    int limit = 8,
    String Function(int genreId)? genreIdLocalizer,
  }) {
    final genreData = <String, double>{};
    double totalValue = 0;

    for (final item in items) {
      final value = metric == StatsMetric.entries
          ? 1.0
          : (item.runtime?.toDouble() ?? 0.0);
      totalValue += value;

      if (item.genres != null) {
        for (final rawGenre in item.genres!) {
          final genreId = GenreUtils.getGenreIdByName(rawGenre);
          final genreName = genreId != null && genreIdLocalizer != null
              ? genreIdLocalizer(genreId)
              : rawGenre;
          genreData[genreName] = (genreData[genreName] ?? 0) + value;
        }
      }
    }

    if (totalValue <= 0) return const [];

    final sortedEntries = genreData.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return sortedEntries.take(limit).map((e) {
      final percentage = (e.value / totalValue) * 100;
      return GenreStatItem(
        genre: e.key,
        value: e.value,
        percentage: percentage,
      );
    }).toList();
  }

  /// Computes the Hall of Fame for movies, series, and episodes.
  ///
  /// Each category is returned as a full ranking sorted for [metric]:
  /// chosen metric desc, other metric desc, title (case-insensitive) asc,
  /// then tmdbId asc. Ranks use standard competition ranking on the chosen
  /// metric only: entries sharing its value share a rank.
  static HallOfFameResult calculateHallOfFame(
    List<SeenItem> items, {
    required StatsMetric metric,
  }) {
    final movies = <int, _HallAccumulator>{};
    final series = <int, _HallAccumulator>{};
    final episodes = <(int, int, int), _HallAccumulator>{};

    for (final item in items) {
      if (item.type == MediaType.movie) {
        final accumulator = movies.putIfAbsent(
          item.tmdbId,
          () => _HallAccumulator(
            title: item.title,
            seenDate: item.seenDate,
            posterPath: item.posterPath,
          ),
        );
        _accumulate(accumulator, item);
      } else {
        final accumulator = series.putIfAbsent(
          item.tmdbId,
          () => _HallAccumulator(
            title: item.title,
            seenDate: item.seenDate,
            posterPath: item.posterPath,
          ),
        );
        _accumulate(accumulator, item);

        if (item.seasonNumber != null && item.episodeNumber != null) {
          final epKey = (item.tmdbId, item.seasonNumber!, item.episodeNumber!);
          final epAccumulator = episodes.putIfAbsent(
            epKey,
            () => _HallAccumulator(
              title:
                  '${item.title} S${item.seasonNumber}E${item.episodeNumber}',
              mediaTitle: item.title,
              seenDate: item.seenDate,
              posterPath: item.posterPath,
            ),
          );
          _accumulate(epAccumulator, item);
        }
      }
    }

    return HallOfFameResult(
      movies: _rankedEntries([
        for (final MapEntry(key: id, value: acc) in movies.entries)
          _entryFromAccumulator(acc, tmdbId: id, mediaType: MediaType.movie),
      ], metric),
      series: _rankedEntries([
        for (final MapEntry(key: id, value: acc) in series.entries)
          _entryFromAccumulator(acc, tmdbId: id, mediaType: MediaType.tv),
      ], metric),
      episodes: _rankedEntries([
        for (final MapEntry(key: key, value: acc) in episodes.entries)
          _entryFromAccumulator(
            acc,
            tmdbId: key.$1,
            mediaType: MediaType.tv,
            seasonNumber: key.$2,
            episodeNumber: key.$3,
          ),
      ], metric),
    );
  }

  static void _accumulate(_HallAccumulator accumulator, SeenItem item) {
    accumulator.count += 1;
    accumulator.runtime += item.runtime ?? 0;
    if (item.seenDate.isAfter(accumulator.latestSeenDate)) {
      accumulator.latestSeenDate = item.seenDate;
      accumulator.posterPath = item.posterPath;
    }
  }

  static HallOfFameEntry _entryFromAccumulator(
    _HallAccumulator accumulator, {
    required int tmdbId,
    required MediaType mediaType,
    int? seasonNumber,
    int? episodeNumber,
  }) {
    return HallOfFameEntry(
      title: accumulator.title,
      count: accumulator.count,
      runtime: accumulator.runtime,
      tmdbId: tmdbId,
      mediaType: mediaType,
      posterPath: accumulator.posterPath,
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      mediaTitle: accumulator.mediaTitle,
      rank: 1,
    );
  }

  /// Sorts [entries] for [metric] and assigns standard competition ranks on
  /// the chosen metric only.
  static List<HallOfFameEntry> _rankedEntries(
    List<HallOfFameEntry> entries,
    StatsMetric metric,
  ) {
    final sorted = List<HallOfFameEntry>.of(entries)
      ..sort((a, b) => _compareHallOfFame(a, b, metric));

    var rank = 0;
    int? previousPrimary;
    final result = <HallOfFameEntry>[];
    for (var i = 0; i < sorted.length; i++) {
      final primary = _primaryValue(sorted[i], metric);
      if (primary != previousPrimary) {
        rank = i + 1;
        previousPrimary = primary;
      }
      result.add(sorted[i]._withRank(rank));
    }
    return result;
  }

  static int _compareHallOfFame(
    HallOfFameEntry a,
    HallOfFameEntry b,
    StatsMetric metric,
  ) {
    var comparison = _primaryValue(
      b,
      metric,
    ).compareTo(_primaryValue(a, metric));
    if (comparison != 0) return comparison;
    comparison = _secondaryValue(
      b,
      metric,
    ).compareTo(_secondaryValue(a, metric));
    if (comparison != 0) return comparison;
    comparison = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (comparison != 0) return comparison;
    return a.tmdbId.compareTo(b.tmdbId);
  }

  static int _primaryValue(HallOfFameEntry entry, StatsMetric metric) =>
      metric == StatsMetric.entries ? entry.count : entry.runtime;

  static int _secondaryValue(HallOfFameEntry entry, StatsMetric metric) =>
      metric == StatsMetric.entries ? entry.runtime : entry.count;

  /// Computes stats by release decade.
  /// [cachedItems] maps `tmdbId` to cached [MediaItem].
  /// Ignores items without release date data.
  static List<DecadeStatItem> calculateDecadeStats(
    List<SeenItem> allItems,
    Map<int, MediaItem> cachedItems, {
    String before1990Label = 'Before 1990',
    String after2020Label = '2020 and later',
  }) {
    // Map of decade keys to counts and rating sums
    final distinctMedia = <(int, MediaType)>{};
    for (final item in allItems) {
      distinctMedia.add((item.tmdbId, item.type));
    }

    final decadeCounts = <String, int>{
      before1990Label: 0,
      '1990–1999': 0,
      '2000–2009': 0,
      '2010–2019': 0,
      after2020Label: 0,
    };

    final decadeRatingSums = <String, double>{
      before1990Label: 0.0,
      '1990–1999': 0.0,
      '2000–2009': 0.0,
      '2010–2019': 0.0,
      after2020Label: 0.0,
    };

    final decadeRatingCounts = <String, int>{
      before1990Label: 0,
      '1990–1999': 0,
      '2000–2009': 0,
      '2010–2019': 0,
      after2020Label: 0,
    };

    for (final key in distinctMedia) {
      final media = cachedItems[key.$1];
      if (media == null) continue;
      final yearStr = media.releaseDate;
      if (yearStr.length < 4) continue;
      final year = int.tryParse(yearStr.substring(0, 4));
      if (year == null) continue;

      String decadeKey;
      if (year < 1990) {
        decadeKey = before1990Label;
      } else if (year <= 1999) {
        decadeKey = '1990–1999';
      } else if (year <= 2009) {
        decadeKey = '2000–2009';
      } else if (year <= 2019) {
        decadeKey = '2010–2019';
      } else {
        decadeKey = after2020Label;
      }

      decadeCounts[decadeKey] = (decadeCounts[decadeKey] ?? 0) + 1;
      if (media.voteAverage != null && media.voteAverage! > 0) {
        decadeRatingSums[decadeKey] =
            (decadeRatingSums[decadeKey] ?? 0.0) + media.voteAverage!;
        decadeRatingCounts[decadeKey] =
            (decadeRatingCounts[decadeKey] ?? 0) + 1;
      }
    }

    // Only return decades in order
    final orderedKeys = [
      before1990Label,
      '1990–1999',
      '2000–2009',
      '2010–2019',
      after2020Label,
    ];

    return orderedKeys
        .map((key) {
          final count = decadeCounts[key] ?? 0;
          final ratingCount = decadeRatingCounts[key] ?? 0;
          final avgRating = ratingCount > 0
              ? (decadeRatingSums[key]! / ratingCount)
              : null;
          return DecadeStatItem(
            decadeLabel: key,
            count: count,
            averageRating: avgRating,
          );
        })
        .where((item) => item.count > 0)
        .toList();
  }

  /// Computes series progression (episodes seen / total episodes)
  /// for series started in history.
  static List<SeriesProgressionItem> calculateSeriesProgression(
    List<SeenItem> allItems,
    Map<int, MediaItem> cachedItems,
  ) {
    final tvItems = allItems.where((i) => i.type == MediaType.tv).toList();
    if (tvItems.isEmpty) return const [];

    // Group watched distinct episodes by series tmdbId
    final Map<int, Set<String>> watchedEpisodes = {};
    final Map<int, (String title, String? posterPath)> seriesInfo = {};

    for (final item in tvItems) {
      final key = item.tmdbId;
      final epKey = item.seasonNumber != null && item.episodeNumber != null
          ? 's${item.seasonNumber}e${item.episodeNumber}'
          : 'item_${item.id ?? item.seenDate.millisecondsSinceEpoch}';
      watchedEpisodes.putIfAbsent(key, () => {}).add(epKey);
      seriesInfo[key] = (item.title, item.posterPath);
    }

    final results = <SeriesProgressionItem>[];
    for (final entry in watchedEpisodes.entries) {
      final id = entry.key;
      final count = entry.value.length;
      final info = seriesInfo[id];
      final cached = cachedItems[id];

      results.add(
        SeriesProgressionItem(
          tmdbId: id,
          title: cached?.title ?? info?.$1 ?? '',
          posterPath: cached?.posterPath ?? info?.$2,
          watchedEpisodes: count,
          totalEpisodes: cached?.numberOfEpisodes,
        ),
      );
    }

    // Sort by watched count descending
    results.sort((a, b) => b.watchedEpisodes.compareTo(a.watchedEpisodes));
    return results;
  }
}
